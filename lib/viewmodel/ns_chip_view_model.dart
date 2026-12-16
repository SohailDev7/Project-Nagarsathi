import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';

enum NsChipTone { green, sun, sky, forest, muted }

/// Status tints are deliberately fixed brand colours rather than surface
/// tokens: they keep their meaning in both themes.
abstract final class _ChipPalette {
  static const forest = Color(0xFF163B2B);
  static const sky = Color(0xFF1CB0F6);
  static const sunText = Color(0xFF4F3600);
  static const skyText = Color(0xFF033B5E);

  static const greenDark = Color(0xFF25382E);
  static const sunDark = Color(0xFF3A3220);
  static const sunTextDark = Color(0xFFE3C27E);
  static const skyDark = Color(0xFF20323B);
  static const skyTextDark = Color(0xFF9CC9DC);
}

/// Resolves the fixed status palette for a chip tone.
class NsChipViewModel {
  const NsChipViewModel({required this.tone, required this.compact});

  final NsChipTone tone;
  final bool compact;

  double get horizontalPadding => compact ? 8 : 11;

  double get verticalPadding => compact ? 4 : 6;

  double get iconSize => compact ? 12 : 14;

  double get iconGap => compact ? 3 : 5;

  double get fontSize => compact ? 10.5 : 12;

  ({Color background, Color foreground, Color border}) resolve({
    required NsColors tokens,
    required ColorScheme scheme,
    required bool isDark,
  }) => isDark
      ? switch (tone) {
          NsChipTone.green => (
            background: _ChipPalette.greenDark,
            foreground: tokens.accentText,
            border: scheme.primary.withValues(alpha: 0.45),
          ),
          NsChipTone.sun => (
            background: _ChipPalette.sunDark,
            foreground: _ChipPalette.sunTextDark,
            border: scheme.secondary.withValues(alpha: 0.5),
          ),
          NsChipTone.sky => (
            background: _ChipPalette.skyDark,
            foreground: _ChipPalette.skyTextDark,
            border: _ChipPalette.skyTextDark.withValues(alpha: 0.45),
          ),
          NsChipTone.forest => (
            background: _ChipPalette.forest,
            foreground: Colors.white,
            border: scheme.primary.withValues(alpha: 0.25),
          ),
          NsChipTone.muted => (
            background: tokens.surfaceSoft,
            foreground: tokens.muted,
            border: tokens.border,
          ),
        }
      : switch (tone) {
          NsChipTone.green => (
            background: tokens.mint,
            foreground: tokens.accentText,
            border: scheme.primary.withValues(alpha: 0.34),
          ),
          NsChipTone.sun => (
            background: const Color(0xFFFBEFC4),
            foreground: _ChipPalette.sunText,
            border: scheme.secondary,
          ),
          NsChipTone.sky => (
            background: const Color(0xFFDDF1FD),
            foreground: _ChipPalette.skyText,
            border: _ChipPalette.sky.withValues(alpha: 0.6),
          ),
          NsChipTone.forest => (
            background: _ChipPalette.forest,
            foreground: Colors.white,
            border: _ChipPalette.forest,
          ),
          NsChipTone.muted => (
            background: tokens.surfaceSoft,
            foreground: tokens.muted,
            border: tokens.hairline,
          ),
        };
}
