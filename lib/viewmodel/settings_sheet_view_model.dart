import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_locale.dart';
import '../constants/language_controller.dart';
import '../constants/theme_controller.dart';

/// Exposes the app-wide appearance and language controllers to the quick
/// settings sheet.
class SettingsSheetViewModel {
  SettingsSheetViewModel({
    ThemeController? themeController,
    LanguageController? languageController,
  }) : themeController = themeController ?? ThemeController.instance,
       languageController = languageController ?? LanguageController.instance;

  final ThemeController themeController;
  final LanguageController languageController;

  ValueListenable<AppLocale> get localeListenable => languageController;
  ValueListenable<ThemeMode> get themeListenable => themeController;

  void setTheme(ThemeMode mode) => themeController.setMode(mode);

  void setLocale(AppLocale locale) => languageController.setLocale(locale);
}
