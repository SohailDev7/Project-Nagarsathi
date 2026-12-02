import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Owns the enabled state and fixed Facebook brand colours.
class NsFacebookButtonViewModel {
  const NsFacebookButtonViewModel({
    required this.onPressed,
    required this.isLoading,
  });

  final VoidCallback? onPressed;
  final bool isLoading;

  static const fbBlue = Color(0xFF1877F2);
  static const fbBlueDark = Color(0xFF0D5BBF);
  static const fbBlueBorder = Color(0xFF1467D2);

  bool get canTap => !isLoading && onPressed != null;
}
