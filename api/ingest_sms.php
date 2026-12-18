<?php
header("Content-Type: application/json; charset=UTF-8");
header("Access-Control-Allow-Origin: *");
header("Access-Control-Allow-Headers: Content-Type, X-Ingest-Key");
header("Access-Control-Allow-Methods: POST, OPTIONS");

if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') {
    http_response_code(200);
    exit;
}

require_once "../config/db_connection.php";
require_once "../app/includes/fcm_helper.php";

function sms_response($success, $message, $data = [], $code = 200) {
    http_response_code($code);
    echo json_encode([
        "success" => $success,
        "message" => $message,
        "data" => $data,
    ]);
    exit;
}

function sms_col_exists($connection, $table, $column) {
    $table = mysqli_real_escape_string($connection, $table);
    $column = mysqli_real_escape_string($connection, $column);
    $res = mysqli_query($connection, "SHOW COLUMNS FROM `$table` LIKE '$column'");
    return $res && mysqli_num_rows($res) > 0;
}

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    sms_response(false, "Use POST.", [], 405);
}

$raw = file_get_contents("php://input");
$input = json_decode($raw, true);
if (!is_array($input)) {
    $input = $_POST;
}

$expectedSecret = trim((string)env('SMS_INGEST_SECRET', ''));
if ($expectedSecret !== '') {
    $provided = trim((string)($_SERVER['HTTP_X_INGEST_KEY'] ?? $input['secret'] ?? ''));
    if (!hash_equals($expectedSecret, $provided)) {
        sms_response(false, "Unauthorized.", [], 401);
    }
}

$sender = substr(trim((string)($input['sender'] ?? $input['from'] ?? '')), 0, 32);
$message = trim((string)($input['message'] ?? $input['body'] ?? $input['text'] ?? ''));

if ($message !== '' && preg_match('/^test(\s+message)?$/i', $message)) {
    sms_response(true, "SMS webhook test OK.", ["test" => true]);
}

// Supports both readable format:
//   UGYON REPORT
//   Type: <type> | Brgy: <brgy_id> | U: <user_id>
//   Aff: <a> | Inj: <i> | Dead: <d> | Miss: <m>
//   Road: <road>
//   Notes: <notes>
//   Ref: <uuid32>
// and legacy pipe format:
//   UGYON|v1|<uuid32>|<user_id>|<brgy_id>|<type>|<aff>,<inj>,<dead>,<miss>|<road>|<notes>
$hex = '';
$user_id = 0;
$barangay_id = 0;
$disaster_type = '';
$affected = 0;
$injured = 0;
$dead = 0;
$missing = 0;
$roadRaw = 'Passable';
$notes = '';

$parts = explode('|', $message, 9);
if (count($parts) >= 8 && strtoupper($parts[0]) === 'UGYON' && strtolower($parts[1]) === 'v1') {
    $hex = strtolower(trim($parts[2]));
    $user_id = (int)$parts[3];
    $barangay_id = (int)$parts[4];
    $disaster_type = trim($parts[5]);
    $counts = array_map('intval', explode(',', $parts[6]));
    $affected = max(0, $counts[0] ?? 0);
    $injured  = max(0, $counts[1] ?? 0);
    $dead     = max(0, $counts[2] ?? 0);
    $missing  = max(0, $counts[3] ?? 0);
    $roadRaw  = trim($parts[7]);
    $notes    = trim((string)($parts[8] ?? ''));
} elseif (preg_match('/^Disaster\s+Type\s*:/im', $message)) {
    if (preg_match('/Disaster\s+Type\s*:\s*([^\r\n]+)/i', $message, $m)) {
        $disaster_type = trim($m[1]);
    }
    if (preg_match('/Barangay\s*:\s*[^\r\n]*?\bID:\s*(\d+)/i', $message, $m)) {
        $barangay_id = (int)$m[1];
    }
    if (preg_match('/Reported\s+by\s*:\s*[^\r\n]*?\bU:\s*(\d+)/i', $message, $m)) {
        $user_id = (int)$m[1];
    }
    if (preg_match('/Affected\s*:\s*(\d+)/i', $message, $m)) {
        $affected = (int)$m[1];
    }
    if (preg_match('/Injured\s*:\s*(\d+)/i', $message, $m)) {
        $injured = (int)$m[1];
    }
    if (preg_match('/Dead\s*:\s*(\d+)/i', $message, $m)) {
        $dead = (int)$m[1];
    }
    if (preg_match('/Missing\s*:\s*(\d+)/i', $message, $m)) {
        $missing = (int)$m[1];
    }
    if (preg_match('/Road\s+Status\s*:\s*([^|\r\n]+)/i', $message, $m)) {
        $roadRaw = trim($m[1]);
    }
    if (preg_match('/Notes\s*:\s*([^\r\n]+)/i', $message, $m)) {
        $notes = trim($m[1]);
    }
    if (preg_match('/Ref\s*:\s*([0-9a-f]{32})/i', $message, $m)) {
        $hex = strtolower($m[1]);
    }
} elseif (preg_match('/^UGYON\s+REPORT\b/i', $message)) {
    if (preg_match('/Type:\s*([^|\r\n]+)\|\s*Brgy:\s*(\d+)\s*\|\s*U:\s*(\d+)/i', $message, $m)) {
        $disaster_type = trim($m[1]);
        $barangay_id = (int)$m[2];
        $user_id = (int)$m[3];
    }
    if (preg_match('/Aff:\s*(\d+)\s*\|\s*Inj:\s*(\d+)\s*\|\s*Dead:\s*(\d+)\s*\|\s*Miss:\s*(\d+)/i', $message, $m)) {
        $affected = (int)$m[1];
        $injured  = (int)$m[2];
        $dead     = (int)$m[3];
        $missing  = (int)$m[4];
    }
    if (preg_match('/Road:\s*([^\r\n]+)/i', $message, $m)) {
        $roadRaw = trim($m[1]);
    }
    if (preg_match('/Notes:\s*([^\r\n]+)/i', $message, $m)) {
        $notes = trim($m[1]);
    }
    if (preg_match('/Ref:\s*([0-9a-f]{32})/i', $message, $m)) {
        $hex = strtolower($m[1]);
    }
} else {
    error_log("ingest_sms 400 unsupported format: " . substr($message, 0, 120));
    sms_response(false, "Unsupported SMS format.", [], 400);
}

if (!preg_match('/^[0-9a-f]{32}$/', $hex)) {
    error_log("ingest_sms 400 invalid uuid: $hex");
    sms_response(false, "Invalid report UUID.", [], 400);
}
$client_uuid = sprintf(
    '%s-%s-%s-%s-%s',
    substr($hex, 0, 8),
    substr($hex, 8, 4),
    substr($hex, 12, 4),
    substr($hex, 16, 4),
    substr($hex, 20, 12)
);

$roadMap = ['P' => 'Passable', 'PP' => 'Partially Passable', 'O' => 'Obstructed'];
$road_status = $roadMap[strtoupper($roadRaw)]
    ?? (in_array($roadRaw, ['Passable', 'Partially Passable', 'Obstructed'], true) ? $roadRaw : 'Passable');
if ($notes === '') {
    $notes = 'Submitted via SMS.';
}

if ($user_id <= 0 || $barangay_id <= 0 || $disaster_type === '') {
    sms_response(false, "Missing user_id, barangay_id, or disaster_type.", [], 400);
}

$has_uuid = sms_col_exists($connection, 'incident_reports', 'client_uuid');
if ($has_uuid) {
    $dupStmt = mysqli_prepare($connection, "SELECT id, user_id, status FROM incident_reports WHERE client_uuid = ? LIMIT 1");
    mysqli_stmt_bind_param($dupStmt, "s", $client_uuid);
    mysqli_stmt_execute($dupStmt);
    $dup = mysqli_fetch_assoc(mysqli_stmt_get_result($dupStmt));
    mysqli_stmt_free_result($dupStmt);
    if ($dup) {
        sms_response(true, "Incident report already exists.", [
            "incident_id" => (int)$dup['id'],
            "status" => $dup['status'],
            "already_exists" => true,
        ]);
    }
}

$actorStmt = mysqli_prepare($connection, "SELECT id, name, barangay_id, status FROM users WHERE id = ? LIMIT 1");
mysqli_stmt_bind_param($actorStmt, "i", $user_id);
mysqli_stmt_execute($actorStmt);
$actor = mysqli_fetch_assoc(mysqli_stmt_get_result($actorStmt));
mysqli_stmt_free_result($actorStmt);
if (!$actor || $actor['status'] !== 'active' || (int)$actor['barangay_id'] !== $barangay_id) {
    sms_response(false, "Reporter account is not valid for this barangay.", [], 403);
}

$cols = ['user_id', 'barangay_id', 'disaster_type', 'evacuation_needed', 'description', 'affected_people', 'injured', 'dead', 'missing', 'status'];
$ph   = ['?', '?', '?', '?', '?', '?', '?', '?', '?', '?'];
$types = 'iisssiiiis';
$vals  = [$user_id, $barangay_id, $disaster_type, 'No', $notes, $affected, $injured, $dead, $missing, 'Pending'];

if (sms_col_exists($connection, 'incident_reports', 'incident_datetime')) {
    $cols[] = 'incident_datetime';
    $ph[] = 'NOW()';
}
if (sms_col_exists($connection, 'incident_reports', 'road_status')) {
    $cols[] = 'road_status';
    $ph[] = '?';
    $types .= 's';
    $vals[] = $road_status;
}
if (sms_col_exists($connection, 'incident_reports', 'referred_to_pho')) {
    $cols[] = 'referred_to_pho';
    $ph[] = '?';
    $types .= 'i';
    $vals[] = 0;
}
if ($has_uuid) {
    $cols[] = 'client_uuid';
    $ph[] = '?';
    $types .= 's';
    $vals[] = $client_uuid;
}
if (sms_col_exists($connection, 'incident_reports', 'source')) {
    $cols[] = 'source';
    $ph[] = '?';
    $types .= 's';
    $vals[] = 'sms';
}
if ($sender !== '' && sms_col_exists($connection, 'incident_reports', 'sms_sender')) {
    $cols[] = 'sms_sender';
    $ph[] = '?';
    $types .= 's';
    $vals[] = $sender;
}

$colsSql = implode(', ', $cols) . ', created_at';
$phSql   = implode(', ', $ph) . ', NOW()';
$ins = mysqli_prepare($connection, "INSERT INTO incident_reports ($colsSql) VALUES ($phSql)");
mysqli_stmt_bind_param($ins, $types, ...$vals);

if (!mysqli_stmt_execute($ins)) {
    if ($has_uuid && mysqli_errno($connection) === 1062) {
        $dupStmt = mysqli_prepare($connection, "SELECT id, status FROM incident_reports WHERE client_uuid = ? LIMIT 1");
        mysqli_stmt_bind_param($dupStmt, "s", $client_uuid);
        mysqli_stmt_execute($dupStmt);
        $dup = mysqli_fetch_assoc(mysqli_stmt_get_result($dupStmt));
        if ($dup) {
            sms_response(true, "Incident report already exists.", [
                "incident_id" => (int)$dup['id'],
                "status" => $dup['status'],
                "already_exists" => true,
            ]);
        }
    }
    sms_response(false, "Failed to save SMS report.", [], 500);
}

$incident_id = (int)mysqli_insert_id($connection);

if (mysqli_query($connection, "SHOW TABLES LIKE 'incident_status_logs'")) {
    $logStmt = mysqli_prepare($connection, "INSERT INTO incident_status_logs (incident_report_id, old_status, new_status, remarks, updated_by, created_at) VALUES (?, NULL, 'Pending', 'Report submitted via SMS.', ?, NOW())");
    if ($logStmt) {
        mysqli_stmt_bind_param($logStmt, "ii", $incident_id, $user_id);
        @mysqli_stmt_execute($logStmt);
    }
}

$bStmt = mysqli_prepare($connection, "SELECT name FROM barangays WHERE id = ? LIMIT 1");
if ($bStmt) {
    mysqli_stmt_bind_param($bStmt, "i", $barangay_id);
    mysqli_stmt_execute($bStmt);
    if ($bRow = mysqli_fetch_assoc(mysqli_stmt_get_result($bStmt))) {
        fcm_send_topic('chairman_' . $barangay_id, 'New SMS Report Pending Review', "{$actor['name']} reported $disaster_type in {$bRow['name']} via SMS.", [
            'type' => 'incident',
            'report_id' => $incident_id,
        ]);
    }
}

sms_response(true, "SMS report saved.", [
    "incident_id" => $incident_id,
    "status" => "Pending",
    "source" => "sms",
]);

