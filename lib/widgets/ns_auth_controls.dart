import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_locale.dart';
import '../constants/app_strings.dart';
import '../constants/language_controller.dart';
import '../constants/app_theme.dart';
import '../constants/theme_controller.dart';
import 'ns_auth_heading.dart';
import '../viewmodel/auth_controls_view_model.dart';

/// Compact iOS-style pill pair (`EN`/`ने` | Light/Dark icon).
class NsAuthPreferencePills extends StatelessWidget {
  const NsAuthPreferencePills({
    super.key,
    this.themeController,
    this.languageController,
    this.heroTag,
    this.onDarkHeader = false,
  });

  final ThemeController? themeController;
  final LanguageController? languageController;
  final String? heroTag;

  /// True when placed over a dark header (kept for compatibility).
  final bool onDarkHeader;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final viewModel = AuthControlsViewModel(
      themeController: themeController,
      languageController: languageController,
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final strings = context.l10n;
    final darkChrome = onDarkHeader || isDark;

    final bgColor = onDarkHeader
        ? Colors.white.withValues(alpha: 0.16)
        : tokens.surface;
    final borderColor = onDarkHeader
        ? Colors.white.withValues(alpha: 0.24)
        : tokens.border;
    final dividerColor = onDarkHeader
        ? Colors.white.withValues(alpha: 0.24)
        : tokens.hairline;
    final labelColor = darkChrome ? Colors.white : tokens.ink;
    final iconColor = darkChrome ? Colors.white : tokens.accentText;

    final content = Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: borderColor, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ValueListenableBuilder<AppLocale>(
            valueListenable: viewModel.localeListenable,
            builder: (context, locale, _) {
              final isNepali = locale.isNepali;
              return _PillToggleChip(
                key: const Key('global-language-toggle'),
                tooltip: isNepali
                    ? 'Switch language to English'
                    : 'नेपाली भाषामा बदल्नुहोस्',
                onTap: () {
                  HapticFeedback.selectionClick();
                  viewModel.toggleLanguage();
                },
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: Row(
                    key: ValueKey(locale.code),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isNepali
                            ? Icons.translate_rounded
                            : Icons.language_rounded,
                        size: 13.5,
                        color: iconColor,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        isNepali ? 'ने' : 'EN',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.1,
                          fontWeight: FontWeight.w600,
                          color: labelColor,
                          letterSpacing: 0.1,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          Container(
            width: 1,
            height: 14,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            color: dividerColor,
          ),
          ValueListenableBuilder<ThemeMode>(
            valueListenable: viewModel.themeListenable,
            builder: (context, mode, _) {
              return _PillToggleChip(
                key: const Key('global-theme-toggle'),
                tooltip: isDark
                    ? strings.switchToLightMode
                    : strings.switchToDarkMode,
                onTap: () {
                  HapticFeedback.selectionClick();
                  viewModel.toggleTheme(isDark: isDark);
                },
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: Icon(
                    isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                    key: ValueKey(isDark),
                    size: 15.5,
                    color: darkChrome ? Colors.white : tokens.accentText,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );

    if (heroTag == null) return content;
    return Hero(
      tag: heroTag!,
      flightShuttleBuilder: nsHeroShuttle,
      child: content,
    );
  }
}

class _PillToggleChip extends StatelessWidget {
  const _PillToggleChip({
    super.key,
    required this.tooltip,
    required this.onTap,
    required this.child,
  });

  final String tooltip;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(999),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// iOS-style social sign-in buttons: white cards with hairline borders.
class NsSocialAuthRow extends StatelessWidget {
  const NsSocialAuthRow({
    super.key,
    required this.onGooglePressed,
    this.onFacebookPressed,
    this.googleLoading = false,
    this.facebookLoading = false,
  });

  final VoidCallback? onGooglePressed;
  final VoidCallback? onFacebookPressed;
  final bool googleLoading;
  final bool facebookLoading;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final busy = googleLoading || facebookLoading;
    const fbBlue = Color(0xFF1877F2);

    return Row(
      children: [
        Expanded(
          child: _SocialButton(
            key: const Key('social-google-pill'),
            semanticLabel: context.l10n.continueWithGoogle,
            isLoading: googleLoading,
            loaderColor: tokens.accentText,
            onTap: busy ? null : onGooglePressed,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset(
                  'assets/icon/google_g.png',
                  width: 18,
                  height: 18,
                  filterQuality: FilterQuality.high,
                ),
                const SizedBox(width: 8),
                Text(
                  'Google',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: tokens.ink,
                    letterSpacing: -0.2,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (onFacebookPressed != null) ...[
          const SizedBox(width: 10),
          Expanded(
            child: _SocialButton(
              key: const Key('social-facebook-pill'),
              semanticLabel: context.l10n.continueWithFacebook,
              isLoading: facebookLoading,
              loaderColor: fbBlue,
              onTap: busy ? null : onFacebookPressed,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.facebook_rounded, size: 20, color: fbBlue),
                  const SizedBox(width: 8),
                  Text(
                    'Facebook',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: tokens.ink,
                      letterSpacing: -0.2,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _SocialButton extends StatefulWidget {
  const _SocialButton({
    super.key,
    required this.semanticLabel,
    required this.isLoading,
    required this.loaderColor,
    required this.onTap,
    required this.child,
  });

  final String semanticLabel;
  final bool isLoading;
  final Color loaderColor;
  final VoidCallback? onTap;
  final Widget child;

  @override
  State<_SocialButton> createState() => _SocialButtonState();
}

class _SocialButtonState extends State<_SocialButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final enabled = widget.onTap != null && !widget.isLoading;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled
            ? (_) {
                HapticFeedback.selectionClick();
                setState(() => _pressed = true);
              }
            : null,
        onTapUp: (_) {
          if (_pressed) setState(() => _pressed = false);
        },
        onTapCancel: () {
          if (_pressed) setState(() => _pressed = false);
        },
        onTap: enabled ? widget.onTap : null,
        child: AnimatedOpacity(
          opacity: _pressed && enabled ? 0.6 : 1,
          duration: const Duration(milliseconds: 90),
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: tokens.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: tokens.border, width: 1),
            ),
            child: Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 160),
                child: widget.isLoading
                    ? SizedBox(
                        key: const ValueKey('loader'),
                        width: 19,
                        height: 19,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.3,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            widget.loaderColor,
                          ),
                        ),
                      )
                    : FittedBox(
                        key: const ValueKey('label'),
                        fit: BoxFit.scaleDown,
                        child: widget.child,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
