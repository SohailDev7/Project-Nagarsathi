import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';

/// Skyline colours for one theme.
@immutable
class NsCityPalette {
  const NsCityPalette({
    required this.fill,
    required this.line,
    required this.sun,
    required this.mote,
    required this.window,
  });

  final Color fill;
  final Color line;
  final Color sun;
  final Color mote;
  final Color window;

  @override
  bool operator ==(Object other) {
    return other is NsCityPalette &&
        other.fill == fill &&
        other.line == line &&
        other.sun == sun &&
        other.mote == mote &&
        other.window == window;
  }

  @override
  int get hashCode => Object.hash(fill, line, sun, mote, window);
}

/// Resolves the skyline palette for the current theme.
class NsCityArtViewModel {
  const NsCityArtViewModel();

  NsCityPalette paletteFor({
    required NsColors tokens,
    required ColorScheme scheme,
    required bool isDark,
  }) {
    if (isDark) {
      return NsCityPalette(
        fill: const Color(0xFF1D2A23),
        line: const Color(0xFF31443A),
        sun: scheme.primary,
        mote: tokens.accentBright,
        window: tokens.accentBright,
      );
    }

    return NsCityPalette(
      fill: const Color(0xFFEDF3EF),
      line: const Color(0xFFD9E4DD),
      sun: scheme.primary,
      mote: scheme.primary,
      window: scheme.primary,
    );
  }
}
