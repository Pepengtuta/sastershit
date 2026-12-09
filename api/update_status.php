<?php
header("Content-Type: application/json; charset=UTF-8");
header("Access-Control-Allow-Origin: *");
header("Access-Control-Allow-Headers: Content-Type");
header("Access-Control-Allow-Methods: POST, OPTIONS");
if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') { http_response_code(200); exit; }
require_once "../config/db_connection.php";
require_once "../app/includes/fcm_helper.php";

function send_response($success, $message, $data = []) {
    echo json_encode(["success"=>$success,"message"=>$message,"data"=>$data]);
    exit;
}

$input = json_decode(file_get_contents("php://input"), true);
if (!$input) send_response(false, "Invalid JSON input.");

$report_id = (int)($input['report_id'] ?? 0);
$user_id = (int)($input['user_id'] ?? 0);
$status = trim($input['status'] ?? '');
$remarks = trim($input['remarks'] ?? 'Status updated from mobile app.');
$referred_to_pho = (int)($input['referred_to_pho'] ?? 0);

if ($report_id <= 0 || $user_id <= 0 || $status === '') {
    send_response(false, "Report ID, user ID, and status are required.");
}

// Normalize legacy label.
if ($status === 'Forwarded to PHO') $status = 'Referred to PHO';

// Only allow known status values.
$allowed_statuses = ['Reviewed','Forwarded to PCF','Verified','Responding','Referred to PHO','Resolved','Dismissed'];
if (!in_array($status, $allowed_statuses, true)) {
    send_response(false, "Invalid status value.");
}

// FIX: look up the real role from the database using the user_id the app already sends.
// Never trust a role value sent by the client.
$actor_role = null;
$actor_sub_role = null;
$actor_stmt = mysqli_prepare($connection, "SELECT role, sub_role FROM users WHERE id = ? AND status = 'Active' LIMIT 1");
if ($actor_stmt) {
    mysqli_stmt_bind_param($actor_stmt, "i", $user_id);
    mysqli_stmt_execute($actor_stmt);
    $actor_res = mysqli_stmt_get_result($actor_stmt);
    if ($actor_row = mysqli_fetch_assoc($actor_res)) {
        $actor_role = strtolower($actor_row['role']);
        $actor_sub_role = strtolower($actor_row['sub_role'] ?? '');
    }
}
if ($actor_role === null) {
    send_response(false, "Your account was not found or is inactive.");
}

// FIX: only these roles may change a report status.
$allowed_roles = ['pcf', 'pho', 'barangay'];
if (!in_array($actor_role, $allowed_roles, true)) {
    send_response(false, "You do not have permission to update report status.");
}

// Read-only observers (mayors + Governor) cannot change report status.
if (($actor_role === 'pcf' && in_array($actor_sub_role, ['mayor_kalibo', 'mayor_ibajay'], true))
        || ($actor_role === 'pho' && $actor_sub_role === 'governor')) {
    send_response(false, "You do not have permission to update report status.");
}

// Chairman can only set: Reviewed, Forwarded to Municipal, Dismissed.
if ($actor_role === 'barangay' && $actor_sub_role === 'captain') {
    $captain_statuses = ['Reviewed', 'Forwarded to PCF', 'Dismissed'];
    if (!in_array($status, $captain_statuses, true)) {
        send_response(false, "Chairmen can only Review, Forward to Municipal, or Dismiss reports.");
    }
} elseif ($actor_role === 'barangay') {
    send_response(false, "Only Chairmen can update report status.");
}

if ($actor_role === 'pcf' && !in_array($status, ['Verified', 'Responding', 'Referred to PHO', 'Resolved', 'Dismissed'], true)) {
    send_response(false, "Municipal can only accept, respond to, refer, resolve, or dismiss reports.");
}
if ($actor_role === 'pho' && !in_array($status, ['Responding', 'Resolved'], true)) {
    send_response(false, "Provincial can only respond to or resolve referred reports.");
}

// Get current status and confirm the report exists.
$old = null;
$old_stmt = mysqli_prepare($connection, "SELECT status FROM incident_reports WHERE id = ? LIMIT 1");
if ($old_stmt) {
    mysqli_stmt_bind_param($old_stmt, "i", $report_id);
    mysqli_stmt_execute($old_stmt);
    $old_res = mysqli_stmt_get_result($old_stmt);
    if ($old_row = mysqli_fetch_assoc($old_res)) $old = $old_row['status'];
}
if ($old === null) {
    send_response(false, "Report not found.");
}

// Municipal and Provincial may act directly on reports in their queue.
if ($actor_role === 'pcf' && !in_array($old, ['Forwarded to PCF', 'Verified', 'Responding', 'Referred to PHO', 'Resolved', 'Dismissed'], true)) {
    send_response(false, "This report is not in the municipal queue.");
}
if ($actor_role === 'pho' && !in_array($old, ['Referred to PHO', 'Forwarded to PHO', 'Responding', 'Resolved'], true)) {
    send_response(false, "This report is not in the provincial queue.");
}

if ($status === 'Referred to PHO') $referred_to_pho = 1;

$set = "status = ?";
$params = [$status];
$types = "s";

if ($status === 'Referred to PHO') {
    $set .= ", referred_to_pho = 1, pdr_seen_at = NULL, pdr_seen_by = NULL";
} elseif ($status === 'Forwarded to PCF') {
    $set .= ", mdr_seen_at = NULL, mdr_seen_by = NULL";
}
if ($actor_role === 'pcf') {
    $set .= ", mdr_seen_at = COALESCE(mdr_seen_at, NOW()), mdr_seen_by = COALESCE(mdr_seen_by, ?)";
    $params[] = $user_id;
    $types .= "i";
}
if ($actor_role === 'pho') {
    $set .= ", pdr_seen_at = COALESCE(pdr_seen_at, NOW()), pdr_seen_by = COALESCE(pdr_seen_by, ?)";
    $params[] = $user_id;
    $types .= "i";
}
$params[] = $report_id;
$types .= "i";

$stmt = mysqli_prepare($connection, "UPDATE incident_reports SET $set WHERE id = ?");
// FIX: generic error message (was leaking mysqli_error()).
if (!$stmt) send_response(false, "Could not update the report. Please try again.");
mysqli_stmt_bind_param($stmt, $types, ...$params);
if (!mysqli_stmt_execute($stmt)) send_response(false, "Could not update the report. Please try again.");

$log = mysqli_prepare($connection, "INSERT INTO incident_status_logs (incident_report_id, old_status, new_status, remarks, updated_by, created_at) VALUES (?, ?, ?, ?, ?, NOW())");
if ($log) {
    mysqli_stmt_bind_param($log, "isssi", $report_id, $old, $status, $remarks, $user_id);
    mysqli_stmt_execute($log);
}

$rStmt = mysqli_prepare($connection, "SELECT ir.barangay_id, b.municipality FROM incident_reports ir LEFT JOIN barangays b ON b.id = ir.barangay_id WHERE ir.id = ? LIMIT 1");
if ($rStmt) {
    mysqli_stmt_bind_param($rStmt, "i", $report_id);
    mysqli_stmt_execute($rStmt);
    if ($rRow = mysqli_fetch_assoc(mysqli_stmt_get_result($rStmt))) {
        if (!empty($rRow['barangay_id'])) {
            fcm_send_topic('barangay_' . (int)$rRow['barangay_id'], 'Report Status Updated', "Report #$report_id is now $status.", [
                'type' => 'status',
                'report_id' => $report_id,
                'status' => $status,
            ]);
        }
        if ($status === 'Referred to PHO') {
            fcm_send_topic('pho', 'Report Escalated to PHO', "Report #$report_id was referred to PHO.", [
                'type' => 'status',
                'report_id' => $report_id,
                'status' => $status,
            ]);
        } elseif ($status === 'Forwarded to PCF' && !empty($rRow['municipality'])) {
            fcm_send_topic('mdr_' . fcm_slug($rRow['municipality']), 'Report Forwarded to MDR', "Report #$report_id is awaiting MDR review.", [
                'type' => 'status',
                'report_id' => $report_id,
                'status' => $status,
            ]);
        }
    }
}

send_response(true, "Report status updated successfully.", ["report_id"=>$report_id, "status"=>$status, "referred_to_pho"=>$referred_to_pho]);
?>
