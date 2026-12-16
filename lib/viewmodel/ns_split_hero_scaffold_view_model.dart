import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';

/// The resolved split-hero colours for one theme.
class NsSplitHeroPalette {
  const NsSplitHeroPalette({
    required this.heroGradient,
    required this.sheetColor,
    required this.dotColor,
    required this.sheetBorder,
    required this.sheetShadow,
  });

  final Gradient heroGradient;
  final Color sheetColor;
  final Color dotColor;
  final Color sheetBorder;
  final Color sheetShadow;
}

/// Resolves the split-hero palette and responsive sheet metrics.
class NsSplitHeroScaffoldViewModel {
  const NsSplitHeroScaffoldViewModel({
    required this.staff,
    this.maxWidth = 440,
  });

  final bool staff;
  final double maxWidth;

  double horizontalPadding(double availableWidth) =>
      availableWidth < 380 ? 16 : 22;

  double contentWidth({
    required double availableWidth,
    required double horizontal,
  }) => math.min(maxWidth, math.max(0, availableWidth - horizontal * 2));

  /// Keeps the hero content at least as tall as the visible area minus the
  /// top-bar overlap allowance.
  double heroMinHeight(double availableHeight) =>
      math.max(0, availableHeight - 58);

  /// Keeps the overlapping sheet at least as tall as the visible area minus the
  /// hero band.
  double sheetMinHeight(double availableHeight) =>
      math.max(0, availableHeight - 230);

  NsSplitHeroPalette resolve({required NsColors tokens, required bool isDark}) {
    final heroGradient = staff
        ? const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0B1611), Color(0xFF15241B), Color(0xFF21352A)],
          )
        : (isDark
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF0D1712),
                    Color(0xFF16241C),
                    Color(0xFF22352A),
                  ],
                )
              : const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF125632),
                    Color(0xFF1B7445),
                    Color(0xFF268E55),
                  ],
                ));

    final sheetColor = staff
        ? (isDark ? tokens.surface : const Color(0xFFB4D9CB))
        : tokens.surface;

    final dotColor = staff
        ? const Color(0xFFD9B45A).withValues(alpha: 0.05)
        : (isDark
              ? tokens.accentBright.withValues(alpha: 0.045)
              : Colors.white.withValues(alpha: 0.08));

    final sheetBorder = staff
        ? (isDark ? tokens.border : const Color(0xFFE4ECE7))
        : tokens.border.withValues(alpha: 0.7);

    final sheetShadow = Colors.black.withValues(alpha: isDark ? 0.28 : 0.06);

    return NsSplitHeroPalette(
      heroGradient: heroGradient,
      sheetColor: sheetColor,
      dotColor: dotColor,
      sheetBorder: sheetBorder,
      sheetShadow: sheetShadow,
    );
  }
}
