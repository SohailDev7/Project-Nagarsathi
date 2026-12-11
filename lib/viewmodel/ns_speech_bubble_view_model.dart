import 'dart:async';

import 'package:flutter/foundation.dart';

/// Mood tint for a speech bubble.
enum NsSpeechTone { neutral, success, info, error }

/// Cycles the speech bubble copy while leaving tone and layout to the view.
class NsSpeechBubbleViewModel extends ChangeNotifier {
  NsSpeechBubbleViewModel({
    required List<String> messages,
    required this.cycle,
    required this.cycleInterval,
  }) : _messages = List<String>.of(messages);

  Timer? _timer;
  List<String> _messages;
  bool cycle;
  Duration cycleInterval;
  int _index = 0;
  bool _reduceMotion = false;
  bool _started = false;
  bool _disposed = false;

  int get index => _index;

  bool get reduceMotion => _reduceMotion;

  bool get started => _started;

  String get currentMessage =>
      _messages.isEmpty ? '' : _messages[_index % _messages.length];

  void start({required bool reduceMotion}) {
    if (_started) {
      updateReduceMotion(reduceMotion);
      return;
    }
    _started = true;
    _reduceMotion = reduceMotion;
    _restartCycle();
  }

  void update({
    required List<String> messages,
    required bool cycle,
    required Duration cycleInterval,
  }) {
    final messagesChanged = !listEquals(_messages, messages);
    final optionsChanged =
        cycle != this.cycle || cycleInterval != this.cycleInterval;
    if (!messagesChanged && !optionsChanged) return;

    _messages = List<String>.of(messages);
    this.cycle = cycle;
    this.cycleInterval = cycleInterval;
    if (messagesChanged) _index = 0;
    _restartCycle();
  }

  void updateReduceMotion(bool value) {
    if (_reduceMotion == value) return;
    _reduceMotion = value;
    _restartCycle();
  }

  void _restartCycle() {
    _timer?.cancel();
    if (_disposed || _reduceMotion || !cycle || _messages.length < 2) return;

    _timer = Timer.periodic(cycleInterval, (_) {
      if (_disposed) return;
      _index = (_index + 1) % _messages.length;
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
