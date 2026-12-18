import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'auth_service.dart';
import 'report_queue_repository.dart';

class SmsSettings {
  final String gatewayNumber;
  final String backupMode; // 'none', 'bnet', 'ssmmss'
  final String bnetUrl;
  final String ssmmssUrl;
  final String ssmmssApiKey;
  final bool receiverEnabled;
  final String ingestUrl;
  final String ingestSecret;

  const SmsSettings({
    required this.gatewayNumber,
    required this.backupMode,
    required this.bnetUrl,
    required this.ssmmssUrl,
    required this.ssmmssApiKey,
    this.receiverEnabled = false,
    this.ingestUrl = SmsFallbackService.defaultIngestUrl,
    this.ingestSecret = '',
  });
}

class SmsSendResult {
  final bool success;
  final String message;

  const SmsSendResult({required this.success, required this.message});
}

/// Sends queued incident reports over SMS when internet is unavailable:
/// 1) Phone SIM via Android SmsManager MethodChannel
/// 2) Configured backup gateway (Ugyon Gateway, or ssmmss API)
/// 3) Device SMS compose sheet (`sms:` URI)
class SmsFallbackService {
  static const _channel = MethodChannel('ugyon/sms');

  static const _kNumber = 'sms_gateway_number';
  static const _kMode = 'sms_backup_mode';
  static const _kBnetUrl = 'sms_bnet_url';
  static const _kSsmmssUrl = 'sms_ssmmss_url';
  static const _kSsmmssKey = 'sms_ssmmss_key';
  static const _kReceiverEnabled = 'sms_receiver_enabled';
  static const _kIngestUrl = 'sms_ingest_url';
  static const _kIngestSecret = 'sms_ingest_secret';
  static const _kSentUuids = 'sms_sent_uuids';

  static const String defaultIngestUrl = 'https://ugyn.online/api/ingest_sms.php';

  // Default receiver SIM (can be overridden anytime in SMS Settings).
  static const String defaultGatewayNumber = String.fromEnvironment(
    'SMS_GATEWAY_NUMBER',
    defaultValue: '',
  );

  static Future<SmsSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    return SmsSettings(
      gatewayNumber: prefs.getString(_kNumber) ?? defaultGatewayNumber,
      backupMode: prefs.getString(_kMode) ?? 'none',
      bnetUrl: prefs.getString(_kBnetUrl) ?? '',
      ssmmssUrl: prefs.getString(_kSsmmssUrl) ?? '',
      ssmmssApiKey: prefs.getString(_kSsmmssKey) ?? '',
      receiverEnabled: prefs.getBool(_kReceiverEnabled) ?? false,
      ingestUrl: prefs.getString(_kIngestUrl) ?? defaultIngestUrl,
      ingestSecret: prefs.getString(_kIngestSecret) ?? '',
    );
  }

  static Future<void> saveSettings(SmsSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kNumber, settings.gatewayNumber.trim());
    await prefs.setString(_kMode, settings.backupMode);
    await prefs.setString(_kBnetUrl, settings.bnetUrl.trim());
    await prefs.setString(_kSsmmssUrl, settings.ssmmssUrl.trim());
    await prefs.setString(_kSsmmssKey, settings.ssmmssApiKey.trim());
    await prefs.setBool(_kReceiverEnabled, settings.receiverEnabled);
    await prefs.setString(
      _kIngestUrl,
      settings.ingestUrl.trim().isEmpty ? defaultIngestUrl : settings.ingestUrl.trim(),
    );
    await prefs.setString(_kIngestSecret, settings.ingestSecret.trim());
  }

  static Future<bool> requestReceiveSmsPermission() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('requestReceiveSmsPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<SmsSendResult> testReceiverEndpoint(
    String rawUrl,
    String secret,
  ) async {
    final url = _normalizeBaseUrl(rawUrl);
    if (url.isEmpty) {
      return const SmsSendResult(success: false, message: 'Enter Ingest URL first.');
    }
    try {
      final headers = <String, String>{'Content-Type': 'application/json'};
      final key = secret.trim();
      if (key.isNotEmpty) headers['X-Ingest-Key'] = key;

      final res = await http
          .post(
            Uri.parse(url),
            headers: headers,
            body: jsonEncode({'sender': 'test', 'message': 'Test message'}),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return const SmsSendResult(
          success: true,
          message: 'Receiver endpoint is reachable and key accepted.',
        );
      }
      if (res.statusCode == 401 || res.statusCode == 403) {
        return const SmsSendResult(
          success: false,
          message: 'Invalid Ingest Secret (HTTP 401).',
        );
      }
      return SmsSendResult(
        success: false,
        message: 'Endpoint returned HTTP ${res.statusCode}.',
      );
    } catch (_) {
      return const SmsSendResult(
        success: false,
        message: 'Receiver endpoint unreachable.',
      );
    }
  }

  static Future<Set<String>> loadSentUuids() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_kSentUuids) ?? const <String>[]).toSet();
  }

  static Future<void> _markUuidSent(String uuid) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_kSentUuids) ?? <String>[];
    if (!list.contains(uuid)) {
      list.add(uuid);
      await prefs.setStringList(_kSentUuids, list);
    }
  }

  static String formatCompactReport(QueuedReport record) {
    final p = record.payload;
    final hex = record.clientUuid.replaceAll('-', '').toLowerCase();
    final type = _ascii(p['disaster_type']?.toString().trim() ?? 'Incident');
    final brgyName = (AuthService.currentBarangayName ?? '').trim();
    final brgyId = record.barangayId ?? 0;
    final brgyLabel = brgyName.isNotEmpty ? '$brgyName (ID: $brgyId)' : 'ID: $brgyId';
    final aff = p['affected_people'] ?? 0;
    final inj = p['injured'] ?? 0;
    final miss = p['missing'] ?? 0;
    final dead = int.tryParse(p['dead']?.toString() ?? '0') ?? 0;

    final buf = StringBuffer();
    void line(String label, String val) =>
        buf.writeln('${label.padRight(13)} : ${_ascii(val)}');
    void opt(String label, dynamic val) {
      final t = (val?.toString() ?? '').trim();
      if (t.isNotEmpty && t != 'null') line(label, t);
    }

    line('Disaster Type', type);
    line('Barangay', brgyLabel);
    line('Affected', '$aff');
    line('Injured', '$inj');
    line('Missing', '$miss');
    if (dead > 0) line('Dead', '$dead');

    final hh = int.tryParse(p['evac_households']?.toString() ?? '0') ?? 0;
    final ad = int.tryParse(p['evac_adults']?.toString() ?? '0') ?? 0;
    final ch = int.tryParse(p['evac_children']?.toString() ?? '0') ?? 0;
    final fm = int.tryParse(p['evac_members']?.toString() ?? '0') ?? 0;
    final evacTokens = <String>[
      if (hh > 0) '#HH $hh',
      if (ad > 0) '#A $ad',
      if (ch > 0) '#C $ch',
      if (fm > 0) '#FM $fm',
    ];
    if (evacTokens.isNotEmpty) {
      buf.writeln(evacTokens.join(' '));
    }

    opt('Evac Needed', p['evacuation_needed']);

    final road = (p['road_status']?.toString() ?? '').trim();
    if (road.isNotEmpty && road != 'null') {
      final cause = (p['road_blockage_causes']?.toString() ?? '').trim();
      line('Road Status', (cause.isEmpty || cause == 'null') ? road : '$road | $cause');
    }
    opt('Road Name', p['road_location']);
    opt('Location', p['exact_location']);
    opt('Notes', p['description']);

    final reporter = (AuthService.currentName ?? 'Reporter').trim();
    line('Reported by', '$reporter (U: ${record.userId})');
    line('Time', _formatSmsTime(record.createdAt.toLocal()));

    final lat = double.tryParse(p['latitude']?.toString() ?? '');
    final lng = double.tryParse(p['longitude']?.toString() ?? '');
    if (lat != null && lng != null) {
      line('Coordinates', '${lat.toStringAsFixed(6)}, ${lng.toStringAsFixed(6)}');
    }

    line('Ref', hex);
    return buf.toString().trimRight();
  }

  static String _ascii(String value) {
    final buf = StringBuffer();
    for (final unit in value.runes) {
      buf.write(unit <= 126 ? String.fromCharCode(unit) : '?');
    }
    return buf.toString();
  }

  static String _formatSmsTime(DateTime dt) {
    final two = (int n) => n.toString().padLeft(2, '0');
    final h12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final ampm = dt.hour < 12 ? 'AM' : 'PM';
    final yr = (dt.year % 100).toString().padLeft(2, '0');
    return '${dt.month}/${dt.day}/$yr $h12:${two(dt.minute)}$ampm';
  }

  static Future<SmsSendResult> testUgyonGateway(String rawUrl) async {
    final base = _normalizeGatewayUrl(rawUrl);
    if (base.isEmpty) {
      return const SmsSendResult(
        success: false,
        message: 'Enter the Ugyon Gateway URL first.',
      );
    }
    try {
      final res = await http
          .get(Uri.parse('$base/status'))
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200 && res.body.toLowerCase().contains('alive')) {
        return const SmsSendResult(
          success: true,
          message: 'Ugyon Gateway is alive.',
        );
      }
      return SmsSendResult(
        success: false,
        message: 'Gateway responded with HTTP ${res.statusCode}.',
      );
    } on TimeoutException {
      return const SmsSendResult(
        success: false,
        message: 'Gateway timed out. Check Wi-Fi/hotspot and IP:8030.',
      );
    } catch (e) {
      return SmsSendResult(
        success: false,
        message: 'Could not reach gateway: ${_shortError(e)}',
      );
    }
  }

  static Future<SmsSendResult> testSsmmssGateway(
    String rawUrl,
    String apiKey,
  ) async {
    final base = _normalizeBaseUrl(rawUrl);
    final key = apiKey.trim();
    if (base.isEmpty || key.isEmpty) {
      return const SmsSendResult(
        success: false,
        message: 'Enter both ssmmss Base URL and API Key.',
      );
    }
    try {
      final res = await http
          .get(
            Uri.parse('$base/v1/devices'),
            headers: {
              'Authorization': 'Bearer $key',
              'x-api-key': key,
            },
          )
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        return const SmsSendResult(
          success: true,
          message: 'ssmmss URL and API key are valid.',
        );
      }
      if (res.statusCode == 401 || res.statusCode == 403) {
        return const SmsSendResult(
          success: false,
          message: 'Invalid ssmmss API key.',
        );
      }
      return SmsSendResult(
        success: false,
        message: 'ssmmss returned HTTP ${res.statusCode}.',
      );
    } catch (_) {
      return const SmsSendResult(
        success: false,
        message: 'ssmmss server unreachable.',
      );
    }
  }

  static Future<SmsSendResult> sendQueuedReport(QueuedReport record) async {
    final settings = await loadSettings();
    final number = settings.gatewayNumber.trim();
    if (number.isEmpty) {
      return const SmsSendResult(
        success: false,
        message: 'Set the Gateway Receiver Number in SMS Settings first.',
      );
    }

    final body = formatCompactReport(record);

    // 1. Direct Phone SIM via Android SmsManager MethodChannel
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final ok = await _channel.invokeMethod<bool>('sendSms', {
          'receiver': number,
          'message': body,
        });
        if (ok == true) {
          await _markUuidSent(record.clientUuid);
          return const SmsSendResult(
            success: true,
            message: 'Report sent via Phone SIM SMS.',
          );
        }
      } catch (e) {
        debugPrint('Direct SIM SMS fallback failed: $e');
      }
    }

    // 2. Backup Gateway (Ugyon Gateway or ssmmss)
    if (settings.backupMode == 'bnet' && settings.bnetUrl.trim().isNotEmpty) {
      final base = _normalizeGatewayUrl(settings.bnetUrl);
      try {
        final res = await http
            .post(
              Uri.parse('$base/send'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({'receiver': number, 'message': body}),
            )
            .timeout(const Duration(seconds: 8));
        if (res.statusCode == 200) {
          await _markUuidSent(record.clientUuid);
          return const SmsSendResult(
            success: true,
            message: 'Report sent via Ugyon Gateway.',
          );
        }
      } catch (e) {
        debugPrint('bnetlocal SMS failed: $e');
      }
    } else if (settings.backupMode == 'ssmmss' &&
        settings.ssmmssUrl.trim().isNotEmpty &&
        settings.ssmmssApiKey.trim().isNotEmpty) {
      final base = _normalizeBaseUrl(settings.ssmmssUrl);
      try {
        final res = await http
            .post(
              Uri.parse('$base/v1/messages/send'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer ${settings.ssmmssApiKey.trim()}',
                'x-api-key': settings.ssmmssApiKey.trim(),
              },
              body: jsonEncode({'to': number, 'body': body}),
            )
            .timeout(const Duration(seconds: 8));
        if (res.statusCode >= 200 && res.statusCode < 300) {
          await _markUuidSent(record.clientUuid);
          return const SmsSendResult(
            success: true,
            message: 'Report sent via ssmmss.',
          );
        }
      } catch (e) {
        debugPrint('ssmmss SMS failed: $e');
      }
    }

    // 3. Final fallback: open device SMS compose screen pre-filled
    final uri = Uri.parse('sms:$number?body=${Uri.encodeComponent(body)}');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
      await _markUuidSent(record.clientUuid);
      return const SmsSendResult(
        success: true,
        message: 'Opened SMS app. Tap Send to complete.',
      );
    }

    return const SmsSendResult(
      success: false,
      message: 'Could not send SMS. Check SIM permission or backup gateway.',
    );
  }

  static String _normalizeGatewayUrl(String raw) {
    final base = _normalizeBaseUrl(raw);
    if (base.isEmpty) return '';
    final uri = Uri.tryParse(base);
    if (uri != null && !uri.hasPort) {
      return '$base:8030';
    }
    return base;
  }

  static String _shortError(Object error) {
    final text = error.toString();
    if (text.contains('Connection refused')) {
      return 'connection refused (is Ugyon Gateway open?)';
    }
    if (text.contains('Network is unreachable') || text.contains('No route')) {
      return 'no route (are both phones on the same Wi-Fi?)';
    }
    final first = text.split('\n').first;
    return first.length > 60 ? '${first.substring(0, 60)}...' : first;
  }

  static String _normalizeBaseUrl(String raw) {
    final trimmed = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    return 'http://$trimmed';
  }
}

