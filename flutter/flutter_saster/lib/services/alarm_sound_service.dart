import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// Plays the per-event alarm sound. Alerts and incident reports loop until
/// stopped; status updates play once. Background/closed-app sound is handled by
/// the Android notification channels in MainActivity, not here.
class AlarmSoundService {
  AlarmSoundService._();
  static final AlarmSoundService instance = AlarmSoundService._();

  final AudioPlayer _player = AudioPlayer();
  Timer? _cap;
  bool _ringing = false;

  bool get isRinging => _ringing;

  Future<void> play(String type) async {
    // A low-priority status update must not cut off an active emergency alarm.
    if (type == 'status' && _ringing) return;

    final file = switch (type) {
      'alert' => 'alert',
      'status' => 'report_status',
      _ => 'report',
    };

    await stop();
    if (type == 'status') {
      await _player.play(AssetSource('sounds/$file.ogg'));
      return;
    }

    _ringing = true;
    await _player.setReleaseMode(ReleaseMode.loop);
    await _player.play(AssetSource('sounds/$file.ogg'));
    // shortcut: hard cap at 3 min so a missed alarm cannot drain the battery;
    // raise the duration if longer ringing is needed.
    _cap = Timer(const Duration(minutes: 3), stop);
  }

  Future<void> stop() async {
    _cap?.cancel();
    _cap = null;
    _ringing = false;
    try {
      await _player.stop();
    } catch (e) {
      debugPrint('AlarmSoundService.stop: $e');
    }
  }
}
