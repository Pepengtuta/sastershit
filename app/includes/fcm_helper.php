<?php
// Lightweight FCM HTTP v1 helper (zero Composer dependencies, non-blocking).
// Never throws or aborts the caller if Firebase is unreachable or unconfigured.

function fcm_base64url($data) {
    return rtrim(strtr(base64_encode($data), '+/', '-_'), '=');
}

function fcm_load_service_account() {
    $raw = getenv('FIREBASE_SERVICE_ACCOUNT_JSON');
    if (!$raw && isset($_ENV['FIREBASE_SERVICE_ACCOUNT_JSON'])) {
        $raw = $_ENV['FIREBASE_SERVICE_ACCOUNT_JSON'];
    }
    if ($raw) {
        $decoded = json_decode($raw, true);
        if (is_array($decoded) && !empty($decoded['private_key'])) {
            return $decoded;
        }
    }

    $matches = glob(__DIR__ . '/../../TODO/firebaseconfig/*firebase-adminsdk*.json');
    if ($matches && is_readable($matches[0])) {
        $decoded = json_decode((string)file_get_contents($matches[0]), true);
        if (is_array($decoded) && !empty($decoded['private_key'])) {
            return $decoded;
        }
    }
    return null;
}

function fcm_access_token(array $sa) {
    $cacheFile = rtrim(sys_get_temp_dir(), '/\\') . DIRECTORY_SEPARATOR . 'obilak_fcm_token.json';
    $cached = @json_decode((string)@file_get_contents($cacheFile), true);
    if (is_array($cached) && !empty($cached['token']) && ($cached['exp'] ?? 0) > time() + 60) {
        return $cached['token'];
    }

    $now = time();
    $header = fcm_base64url(json_encode(['alg' => 'RS256', 'typ' => 'JWT']));
    $claims = fcm_base64url(json_encode([
        'iss' => $sa['client_email'],
        'scope' => 'https://www.googleapis.com/auth/firebase.messaging',
        'aud' => 'https://oauth2.googleapis.com/token',
        'iat' => $now,
        'exp' => $now + 3600,
    ]));

    $signature = '';
    if (!@openssl_sign("$header.$claims", $signature, $sa['private_key'], OPENSSL_ALGO_SHA256)) {
        return null;
    }

    $jwt = "$header.$claims." . fcm_base64url($signature);
    $ch = curl_init('https://oauth2.googleapis.com/token');
    curl_setopt_array($ch, [
        CURLOPT_POST => true,
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_TIMEOUT => 4,
        CURLOPT_CONNECTTIMEOUT => 3,
        CURLOPT_POSTFIELDS => http_build_query([
            'grant_type' => 'urn:ietf:params:oauth:grant-type:jwt-bearer',
            'assertion' => $jwt,
        ]),
    ]);
    $res = curl_exec($ch);
    $code = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
    curl_close($ch);

    $json = $res ? json_decode($res, true) : null;
    if ($code !== 200 || empty($json['access_token'])) {
        return null;
    }

    @file_put_contents($cacheFile, json_encode([
        'token' => $json['access_token'],
        'exp' => $now + (int)($json['expires_in'] ?? 3500),
    ]));
    return $json['access_token'];
}

function fcm_slug($value) {
    return trim(preg_replace('/[^a-z0-9]+/', '_', strtolower((string)$value)), '_');
}

function fcm_channel_for($type) {
    if ($type === 'alert') return 'alerts_alarm_v1';
    if ($type === 'status') return 'report_status_v1';
    return 'reports_alarm_v1';
}

function fcm_sound_for($type) {
    if ($type === 'alert') return 'alert';
    if ($type === 'status') return 'report_status';
    return 'report';
}

function fcm_topics_for_user($connection, $user_id) {
    $topics = ['all_users'];
    $stmt = mysqli_prepare($connection, "
        SELECT u.role, u.sub_role, u.barangay_id, b.municipality
        FROM users u
        LEFT JOIN barangays b ON b.id = u.barangay_id
        WHERE u.id = ? AND u.status = 'Active'
        LIMIT 1
    ");
    if (!$stmt) return $topics;

    $uid = (int)$user_id;
    mysqli_stmt_bind_param($stmt, 'i', $uid);
    mysqli_stmt_execute($stmt);
    $row = mysqli_fetch_assoc(mysqli_stmt_get_result($stmt));
    if (!$row) return $topics;

    $role = strtolower((string)$row['role']);
    $sub = strtolower((string)($row['sub_role'] ?? ''));

    if ($role === 'barangay' && !empty($row['barangay_id'])) {
        $topics[] = 'barangay_' . (int)$row['barangay_id'];
        if ($sub === 'captain') {
            $topics[] = 'chairman_' . (int)$row['barangay_id'];
        }
    } elseif ($role === 'pcf') {
        $topics[] = 'admins';
        if ($sub === 'mdr_kalibo' || $sub === 'mayor_kalibo') {
            $topics[] = 'mdr_kalibo';
        } elseif ($sub === 'mdr_ibajay' || $sub === 'mayor_ibajay') {
            $topics[] = 'mdr_ibajay';
        } else {
            $topics[] = 'mdr_kalibo';
            $topics[] = 'mdr_ibajay';
        }
    } elseif ($role === 'pho') {
        $topics[] = 'admins';
        $topics[] = 'pho';
    } elseif ($role === 'superadmin') {
        $topics[] = 'admins';
        $topics[] = 'pho';
        $topics[] = 'mdr_kalibo';
        $topics[] = 'mdr_ibajay';
    }

    return array_values(array_unique($topics));
}

function fcm_send_topic($topic, $title, $body, array $data = []) {
    try {
        if (!function_exists('curl_init')) return false;
        $sa = fcm_load_service_account();
        if (!$sa || empty($sa['project_id'])) return false;
        $token = fcm_access_token($sa);
        if (!$token) return false;

        $strData = [];
        foreach ($data as $k => $v) {
            $strData[(string)$k] = (string)$v;
        }
        $strData['title'] = (string)$title;
        $strData['body'] = (string)$body;

        $payload = json_encode([
            'message' => [
                'topic' => fcm_slug($topic),
                'notification' => [
                    'title' => (string)$title,
                    'body' => (string)$body,
                ],
                'data' => $strData,
                'android' => [
                    'priority' => 'HIGH',
                    'notification' => [
                        'channel_id' => fcm_channel_for($strData['type'] ?? ''),
                        'sound' => fcm_sound_for($strData['type'] ?? ''),
                    ],
                ],
                'webpush' => [
                    'headers' => [
                        'Urgency' => 'high',
                    ],
                ],
            ],
        ]);

        $url = 'https://fcm.googleapis.com/v1/projects/' . $sa['project_id'] . '/messages:send';
        $ch = curl_init($url);
        curl_setopt_array($ch, [
            CURLOPT_POST => true,
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_TIMEOUT => 4,
            CURLOPT_CONNECTTIMEOUT => 3,
            CURLOPT_HTTPHEADER => [
                'Authorization: Bearer ' . $token,
                'Content-Type: application/json',
            ],
            CURLOPT_POSTFIELDS => $payload,
        ]);
        $res = curl_exec($ch);
        $code = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
        curl_close($ch);

        if ($code < 200 || $code >= 300) {
            error_log("FCM send failed ($code) topic=$topic: " . (string)$res);
            return false;
        }
        return true;
    } catch (\Throwable $e) {
        error_log("FCM error: " . $e->getMessage());
        return false;
    }
}

function fcm_subscribe_token($fcmToken, array $topics) {
    try {
        if ($fcmToken === '' || empty($topics) || !function_exists('curl_init')) return false;
        $sa = fcm_load_service_account();
        if (!$sa) return false;
        $accessToken = fcm_access_token($sa);
        if (!$accessToken) return false;

        $ok = true;
        foreach ($topics as $topic) {
            $ch = curl_init('https://iid.googleapis.com/iid/v1:batchAdd');
            curl_setopt_array($ch, [
                CURLOPT_POST => true,
                CURLOPT_RETURNTRANSFER => true,
                CURLOPT_TIMEOUT => 4,
                CURLOPT_CONNECTTIMEOUT => 3,
                CURLOPT_HTTPHEADER => [
                    'Authorization: Bearer ' . $accessToken,
                    'access_token_auth: true',
                    'Content-Type: application/json',
                ],
                CURLOPT_POSTFIELDS => json_encode([
                    'to' => '/topics/' . fcm_slug($topic),
                    'registration_tokens' => [$fcmToken],
                ]),
            ]);
            $res = curl_exec($ch);
            $code = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
            curl_close($ch);
            if ($code < 200 || $code >= 300) {
                $ok = false;
                error_log("FCM subscribe failed ($code) topic=$topic: " . (string)$res);
            }
        }
        return $ok;
    } catch (\Throwable $e) {
        error_log("FCM subscribe error: " . $e->getMessage());
        return false;
    }
}

