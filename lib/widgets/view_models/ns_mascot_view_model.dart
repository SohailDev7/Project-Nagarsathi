import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Sathi's expression set.
///
/// [sleepy] keeps the eyes gently closed, [angry] narrows them behind a scowl
/// and [excited] throws them wide with a sparkle. Each mood also drives its own
/// motion: a tremble, a slow sleepy sway or an extra hop.
enum NsMascotMood {
  idle,
  happy,
  curious,
  sad,
  angry,
  sleepy,
  celebrate,
  excited,
}

/// The derived animation values for one mascot frame.
class NsMascotMotion {
  const NsMascotMotion({
    required this.entrance,
    required this.breathe,
    required this.sway,
    required this.scarfSway,
    required this.blink,
    required this.earTwitch,
    required this.wave,
    required this.celebrate,
    required this.bounce,
    required this.tremble,
    required this.scale,
    required this.reaction,
    required this.idlePhase,
  });

  final double entrance;
  final double breathe;
  final double sway;
  final double scarfSway;
  final double blink;
  final double earTwitch;
  final double wave;
  final double celebrate;
  final double bounce;
  final double tremble;
  final double scale;
  final double reaction;
  final double idlePhase;
}

/// Owns Sathi's finite idle scheduling and turns controller values into the
/// per-frame motion values used by the painter.
class NsMascotViewModel extends ChangeNotifier {
  Timer? _idleTimer;
  bool _started = false;
  bool _reduceMotion = false;
  bool _disposed = false;
  int _idleCycles = 0;

  bool get started => _started;

  bool get reduceMotion => _reduceMotion;

  int get idleCycles => _idleCycles;

  void start({required bool reduceMotion}) {
    if (_started) return;
    _started = true;
    _reduceMotion = reduceMotion;
  }

  void setReduceMotion(bool value) {
    if (!_started || _reduceMotion == value) return;
    _reduceMotion = value;
    if (value) _idleTimer?.cancel();
  }

  void resumeIdle({required VoidCallback onIdle}) {
    if (_reduceMotion) return;
    scheduleIdle(
      onIdle: onIdle,
      delay: const Duration(milliseconds: 600),
    );
  }

  void onIntroCompleted({required VoidCallback onIdle}) {
    scheduleIdle(
      onIdle: onIdle,
      delay: const Duration(milliseconds: 1400),
    );
  }

  void onIdleCompleted({required VoidCallback onIdle}) {
    if (_idleCycles < 1) {
      scheduleIdle(
        onIdle: onIdle,
        delay: const Duration(milliseconds: 2200),
      );
    }
  }

  void scheduleIdle({
    required VoidCallback onIdle,
    Duration delay = const Duration(milliseconds: 1300),
  }) {
    _idleTimer?.cancel();
    if (_disposed || _reduceMotion) return;

    _idleTimer = Timer(delay, () {
      if (_disposed || _reduceMotion) return;
      _idleCycles++;
      onIdle();
    });
  }

  NsMascotMotion resolveMotion({
    required double intro,
    required double react,
    required double idle,
    required bool angry,
    required bool sleepy,
    required bool excited,
    required bool celebrationMood,
    required bool waveRequested,
  }) {
    final entrance = Curves.easeOutBack.transform(intro.clamp(0.0, 1.0));
    final reaction = math.sin(react * math.pi);
    final phase = idle * math.pi * 2;
    final reduce = _reduceMotion;

    final breathe = reduce
        ? 0.0
        : math.sin(phase) * (sleepy ? 1.5 : 1.0);
    final sway = reduce ? 0.0 : math.sin(phase) * (sleepy ? 0.016 : 0.024);
    final scarfSway = reduce ? 0.0 : math.sin(phase + 0.9);
    final blink = reduce || sleepy
        ? 0.0
        : math.max(_pulse(idle, 0.18, 0.225), _pulse(idle, 0.63, 0.665));
    final earTwitch = reduce ? 0.0 : _pulse(idle, 0.44, 0.49);
    final idleWave = (!reduce && (_idleCycles - 1) % 3 == 0)
        ? _pulse(idle, 0.76, 0.92)
        : 0.0;
    final wave = reduce
        ? (waveRequested ? 0.9 : 0.0)
        : (angry || sleepy
              ? 0.0
              : (waveRequested
                    ? math.sin(phase * 2) * 0.45 + reaction * 0.9
                    : idleWave * 0.9 + reaction * 0.35));
    final celebrate = reduce
        ? (celebrationMood ? 1.0 : 0.0)
        : (celebrationMood ? math.max(reaction, idleWave * 0.7) : 0.0);
    final bounce = reaction * (excited ? 4.5 : 3) + celebrate * 1.5;
    final tremble = (!reduce && angry)
        ? math.sin(react * math.pi * 18) *
              math.sin(react * math.pi) *
              0.012
        : 0.0;
    final scale = (0.82 + 0.18 * entrance) * (1 + reaction * 0.02);

    return NsMascotMotion(
      entrance: entrance,
      breathe: breathe,
      sway: sway,
      scarfSway: scarfSway,
      blink: blink,
      earTwitch: earTwitch,
      wave: wave,
      celebrate: celebrate,
      bounce: bounce,
      tremble: tremble,
      scale: scale,
      reaction: reduce ? (celebrationMood ? 1.0 : 0.0) : react,
      idlePhase: idle,
    );
  }

  double _pulse(double t, double start, double end) {
    if (t <= start || t >= end) return 0;
    final progress = (t - start) / (end - start);
    return math.sin(progress * math.pi);
  }

  @override
  void dispose() {
    _disposed = true;
    _idleTimer?.cancel();
    super.dispose();
  }
}
