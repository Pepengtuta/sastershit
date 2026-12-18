import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'report_queue_repository.dart';

class SmsSettings {
  final String gatewayNumber;
  final String backupMode; // 'none', 'bnet', 'ssmmss'
  final String bnetUrl;
  final String ssmmssUrl;
  final String ssmmssApiKey;

  const SmsSettings({
    required this.gatewayNumber,
    required this.backupMode,
    required this.bnetUrl,
    required this.ssmmssUrl,
    required this.ssmmssApiKey,
  });
}

class SmsSendResult {
  final bool success;
  final String message;

  const SmsSendResult({required this.success, required this.message});
}

/// Sends queued incident reports over SMS when internet is unavailable:
/// 1) Phone SIM via Android SmsManager MethodChannel
/// 2) Configured backup gateway (Ugyon Gateway / bnetlocal, or ssmmss API)
/// 3) Device SMS compose sheet (`sms:` URI)
class SmsFallbackService {
  static const _channel = MethodChannel('ugyon/sms');

  static const _kNumber = 'sms_gateway_number';
  static const _kMode = 'sms_backup_mode';
  static const _kBnetUrl = 'sms_bnet_url';
  static const _kSsmmssUrl = 'sms_ssmmss_url';
  static const _kSsmmssKey = 'sms_ssmmss_key';
  static const _kSentUuids = 'sms_sent_uuids';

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
    );
  }

  static Future<void> saveSettings(SmsSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kNumber, settings.gatewayNumber.trim());
    await prefs.setString(_kMode, settings.backupMode);
    await prefs.setString(_kBnetUrl, settings.bnetUrl.trim());
    await prefs.setString(_kSsmmssUrl, settings.ssmmssUrl.trim());
    await prefs.setString(_kSsmmssKey, settings.ssmmssApiKey.trim());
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
    final type = _cleanField(p['disaster_type']?.toString() ?? 'Incident');
    final aff = p['affected_people'] ?? 0;
    final inj = p['injured'] ?? 0;
    final dead = p['dead'] ?? 0;
    final miss = p['missing'] ?? 0;
    final roadRaw = (p['road_status']?.toString() ?? 'Passable').toLowerCase();
    final road = roadRaw.contains('obstruct')
        ? 'O'
        : (roadRaw.contains('partial') ? 'PP' : 'P');
    final notes = _cleanField(p['description']?.toString() ?? '', maxLen: 80);
    return 'UGYON|v1|$hex|${record.userId}|${record.barangayId ?? 0}|$type|$aff,$inj,$dead,$miss|$road|$notes';
  }

  static String _cleanField(String raw, {int? maxLen}) {
    final cleaned = raw.replaceAll('|', '/').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (maxLen != null && cleaned.length > maxLen) {
      return cleaned.substring(0, maxLen);
    }
    return cleaned;
  }

  static Future<bool> testBnetGateway(String rawUrl) async {
    final base = _normalizeBaseUrl(rawUrl);
    if (base.isEmpty) return false;
    try {
      final res = await http
          .get(Uri.parse('$base/status'))
          .timeout(const Duration(seconds: 5));
      return res.statusCode == 200 && res.body.toLowerCase().contains('alive');
    } catch (_) {
      return false;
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

    // 2. Backup Gateway (bnetlocal or ssmmss)
    if (settings.backupMode == 'bnet' && settings.bnetUrl.trim().isNotEmpty) {
      final base = _normalizeBaseUrl(settings.bnetUrl);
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
              Uri.parse('$base/v1/messages'),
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

  static String _normalizeBaseUrl(String raw) {
    final trimmed = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    return 'http://$trimmed';
  }
}

