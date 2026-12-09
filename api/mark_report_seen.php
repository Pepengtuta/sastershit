<?php
header("Content-Type: application/json; charset=UTF-8");
header("Access-Control-Allow-Origin: *");
header("Access-Control-Allow-Headers: Content-Type");
header("Access-Control-Allow-Methods: POST, OPTIONS");
if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') { http_response_code(200); exit; }

require_once "../config/db_connection.php";
require_once "../app/includes/csrf.php";

function send_response($success, $message, $data = []) {
    echo json_encode(["success" => $success, "message" => $message, "data" => $data]);
    exit;
}

$input = json_decode(file_get_contents("php://input"), true);
if (!$input) send_response(false, "Invalid JSON input.");

$report_id = (int)($input['report_id'] ?? 0);
$user_id = (int)($input['user_id'] ?? ($_SESSION['user_id'] ?? 0));

if ($report_id <= 0) send_response(false, "Report ID is required.");
if ($user_id <= 0) send_response(false, "User ID is required.");

if (!empty($_SESSION['user_id'])) {
    $token = $input['csrf_token'] ?? '';
    if (!is_string($token) || $token === '' || empty($_SESSION['csrf_token'])
        || !hash_equals($_SESSION['csrf_token'], $token)) {
        http_response_code(419);
        send_response(false, "Invalid or expired form session.");
    }
}

$actor_stmt = mysqli_prepare($connection, "SELECT role, sub_role FROM users WHERE id = ? AND status = 'Active' LIMIT 1");
if (!$actor_stmt) send_response(false, "Could not verify your account.");
mysqli_stmt_bind_param($actor_stmt, "i", $user_id);
mysqli_stmt_execute($actor_stmt);
$actor = mysqli_fetch_assoc(mysqli_stmt_get_result($actor_stmt));
if (!$actor) send_response(false, "Your account was not found or is inactive.");

$role = strtolower($actor['role'] ?? '');
$sub_role = strtolower(trim($actor['sub_role'] ?? ''));

if ($role !== 'pcf' && $role !== 'pho') {
    send_response(false, "Only Municipal and Provincial users can mark reports as seen.");
}
if (($role === 'pcf' && in_array($sub_role, ['mayor_kalibo', 'mayor_ibajay'], true))
    || ($role === 'pho' && $sub_role === 'governor')) {
    send_response(false, "You do not have permission to mark reports as seen.");
}

$report_stmt = mysqli_prepare($connection, "SELECT status, referred_to_pho, mdr_seen_at, pdr_seen_at, barangay_id FROM incident_reports WHERE id = ? LIMIT 1");
if (!$report_stmt) send_response(false, "Could not load the report.");
mysqli_stmt_bind_param($report_stmt, "i", $report_id);
mysqli_stmt_execute($report_stmt);
$report = mysqli_fetch_assoc(mysqli_stmt_get_result($report_stmt));
if (!$report) send_response(false, "Report not found.");

if ($role === 'pcf') {
    $municipality = null;
    if ($sub_role === 'mdr_kalibo' || $sub_role === 'mayor_kalibo') $municipality = 'Kalibo';
    elseif ($sub_role === 'mdr_ibajay' || $sub_role === 'mayor_ibajay') $municipality = 'Ibajay';
    if ($municipality !== null) {
        $scope_stmt = mysqli_prepare($connection, "SELECT 1 FROM barangays WHERE id = ? AND municipality = ? LIMIT 1");
        if (!$scope_stmt) send_response(false, "Could not verify report scope.");
        $bid = (int)$report['barangay_id'];
        mysqli_stmt_bind_param($scope_stmt, "is", $bid, $municipality);
        mysqli_stmt_execute($scope_stmt);
        if (!mysqli_fetch_assoc(mysqli_stmt_get_result($scope_stmt))) {
            send_response(false, "This report is outside your municipality.");
        }
    }
}

if ($role === 'pcf') {
    if ($report['status'] !== 'Forwarded to PCF') {
        send_response(true, "Report already seen.", ["is_new" => false]);
    }
    $stmt = mysqli_prepare($connection, "UPDATE incident_reports SET mdr_seen_at = COALESCE(mdr_seen_at, NOW()), mdr_seen_by = COALESCE(mdr_seen_by, ?) WHERE id = ? AND status = 'Forwarded to PCF'");
    if (!$stmt) send_response(false, "Could not mark the report as seen.");
    mysqli_stmt_bind_param($stmt, "ii", $user_id, $report_id);
} else {
    if (!in_array($report['status'], ['Referred to PHO', 'Forwarded to PHO'], true)) {
        send_response(true, "Report already seen.", ["is_new" => false]);
    }
    $stmt = mysqli_prepare($connection, "UPDATE incident_reports SET pdr_seen_at = COALESCE(pdr_seen_at, NOW()), pdr_seen_by = COALESCE(pdr_seen_by, ?) WHERE id = ? AND status IN ('Referred to PHO','Forwarded to PHO')");
    if (!$stmt) send_response(false, "Could not mark the report as seen.");
    mysqli_stmt_bind_param($stmt, "ii", $user_id, $report_id);
}

if (!mysqli_stmt_execute($stmt)) send_response(false, "Could not mark the report as seen.");

send_response(true, "Report marked as seen.", ["is_new" => false]);
