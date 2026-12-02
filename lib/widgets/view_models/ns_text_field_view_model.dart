import 'package:flutter/foundation.dart';

/// Owns the focus and obscuring state of a styled text field.
///
/// The [FocusNode] itself stays in the view because its lifetime is tied to the
/// widget element.
class NsTextFieldViewModel extends ChangeNotifier {
  NsTextFieldViewModel({required bool obscureText}) : _obscured = obscureText;

  bool _obscured;
  bool _focused = false;

  bool get obscured => _obscured;

  bool get focused => _focused;

  void setFocused(bool value) {
    if (_focused == value) return;
    _focused = value;
    notifyListeners();
  }

  void toggleObscured() {
    _obscured = !_obscured;
    notifyListeners();
  }
}
