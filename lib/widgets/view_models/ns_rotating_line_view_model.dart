import 'dart:async';

import 'package:flutter/foundation.dart';

/// Rotates through a list of friendly lines on a timer.
///
/// The timer and index live here; the view only renders [currentLine] and
/// decides whether to animate the switch.
class NsRotatingLineViewModel extends ChangeNotifier {
  NsRotatingLineViewModel({
    required List<String> lines,
    required Duration interval,
  }) : _lines = List<String>.of(lines),
       _interval = interval;

  Timer? _timer;
  List<String> _lines;
  Duration _interval;
  int _index = 0;
  bool _reduceMotion = false;
  bool _started = false;
  bool _disposed = false;

  int get index => _index;

  List<String> get lines => _lines;

  bool get reduceMotion => _reduceMotion;

  bool get started => _started;

  bool get canAnimate => !_reduceMotion && _lines.length >= 2;

  String? get currentLine =>
      _lines.isEmpty ? null : _lines[_index % _lines.length];

  void start({required bool reduceMotion}) {
    if (_started) {
      updateReduceMotion(reduceMotion);
      return;
    }
    _started = true;
    _reduceMotion = reduceMotion;
    _restart();
  }

  void update({required List<String> lines, required Duration interval}) {
    final linesChanged = !listEquals(_lines, lines);
    if (!linesChanged && interval == _interval) return;

    _lines = List<String>.of(lines);
    _interval = interval;
    if (linesChanged) _index = 0;
    _restart();
  }

  void updateReduceMotion(bool value) {
    if (_reduceMotion == value) return;
    _reduceMotion = value;
    _restart();
  }

  void _restart() {
    _timer?.cancel();
    if (_disposed || !canAnimate) return;

    _timer = Timer.periodic(_interval, (_) {
      if (_disposed) return;
      _index = (_index + 1) % _lines.length;
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
