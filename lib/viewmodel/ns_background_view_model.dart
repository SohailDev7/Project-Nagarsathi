import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';

/// The resolved backdrop colours for one theme.
class NsBackgroundPalette {
  const NsBackgroundPalette({
    required this.baseColor,
    required this.glowColor,
    required this.secondaryGlow,
  });

  final Color baseColor;
  final Color glowColor;
  final Color secondaryGlow;
}

/// Resolves the calm civic backdrop for citizen and staff headers.
class NsBackgroundViewModel {
  const NsBackgroundViewModel({required this.staff, required this.ambientGlow});

  final bool staff;
  final bool ambientGlow;

  NsBackgroundPalette resolve({
    required NsColors tokens,
    required bool isDark,
  }) {
    final baseColor = staff ? tokens.staffBackground : tokens.background;

    final glowColor = staff
        ? (isDark
              ? const Color(0xFF4E8F6A).withValues(alpha: 0.05)
              : const Color(0xFF1B8A5A).withValues(alpha: 0.06))
        : (isDark
              ? const Color(0xFF6FAE5A).withValues(alpha: 0.06)
              : const Color(0xFF74D654).withValues(alpha: 0.09));

    final secondaryGlow = isDark
        ? const Color(0xFF7FA8B8).withValues(alpha: 0.03)
        : AppColors.sun.withValues(alpha: 0.05);

    return NsBackgroundPalette(
      baseColor: baseColor,
      glowColor: glowColor,
      secondaryGlow: secondaryGlow,
    );
  }
}
