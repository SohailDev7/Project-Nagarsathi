import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';

/// Resolves the Google button's enabled state and themed colours.
class NsGoogleButtonViewModel {
  const NsGoogleButtonViewModel({
    required this.onPressed,
    required this.isLoading,
  });

  final VoidCallback? onPressed;
  final bool isLoading;

  bool get canTap => !isLoading && onPressed != null;

  ({Color surface, Color shadow, Color border, Color foreground}) resolve(
    NsColors tokens,
  ) => (
    surface: tokens.surface,
    shadow: tokens.shadow,
    border: tokens.controlBorder,
    foreground: tokens.heading,
  );
}
