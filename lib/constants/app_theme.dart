import 'package:material_ui/material_ui.dart';

import '../widgets/ns_route.dart';

/// NagarSathi's playful civic palette.
///
/// Vivid lime is the action colour, forest is the ink, and a warm cream paper
/// backdrop keeps the screen bright without going clinical white. Sky, sun,
/// and coral add the secondary hues so the light theme reads as colourful
/// rather than green-on-green.
///
/// These are the frozen light-mode tokens kept for existing screens. New
/// code should read [NsColors] from the active theme instead.
abstract final class AppColors {
  static const primary = Color(0xFF58CC02);
  static const primaryDark = Color(0xFF3F9E00);
  static const primaryDeep = Color(0xFF2E7D0B);
  static const primaryLight = Color(0xFF89E219);

  /// Deep green used for filled buttons in dark mode, so they do not glow with
  /// the daylight lime against a black page.
  static const primaryNight = Color(0xFF357F1A);

  static const forest = Color(0xFF163B2B);
  static const forestSoft = Color(0xFF24523C);

  // iOS grouped style: light grey backdrop with white cards. Dark mode keeps
  // its own tokens in [NsColors.dark].
  static const background = Color(0xFFF2F2F7);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceSoft = Color(0xFFE5E5EA);

  static const border = Color(0xFFD1D1D6);
  static const borderStrong = Color(0xFFC7C7CC);
  static const ink = Color(0xFF1C1C1E);
  static const muted = Color(0xFF6C6C70);

  static const error = Color(0xFFE04B43);
  static const errorDark = Color(0xFF8C1D18);

  static const sun = Color(0xFFFFC800);
  static const sky = Color(0xFF1CB0F6);
  static const mint = Color(0xFFD9E8AE);
  static const blush = Color(0xFFFF8F70);
  static const shadow = Color(0xFF000000);
}

/// Chunky radii and hard bottom shadows used across the app.
abstract final class NsTokens {
  static const radius = 10.0;
  static const cardRadius = 16.0;
  static const buttonDepth = 0.0;
  static const cardDepth = 0.0;
  static const borderWidth = 1.0;
  static const maxContentWidth = 430.0;
}

/// Theme-aware surface and ink tokens.
///
/// Existing screens still read the frozen [AppColors] values; new code (and
/// the dark-mode migration in PR 2) should read tokens from here so surfaces,
/// borders, and text follow the active [Brightness].
@immutable
class NsColors extends ThemeExtension<NsColors> {
  const NsColors({
    required this.background,
    required this.staffBackground,
    required this.surface,
    required this.surfaceSoft,
    required this.border,
    required this.hairline,
    required this.inputBorder,
    required this.controlBorder,
    required this.ink,
    required this.heading,
    required this.muted,
    required this.shadow,
    required this.accentText,
    required this.accentBright,
    required this.primaryStrong,
    required this.errorBorder,
    required this.mint,
    required this.progressOrange,
    required this.amberText,
    required this.amberSurface,
    required this.skyText,
    required this.skySurface,
  });

  final Color background;

  /// Staff portal backdrop; a touch greener than [background].
  final Color staffBackground;

  final Color surface;
  final Color surfaceSoft;

  /// Decorative borders: cards, bubbles, dividers.
  final Color border;

  /// Hairline rules such as tab rails and disabled edges.
  final Color hairline;

  /// Text-field boundary.
  final Color inputBorder;

  /// Boundary for buttons and other interactive controls. Matches [border] in
  /// light and [inputBorder] in dark so controls stay visible on dark surfaces.
  final Color controlBorder;

  /// Body ink.
  final Color ink;

  /// Display ink for titles, labels, and brand wordmark.
  final Color heading;

  final Color muted;
  final Color shadow;
  final Color accentText;

  /// Bright lime accent used for glows, logo art, and gradients.
  final Color accentBright;

  /// Deep lime used for the primary button's edge and green outlines.
  final Color primaryStrong;

  /// Error outline, which stays brighter than error text.
  final Color errorBorder;

  final Color mint;

  /// Status colour for a report that is in progress.
  final Color progressOrange;

  /// Semantic warning/SLA extension foreground ink (WCAG >= 4.5:1 on [amberSurface]).
  final Color amberText;

  /// Semantic warning/SLA extension tinted container fill.
  final Color amberSurface;

  /// Semantic official notice foreground ink (WCAG >= 4.5:1 on [skySurface]).
  final Color skyText;

  /// Semantic official notice tinted container fill.
  final Color skySurface;

  static const light = NsColors(
    background: Color(0xFFF2F2F7),
    staffBackground: Color(0xFFF2F2F7),
    surface: Color(0xFFFFFFFF),
    surfaceSoft: Color(0xFFE5E5EA),
    border: Color(0xFFE5E5EA),
    hairline: Color(0xFFC6C6C8),
    inputBorder: Color(0xFFC7C7CC),
    controlBorder: Color(0xFFC7C7CC),
    ink: Color(0xFF1C1C1E),
    heading: Color(0xFF000000),
    muted: Color(0xFF636366),
    shadow: Color(0xFF000000),
    accentText: Color(0xFF2B6900),
    accentBright: Color(0xFF89E219),
    primaryStrong: Color(0xFF2A7200),
    errorBorder: Color(0xFFC0392B),
    mint: Color(0xFFE6F4D8),
    progressOrange: Color(0xFFE8730C),
    amberText: Color(0xFF8A4B00),
    amberSurface: Color(0xFFFFF4E0),
    skyText: Color(0xFF0B5D8C),
    skySurface: Color(0xFFE5F4FC),
  );

  static const dark = NsColors(
    background: Color(0xFF000000),
    staffBackground: Color(0xFF000000),
    surface: Color(0xFF1C1C1E),
    surfaceSoft: Color(0xFF2C2C2E),
    border: Color(0xFF38383A),
    hairline: Color(0xFF2C2C2E),
    inputBorder: Color(0xFF48484A),
    controlBorder: Color(0xFF48484A),
    ink: Color(0xFFF2F2F7),
    heading: Color(0xFFFFFFFF),
    muted: Color(0xFFA1A1A6),
    shadow: Color(0xFF000000),
    accentText: Color(0xFF30D158),
    accentBright: Color(0xFFC2F08A),
    primaryStrong: Color(0xFF4E9B2E),
    errorBorder: Color(0xFFE6A9A3),
    mint: Color(0xFF1E2B25),
    progressOrange: Color(0xFFFFA94D),
    amberText: Color(0xFFFFB340),
    amberSurface: Color(0xFF2E2414),
    skyText: Color(0xFF64D2FF),
    skySurface: Color(0xFF152733),
  );

  /// The tokens for the nearest enclosing theme, falling back to light.
  static NsColors of(BuildContext context) {
    return Theme.of(context).extension<NsColors>() ?? light;
  }

  @override
  NsColors copyWith({
    Color? background,
    Color? staffBackground,
    Color? surface,
    Color? surfaceSoft,
    Color? border,
    Color? hairline,
    Color? inputBorder,
    Color? controlBorder,
    Color? ink,
    Color? heading,
    Color? muted,
    Color? shadow,
    Color? accentText,
    Color? accentBright,
    Color? primaryStrong,
    Color? errorBorder,
    Color? mint,
    Color? progressOrange,
    Color? amberText,
    Color? amberSurface,
    Color? skyText,
    Color? skySurface,
  }) {
    return NsColors(
      background: background ?? this.background,
      staffBackground: staffBackground ?? this.staffBackground,
      surface: surface ?? this.surface,
      surfaceSoft: surfaceSoft ?? this.surfaceSoft,
      border: border ?? this.border,
      hairline: hairline ?? this.hairline,
      inputBorder: inputBorder ?? this.inputBorder,
      controlBorder: controlBorder ?? this.controlBorder,
      ink: ink ?? this.ink,
      heading: heading ?? this.heading,
      muted: muted ?? this.muted,
      shadow: shadow ?? this.shadow,
      accentText: accentText ?? this.accentText,
      accentBright: accentBright ?? this.accentBright,
      primaryStrong: primaryStrong ?? this.primaryStrong,
      errorBorder: errorBorder ?? this.errorBorder,
      mint: mint ?? this.mint,
      progressOrange: progressOrange ?? this.progressOrange,
      amberText: amberText ?? this.amberText,
      amberSurface: amberSurface ?? this.amberSurface,
      skyText: skyText ?? this.skyText,
      skySurface: skySurface ?? this.skySurface,
    );
  }

  @override
  NsColors lerp(covariant NsColors? other, double t) {
    if (other == null) return this;
    return NsColors(
      background: Color.lerp(background, other.background, t)!,
      staffBackground: Color.lerp(staffBackground, other.staffBackground, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceSoft: Color.lerp(surfaceSoft, other.surfaceSoft, t)!,
      border: Color.lerp(border, other.border, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      inputBorder: Color.lerp(inputBorder, other.inputBorder, t)!,
      controlBorder: Color.lerp(controlBorder, other.controlBorder, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      heading: Color.lerp(heading, other.heading, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
      accentText: Color.lerp(accentText, other.accentText, t)!,
      accentBright: Color.lerp(accentBright, other.accentBright, t)!,
      primaryStrong: Color.lerp(primaryStrong, other.primaryStrong, t)!,
      errorBorder: Color.lerp(errorBorder, other.errorBorder, t)!,
      mint: Color.lerp(mint, other.mint, t)!,
      progressOrange: Color.lerp(progressOrange, other.progressOrange, t)!,
      amberText: Color.lerp(amberText, other.amberText, t)!,
      amberSurface: Color.lerp(amberSurface, other.amberSurface, t)!,
      skyText: Color.lerp(skyText, other.skyText, t)!,
      skySurface: Color.lerp(skySurface, other.skySurface, t)!,
    );
  }
}

ThemeData buildAppTheme({Brightness brightness = Brightness.light}) {
  final isDark = brightness == Brightness.dark;
  final tokens = isDark ? NsColors.dark : NsColors.light;

  final heading = tokens.heading;
  final errorBorder = isDark ? tokens.errorBorder : AppColors.error;
  final errorText = isDark ? tokens.errorBorder : AppColors.errorDark;

  final scheme = isDark
      ? ColorScheme.dark(
          primary: AppColors.primaryNight,
          onPrimary: Colors.white,
          primaryContainer: tokens.mint,
          onPrimaryContainer: tokens.accentBright,
          secondary: const Color(0xFFD9B45A),
          onSecondary: const Color(0xFF2A210A),
          secondaryContainer: const Color(0xFF3A3220),
          onSecondaryContainer: const Color(0xFFE3C27E),
          tertiary: const Color(0xFF7FB6CC),
          onTertiary: const Color(0xFF10242C),
          tertiaryContainer: const Color(0xFF20323B),
          onTertiaryContainer: const Color(0xFF9CC9DC),
          surface: tokens.surface,
          onSurface: tokens.ink,
          surfaceContainerLowest: tokens.background,
          surfaceContainerLow: tokens.surface,
          surfaceContainer: tokens.surface,
          surfaceContainerHigh: tokens.surfaceSoft,
          surfaceContainerHighest: tokens.surfaceSoft,
          onSurfaceVariant: tokens.muted,
          outline: tokens.border,
          outlineVariant: tokens.inputBorder,
          error: tokens.errorBorder,
          onError: const Color(0xFF690005),
          shadow: tokens.shadow,
          scrim: const Color(0xFF000000),
          inverseSurface: tokens.ink,
          onInverseSurface: tokens.background,
          inversePrimary: tokens.accentBright,
        )
      : ColorScheme.light(
          primary: AppColors.primary,
          onPrimary: AppColors.forest,
          primaryContainer: tokens.mint,
          onPrimaryContainer: AppColors.forest,
          secondary: AppColors.sun,
          onSecondary: AppColors.forest,
          surface: tokens.surface,
          onSurface: tokens.ink,
          onSurfaceVariant: tokens.muted,
          outline: tokens.border,
          outlineVariant: tokens.inputBorder,
          error: AppColors.errorDark,
          onError: Colors.white,
          shadow: tokens.shadow,
          scrim: const Color(0xFF000000),
          inverseSurface: AppColors.forest,
          onInverseSurface: Colors.white,
          inversePrimary: AppColors.primaryLight,
        );

  const fieldRadius = BorderRadius.all(Radius.circular(NsTokens.radius));
  final fieldBorder = OutlineInputBorder(
    borderRadius: fieldRadius,
    borderSide: BorderSide(color: tokens.inputBorder, width: 1),
  );

  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Nunito',
    fontFamilyFallback: const ['NotoSansDevanagari', 'sans-serif'],
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: tokens.background,
    canvasColor: tokens.surface,
    cardColor: tokens.surface,
    dividerColor: tokens.border,
    shadowColor: tokens.shadow,
    extensions: [tokens],
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: NsSharedAxisPageTransitionsBuilder(),
        TargetPlatform.iOS: NsSharedAxisPageTransitionsBuilder(),
        TargetPlatform.macOS: NsSharedAxisPageTransitionsBuilder(),
        TargetPlatform.windows: NsSharedAxisPageTransitionsBuilder(),
        TargetPlatform.linux: NsSharedAxisPageTransitionsBuilder(),
      },
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: tokens.surface,
      foregroundColor: tokens.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    textTheme: TextTheme(
      displayLarge: TextStyle(
        fontSize: 44,
        height: 1.02,
        fontWeight: FontWeight.w700,
        letterSpacing: -1.6,
        color: heading,
      ),
      displayMedium: TextStyle(
        fontSize: 38,
        height: 1.05,
        fontWeight: FontWeight.w700,
        letterSpacing: -1.3,
        color: heading,
      ),
      headlineLarge: TextStyle(
        fontSize: 32,
        height: 1.1,
        fontWeight: FontWeight.w700,
        letterSpacing: -1,
        color: heading,
      ),
      headlineMedium: TextStyle(
        fontSize: 26,
        height: 1.15,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.7,
        color: heading,
      ),
      titleLarge: TextStyle(
        fontSize: 20,
        height: 1.2,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
        color: heading,
      ),
      titleMedium: TextStyle(
        fontSize: 16,
        height: 1.25,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.2,
        color: heading,
      ),
      bodyLarge: TextStyle(
        fontSize: 16,
        height: 1.5,
        fontWeight: FontWeight.w600,
        color: tokens.muted,
      ),
      bodyMedium: TextStyle(
        fontSize: 14.5,
        height: 1.5,
        fontWeight: FontWeight.w600,
        color: tokens.muted,
      ),
      labelLarge: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.2,
      ),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: tokens.accentText,
      selectionColor: tokens.accentBright.withValues(
        alpha: isDark ? 0.30 : 0.24,
      ),
      selectionHandleColor: tokens.accentText,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: tokens.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      hintStyle: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: tokens.muted,
      ),
      helperStyle: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: tokens.muted,
      ),
      prefixIconColor: tokens.accentText,
      suffixIconColor: tokens.muted,
      prefixIconConstraints: const BoxConstraints(minWidth: 52, minHeight: 24),
      border: fieldBorder,
      enabledBorder: fieldBorder,
      disabledBorder: fieldBorder,
      focusedBorder: OutlineInputBorder(
        borderRadius: fieldRadius,
        borderSide: BorderSide(color: scheme.primary, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: fieldRadius,
        borderSide: BorderSide(color: errorBorder, width: 1.2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: fieldRadius,
        borderSide: BorderSide(color: errorBorder, width: 1.6),
      ),
      errorStyle: TextStyle(
        fontSize: 13,
        height: 1.3,
        fontWeight: FontWeight.w700,
        color: errorText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: tokens.accentText,
        textStyle: const TextStyle(
          fontFamily: 'Nunito',
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
        splashFactory: NoSplash.splashFactory,
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      side: BorderSide(color: tokens.inputBorder, width: 1.5),
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? scheme.primary
            : tokens.surface,
      ),
      checkColor: WidgetStatePropertyAll(scheme.onPrimary),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: tokens.surfaceSoft,
      selectedColor: tokens.mint,
      disabledColor: tokens.surfaceSoft,
      labelStyle: TextStyle(
        fontFamily: 'Nunito',
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: tokens.ink,
      ),
      secondaryLabelStyle: TextStyle(
        fontFamily: 'Nunito',
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: tokens.accentText,
      ),
      side: BorderSide(color: tokens.hairline),
      shape: const StadiumBorder(),
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      elevation: 0,
      pressElevation: 0,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.primary,
      linearTrackColor: tokens.border,
      circularTrackColor: tokens.border,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: isDark ? tokens.surfaceSoft : AppColors.forest,
      contentTextStyle: TextStyle(
        fontFamily: 'Nunito',
        color: isDark ? tokens.heading : Colors.white,
        fontSize: 14,
        fontWeight: FontWeight.w700,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    cardTheme: CardThemeData(
      color: tokens.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(NsTokens.cardRadius),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: tokens.hairline,
      thickness: 0.6,
      space: 1,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: tokens.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: tokens.surface,
      modalBackgroundColor: tokens.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
    ),
  );
}
