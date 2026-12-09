<?php
session_start();
require_once __DIR__ . "/../includes/csrf.php";
csrf_verify();
include "../../config/db_connection.php";
require_once __DIR__ . "/../includes/fcm_helper.php";

if (!isset($_SESSION['user_id'])) {
    header("Location: ../../public/login.php");
    exit;
}

    // Municipal manages status on all reports. Chairman can review/forward/dismiss. Provincial can respond/resolve on referred reports.
$V_role = $_SESSION['role'] ?? '';
$V_sub_role = $_SESSION['sub_role'] ?? '';

// Mayor observers are read-only and cannot change report status.
require_once __DIR__ . "/../includes/functions.php";
if (is_readonly_role($V_role, $V_sub_role)) {
    header("Location: ../../public/incident-reports.php");
    exit;
}

$V_is_captain = ($V_role === 'barangay' && $V_sub_role === 'captain');
$V_is_pcf = ($V_role === 'pcf');
$V_is_pho = ($V_role === 'pho');

if (!$V_is_captain && !$V_is_pcf && !$V_is_pho) {
    header("Location: ../../public/incident-reports.php");
    exit;
}

$V_user_id = (int)$_SESSION['user_id'];
$V_report_id = (int)($_POST['report_id'] ?? 0);
$V_status = trim($_POST['status'] ?? '');
$V_remarks = trim($_POST['remarks'] ?? '');
$V_return_page = trim($_POST['return_page'] ?? 'incident-reports.php');

$V_allowed_pages = ['incident-reports.php', 'review-reports.php', 'health-reports.php', 'dashboard.php'];

if (!in_array($V_return_page, $V_allowed_pages)) {
    $V_return_page = 'incident-reports.php';
}

    // Chairman can only set: Reviewed, Forwarded to Municipal, Dismissed.
// Municipal can set: Verified (legacy), Responding, Referred to Provincial, Resolved, Dismissed.
// Provincial can set: Responding, Resolved.
$V_allowed_status = ['Reviewed', 'Forwarded to PCF', 'Verified', 'Responding', 'Referred to PHO', 'Resolved', 'Dismissed'];

if ($V_report_id <= 0 || !in_array($V_status, $V_allowed_status)) {
    header("Location: ../../public/$V_return_page?error=1");
    exit;
}

// Enforce role-specific status transitions.
if ($V_is_captain && !in_array($V_status, ['Reviewed', 'Forwarded to PCF', 'Dismissed'])) {
    header("Location: ../../public/$V_return_page?error=1");
    exit;
}
if ($V_is_pcf && !in_array($V_status, ['Verified', 'Responding', 'Referred to PHO', 'Resolved', 'Dismissed'])) {
    header("Location: ../../public/$V_return_page?error=1");
    exit;
}
if ($V_is_pho && !in_array($V_status, ['Responding', 'Resolved'])) {
    header("Location: ../../public/$V_return_page?error=1");
    exit;
}

$GetOldQuery = "SELECT * FROM incident_reports WHERE id = ? LIMIT 1";
$get_stmt = mysqli_prepare($connection, $GetOldQuery);
mysqli_stmt_bind_param($get_stmt, "i", $V_report_id);
mysqli_stmt_execute($get_stmt);
$GetOldResult = mysqli_stmt_get_result($get_stmt);
$OldRow = mysqli_fetch_assoc($GetOldResult);

if (!$OldRow) {
    header("Location: ../../public/$V_return_page?error=1");
    exit;
}

$V_old_status = $OldRow['status'];

// Municipal and Provincial may act directly on reports in their queue.
if ($V_is_pcf && !in_array($V_old_status, ['Forwarded to PCF', 'Verified', 'Responding', 'Referred to PHO', 'Resolved', 'Dismissed'])) {
    header("Location: ../../public/$V_return_page?error=1");
    exit;
}
if ($V_is_pho && !in_array($V_old_status, ['Referred to PHO', 'Forwarded to PHO', 'Responding', 'Resolved'])) {
    header("Location: ../../public/$V_return_page?error=1");
    exit;
}

mysqli_begin_transaction($connection);

try {
    $V_set = "status = ?";
    $V_update_params = [$V_status];
    $V_update_types = "s";

    if ($V_status === 'Referred to PHO') {
        $V_set .= ", referred_to_pho = 1, pdr_seen_at = NULL, pdr_seen_by = NULL";
    } elseif ($V_status === 'Forwarded to PCF') {
        $V_set .= ", mdr_seen_at = NULL, mdr_seen_by = NULL";
    }

    if ($V_is_pcf) {
        $V_set .= ", mdr_seen_at = COALESCE(mdr_seen_at, NOW()), mdr_seen_by = COALESCE(mdr_seen_by, ?)";
        $V_update_params[] = $V_user_id;
        $V_update_types .= "i";
    }
    if ($V_is_pho) {
        $V_set .= ", pdr_seen_at = COALESCE(pdr_seen_at, NOW()), pdr_seen_by = COALESCE(pdr_seen_by, ?)";
        $V_update_params[] = $V_user_id;
        $V_update_types .= "i";
    }

    $V_update_params[] = $V_report_id;
    $V_update_types .= "i";
    $UpdateQuery = "UPDATE incident_reports SET $V_set WHERE id = ?";

    $update_stmt = mysqli_prepare($connection, $UpdateQuery);
    mysqli_stmt_bind_param($update_stmt, $V_update_types, ...$V_update_params);

    if (!mysqli_stmt_execute($update_stmt)) {
        throw new Exception(mysqli_error($connection));
    }

    if ($V_old_status != $V_status) {
        if ($V_remarks == '') {
            $V_remarks = "Status updated from $V_old_status to $V_status.";
        }

        $LogQuery = "INSERT INTO incident_status_logs
                     (incident_report_id, old_status, new_status, remarks, updated_by)
                     VALUES (?, ?, ?, ?, ?)";
        $log_stmt = mysqli_prepare($connection, $LogQuery);
        mysqli_stmt_bind_param($log_stmt, "isssi", $V_report_id, $V_old_status, $V_status, $V_remarks, $V_user_id);

        if (!mysqli_stmt_execute($log_stmt)) {
            throw new Exception(mysqli_error($connection));
        }
    }

    mysqli_commit($connection);

    if (!empty($OldRow['barangay_id'])) {
        fcm_send_topic('barangay_' . (int)$OldRow['barangay_id'], 'Report Status Updated', "Report #$V_report_id is now $V_status.", [
            'type' => 'status',
            'report_id' => $V_report_id,
            'status' => $V_status,
        ]);
    }
    if ($V_status === 'Referred to PHO') {
        fcm_send_topic('pho', 'Report Escalated to PHO', "Report #$V_report_id was referred to PHO.", [
            'type' => 'status',
            'report_id' => $V_report_id,
            'status' => $V_status,
        ]);
    } elseif ($V_status === 'Forwarded to PCF' && !empty($OldRow['barangay_id'])) {
        $bStmt = mysqli_prepare($connection, "SELECT municipality FROM barangays WHERE id = ? LIMIT 1");
        if ($bStmt) {
            $bid = (int)$OldRow['barangay_id'];
            mysqli_stmt_bind_param($bStmt, 'i', $bid);
            mysqli_stmt_execute($bStmt);
            if ($bRow = mysqli_fetch_assoc(mysqli_stmt_get_result($bStmt))) {
                fcm_send_topic('mdr_' . fcm_slug($bRow['municipality']), 'Report Forwarded to MDR', "Report #$V_report_id is awaiting MDR review.", [
                    'type' => 'status',
                    'report_id' => $V_report_id,
                    'status' => $V_status,
                ]);
            }
        }
    }

    header("Location: ../../public/$V_return_page?updated=1");
    exit;
} catch (Exception $e) {
    mysqli_rollback($connection);
    error_log("Transaction error: " . $e->getMessage());
    echo "Something went wrong. Please try again.";
}
?>
