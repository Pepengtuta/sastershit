<?php
session_start();
header('Content-Type: application/json; charset=UTF-8');

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    echo json_encode(['success' => false, 'message' => 'POST required.']);
    exit;
}

if (empty($_SESSION['user_id'])) {
    http_response_code(401);
    echo json_encode(['success' => false, 'message' => 'Not authenticated.']);
    exit;
}

$uid = (int)$_SESSION['user_id'];
session_write_close();

require_once __DIR__ . '/../config/db_connection.php';
require_once __DIR__ . '/../app/includes/fcm_helper.php';

$input = json_decode((string)file_get_contents('php://input'), true);
$token = trim((string)($input['token'] ?? ''));
if ($token === '') {
    echo json_encode(['success' => false, 'message' => 'Token required.']);
    exit;
}

$topics = fcm_topics_for_user($connection, $uid);
$subscribed = fcm_subscribe_token($token, $topics);
mysqli_close($connection);

echo json_encode([
    'success' => $subscribed,
    'topics' => $topics,
]);

