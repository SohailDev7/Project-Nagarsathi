import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_locale.dart';
import '../constants/language_controller.dart';
import '../constants/theme_controller.dart';

/// Exposes the language and theme toggles used in the auth headers.
class AuthControlsViewModel {
  AuthControlsViewModel({
    ThemeController? themeController,
    LanguageController? languageController,
  }) : themeController = themeController ?? ThemeController.instance,
       languageController = languageController ?? LanguageController.instance;

  final ThemeController themeController;
  final LanguageController languageController;

  ValueListenable<AppLocale> get localeListenable => languageController;
  ValueListenable<ThemeMode> get themeListenable => themeController;

  void toggleLanguage() => languageController.toggle();

  /// Switches between light and dark while keeping a system choice's current
  /// brightness as the starting point.
  void toggleTheme({required bool isDark}) {
    themeController.setMode(isDark ? ThemeMode.light : ThemeMode.dark);
  }
}
