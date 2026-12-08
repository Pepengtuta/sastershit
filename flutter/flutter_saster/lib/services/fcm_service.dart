import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'auth_service.dart';

/// Best-effort Firebase Cloud Messaging setup for Android.
/// Never throws or blocks app startup, login, or widget tests.
class FcmService {
  static bool _initialized = false;

  static Future<void> initAndSubscribe() async {
    if (kIsWeb) return;
    try {
      if (!_initialized) {
        await Firebase.initializeApp();
        await FirebaseMessaging.instance.requestPermission();
        _initialized = true;
      }

      final token = await FirebaseMessaging.instance.getToken();
      debugPrint('FcmService token: $token');

      final topics = _topicsForCurrentUser();
      for (final topic in topics) {
        await FirebaseMessaging.instance.subscribeToTopic(topic);
      }
      debugPrint('FcmService subscribed topics: $topics');
    } catch (e) {
      debugPrint('FcmService skipped: $e');
    }
  }

  static List<String> _topicsForCurrentUser() {
    final topics = <String>{'all_users'};
    final role = AuthService.normalizedRole;
    final sub = AuthService.normalizedSubRole;
    final brgyId = AuthService.currentBarangayId;
    final muni = (AuthService.currentMunicipality ?? '').trim().toLowerCase();

    if (role == 'barangay' && brgyId != null) {
      topics.add('barangay_$brgyId');
      if (muni.isNotEmpty) {
        topics.add('municipality_${_slug(muni)}');
      }
    } else if (role == 'pcf') {
      topics.add('admins');
      if (sub == 'mdr_kalibo' || sub == 'mayor_kalibo') {
        topics.add('municipality_kalibo');
      } else if (sub == 'mdr_ibajay' || sub == 'mayor_ibajay') {
        topics.add('municipality_ibajay');
      } else {
        topics.addAll(['municipality_kalibo', 'municipality_ibajay']);
      }
    } else if (role == 'pho' || role == 'superadmin') {
      topics.addAll([
        'admins',
        'pho',
        'municipality_kalibo',
        'municipality_ibajay',
      ]);
    }

    return topics.toList();
  }

  static String _slug(String value) =>
      value.replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_|_$'), '');
}

