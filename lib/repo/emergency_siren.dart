import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

/// Plays and stops the in-app emergency siren while an alert is active.
abstract class EmergencySiren {
  Future<void> start();
  Future<void> stop();
  bool get isPlaying;
}

/// Loops the bundled siren asset at full volume.
class JustAudioEmergencySiren implements EmergencySiren {
  JustAudioEmergencySiren({AudioPlayer? player})
    : _player =
          player ??
          AudioPlayer(
            // The loud alarm notification also plays on the alarm stream. Keep
            // the siren playing when Android sends a transient focus loss,
            // instead of letting just_audio pause it until the alert closes.
            handleInterruptions: false,
            handleAudioSessionActivation: false,
          );

  static const String assetPath = 'assets/audio/emergency_siren.wav';

  final AudioPlayer _player;
  bool _playing = false;

  @override
  bool get isPlaying => _playing;

  @override
  Future<void> start() async {
    if (_playing) return;
    try {
      await _player.setAsset(assetPath);
      await _player.setLoopMode(LoopMode.one);
      await _player.setVolume(1.0);
      _playing = true;
      unawaited(_player.play().catchError((Object error) {
        debugPrint('Emergency siren failed: $error');
      }));
    } catch (error) {
      _playing = false;
      debugPrint('Emergency siren unavailable: $error');
    }
  }

  @override
  Future<void> stop() async {
    _playing = false;
    try {
      await _player.stop();
    } catch (error) {
      debugPrint('Emergency siren stop failed: $error');
    }
  }
}
