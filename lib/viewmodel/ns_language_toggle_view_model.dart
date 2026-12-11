import 'package:flutter/foundation.dart';

import '../constants/app_locale.dart';
import '../constants/language_controller.dart';

/// Exposes the global language controller to the compact toggle.
class NsLanguageToggleViewModel {
  NsLanguageToggleViewModel({LanguageController? controller})
    : controller = controller ?? LanguageController.instance;

  final LanguageController controller;

  ValueListenable<AppLocale> get localeListenable => controller;

  void toggle() => controller.toggle();
}
