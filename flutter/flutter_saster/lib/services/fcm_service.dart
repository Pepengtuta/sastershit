import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_service.dart';

/// Best-effort Firebase Cloud Messaging setup for Android.
/// Never throws or blocks app startup, login, or widget tests.
class FcmService {
  static bool _initialized = false;
  static const String _topicsKey = 'fcm_subscribed_topics';

  /// Called for typed pushes so the app can ring and show the alarm UI.
  static void Function(String type, String title, String body)? onAlarm;

  static Future<void> initAndSubscribe() async {
    if (kIsWeb) return;
    try {
      if (!_initialized) {
        await Firebase.initializeApp();
        await FirebaseMessaging.instance.requestPermission();
        FirebaseMessaging.onMessage.listen(_dispatch);
        FirebaseMessaging.onMessageOpenedApp.listen(_dispatch);
        final initial = await FirebaseMessaging.instance.getInitialMessage();
        if (initial != null) _dispatch(initial);
        _initialized = true;
      }

      final token = await FirebaseMessaging.instance.getToken();
      debugPrint('FcmService token: $token');

      final prefs = await SharedPreferences.getInstance();
      final oldTopics = prefs.getStringList(_topicsKey) ?? const <String>[];
      final newTopics = _topicsForCurrentUser();

      // Unsubscribe from topics that no longer belong to the current account.
      for (final oldTopic in oldTopics) {
        if (!newTopics.contains(oldTopic)) {
          await FirebaseMessaging.instance.unsubscribeFromTopic(oldTopic);
        }
      }

      for (final topic in newTopics) {
        await FirebaseMessaging.instance.subscribeToTopic(topic);
      }
      await prefs.setStringList(_topicsKey, newTopics);
      debugPrint('FcmService subscribed topics: $newTopics');
    } catch (e) {
      debugPrint('FcmService skipped: $e');
    }
  }

  static Future<void> clearSubscriptions() async {
    if (kIsWeb) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final oldTopics = prefs.getStringList(_topicsKey) ?? const <String>[];
      if (_initialized) {
        for (final topic in oldTopics) {
          await FirebaseMessaging.instance.unsubscribeFromTopic(topic);
        }
      }
      await prefs.remove(_topicsKey);
    } catch (e) {
      debugPrint('FcmService clear skipped: $e');
    }
  }

  static void _dispatch(RemoteMessage message) {
    final type = message.data['type'];
    if (type == null) return;
    final title = message.data['title'] ?? message.notification?.title ?? '';
    final body = message.data['body'] ?? message.notification?.body ?? '';
    onAlarm?.call(type, '$title', '$body');
  }

  static List<String> _topicsForCurrentUser() {
    final topics = <String>{'all_users'};
    final role = AuthService.normalizedRole;
    final sub = AuthService.normalizedSubRole;
    final brgyId = AuthService.currentBarangayId;

    if (role == 'barangay' && brgyId != null) {
      topics.add('barangay_$brgyId');
      if (sub == 'captain') {
        topics.add('chairman_$brgyId');
      }
    } else if (role == 'pcf') {
      topics.add('admins');
      if (sub == 'mdr_kalibo' || sub == 'mayor_kalibo') {
        topics.add('mdr_kalibo');
      } else if (sub == 'mdr_ibajay' || sub == 'mayor_ibajay') {
        topics.add('mdr_ibajay');
      } else {
        topics.addAll(['mdr_kalibo', 'mdr_ibajay']);
      }
    } else if (role == 'pho') {
      topics.addAll(['admins', 'pho']);
    } else if (role == 'superadmin') {
      topics.addAll([
        'admins',
        'pho',
        'mdr_kalibo',
        'mdr_ibajay',
      ]);
    }

    return topics.toList();
  }
}
