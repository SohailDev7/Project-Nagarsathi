import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';

enum NsOutlineTone { neutral, green, danger }

/// Owns the press feedback and tone palette for the secondary action.
class NsOutlineButtonViewModel extends ChangeNotifier {
  NsOutlineButtonViewModel({
    required this.onPressed,
    required this.tone,
  });

  VoidCallback? onPressed;
  NsOutlineTone tone;

  bool _pressed = false;

  bool get pressed => _pressed;

  bool get enabled => onPressed != null;

  ({Color border, Color foreground, Color fill}) resolveTone({
    required NsColors tokens,
    required ColorScheme scheme,
  }) => switch (tone) {
    NsOutlineTone.neutral => (
      border: tokens.border,
      foreground: tokens.heading,
      fill: tokens.surfaceSoft,
    ),
    NsOutlineTone.green => (
      border: tokens.primaryStrong.withValues(alpha: 0.5),
      foreground: tokens.accentText,
      fill: tokens.mint,
    ),
    NsOutlineTone.danger => (
      border: tokens.errorBorder.withValues(alpha: 0.55),
      foreground: scheme.error,
      fill: tokens.errorBorder.withValues(alpha: 0.08),
    ),
  };

  void update({
    required VoidCallback? onPressed,
    required NsOutlineTone tone,
  }) {
    if (this.onPressed == onPressed && this.tone == tone) return;
    this.onPressed = onPressed;
    this.tone = tone;
    if (!enabled) _pressed = false;
    notifyListeners();
  }

  void press() => _setPressed(true);

  void release() => _setPressed(false);

  void _setPressed(bool value) {
    if (_pressed == value) return;
    _pressed = value;
    notifyListeners();
  }
}
