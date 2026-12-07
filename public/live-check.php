<?php
session_start();
header('Content-Type: application/json; charset=UTF-8');
header('Cache-Control: no-store, no-cache, must-revalidate, max-age=0');

if (empty($_SESSION['user_id'])) {
    http_response_code(401);
    echo json_encode(['ok' => false]);
    exit;
}

session_write_close();

$cacheFile = rtrim(sys_get_temp_dir(), '/\\') . DIRECTORY_SEPARATOR . 'obilak_live_check.json';
$cached = @json_decode((string)@file_get_contents($cacheFile), true);
if (is_array($cached) && ($cached['ts'] ?? 0) >= time() - 5) {
    echo json_encode([
        'ok' => true,
        'latest_report_id' => (int)$cached['latest_report_id'],
        'latest_log_id' => (int)$cached['latest_log_id'],
        'latest_alert_id' => (int)$cached['latest_alert_id'],
    ]);
    exit;
}

require_once __DIR__ . '/../config/db_connection.php';

$r1 = @mysqli_fetch_assoc(mysqli_query($connection, "SELECT COALESCE(MAX(id), 0) AS m FROM incident_reports"));
$r2 = @mysqli_fetch_assoc(mysqli_query($connection, "SELECT COALESCE(MAX(id), 0) AS m FROM incident_status_logs"));
$r3 = @mysqli_fetch_assoc(mysqli_query($connection, "SELECT COALESCE(MAX(id), 0) AS m FROM alerts"));
mysqli_close($connection);

$payload = [
    'ts' => time(),
    'latest_report_id' => (int)($r1['m'] ?? 0),
    'latest_log_id' => (int)($r2['m'] ?? 0),
    'latest_alert_id' => (int)($r3['m'] ?? 0),
];
@file_put_contents($cacheFile, json_encode($payload));

echo json_encode([
    'ok' => true,
    'latest_report_id' => $payload['latest_report_id'],
    'latest_log_id' => $payload['latest_log_id'],
    'latest_alert_id' => $payload['latest_alert_id'],
]);

