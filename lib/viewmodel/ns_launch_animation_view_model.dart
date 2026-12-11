import 'package:flutter/foundation.dart';

/// Owns the launch curtain's visibility and exit decision.
///
/// The animation controller, its staggering tweens and the fade-out remain in
/// the view because they need a [TickerProvider].
class NsLaunchAnimationViewModel extends ChangeNotifier {
  bool _visible = true;
  bool _exiting = false;
  bool _started = false;
  bool _finished = false;

  bool get visible => _visible;

  bool get exiting => _exiting;

  void start() {
    _started = true;
  }

  /// Called when the curtain is skipped entirely (widget tests or disabled).
  void skip() {
    if (!_visible && _finished) return;
    _visible = false;
    _exiting = false;
    _finished = true;
    notifyListeners();
  }

  /// Marks the intro animation as done, then lifts the curtain if the app is
  /// ready. Returns true when the exit actually started.
  bool markFinished({required bool ready}) {
    if (_finished) return false;
    _finished = true;
    return _maybeExit(ready: ready);
  }

  void updateReady({required bool ready}) {
    if (_finished) _maybeExit(ready: ready);
  }

  void finishExit() {
    if (!_exiting) return;
    _visible = false;
    notifyListeners();
  }

  bool _maybeExit({required bool ready}) {
    if (!_started || !_visible || _exiting || !_finished || !ready) {
      return false;
    }
    _exiting = true;
    notifyListeners();
    return true;
  }
}
