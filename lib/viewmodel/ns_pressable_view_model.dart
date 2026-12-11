import 'package:flutter/foundation.dart';

/// Tracks whether the pressable surface is currently held down.
///
/// The depth animation controller stays in the view because it needs a
/// [TickerProvider]; this model only owns the logical pressed state.
class NsPressableViewModel extends ChangeNotifier {
  bool _pressed = false;

  bool get pressed => _pressed;

  void press() => _setPressed(true);

  void release() => _setPressed(false);

  void _setPressed(bool value) {
    if (_pressed == value) return;
    _pressed = value;
    notifyListeners();
  }
}
