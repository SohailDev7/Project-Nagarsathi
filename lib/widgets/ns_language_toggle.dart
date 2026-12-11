import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_locale.dart';
import '../constants/language_controller.dart';
import '../constants/app_theme.dart';
import 'ns_pressable.dart';
import '../viewmodel/ns_language_toggle_view_model.dart';

/// Tactile, one-tap global language switch (Nepali / English) for top headers.
///
/// Styled like the dark-mode switcher: a single chunky pill with an icon and
/// the current language name. Tapping flips to the other language.
class NsLanguageToggle extends StatelessWidget {
  const NsLanguageToggle({super.key, this.controller, this.compact = false});

  /// Optional injected controller for testing. Defaults to [LanguageController.instance].
  final LanguageController? controller;

  /// Slightly tighter padding for constrained headers.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final viewModel = NsLanguageToggleViewModel(controller: controller);
    return ValueListenableBuilder<AppLocale>(
      valueListenable: viewModel.localeListenable,
      builder: (context, locale, _) {
        final tokens = NsColors.of(context);
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final isNepali = locale.isNepali;

        return NsPressable(
          key: const Key('global-language-toggle'),
          onTap: () {
            HapticFeedback.selectionClick();
            viewModel.toggle();
          },
          color: isDark ? tokens.mint : AppColors.mint,
          borderColor: isDark ? tokens.border : AppColors.primary,
          shadowColor: isDark ? tokens.background : AppColors.primaryDark,
          depth: 2,
          radius: 999,
          expand: false,
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 9 : 11,
            vertical: compact ? 6 : 7,
          ),
          semanticLabel: isNepali
              ? 'Switch language to English'
              : 'नेपाली भाषामा बदल्नुहोस्',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isNepali ? Icons.translate_rounded : Icons.language_rounded,
                size: compact ? 13 : 15,
                color: isDark
                    ? Theme.of(context).colorScheme.secondary
                    : AppColors.forest,
              ),
              const SizedBox(width: 5),
              Text(
                locale.label,
                style: TextStyle(
                  fontSize: compact ? 11 : 11.5,
                  height: 1.1,
                  fontWeight: FontWeight.w900,
                  color: isDark ? Colors.white : AppColors.forest,
                  letterSpacing: 0.1,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
