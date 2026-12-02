import 'package:flutter/foundation.dart';

/// Tracks the press feedback shown by the back affordance.
class NsBackButtonViewModel extends ChangeNotifier {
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
