import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';
import '../viewmodel/ns_primary_button_view_model.dart';

/// Modern gradient-accented primary CTA with subtle soft shadow and crisp tap scale.
class NsPrimaryButton extends StatefulWidget {
  const NsPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
    this.icon,
    this.height = 52,
    this.color,
    this.shadowColor = AppColors.primaryDark,
    this.borderColor = AppColors.primaryDark,
    this.gradientColors,
    this.foregroundColor,
    this.applePill = false,
    this.disabledColor,
    this.disabledForegroundColor,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;
  final IconData? icon;
  final double height;

  /// Fill colour. Null follows the theme, so dark mode gets the deeper green
  /// instead of the daylight lime.
  final Color? color;
  final Color shadowColor;
  final Color borderColor;
  final List<Color>? gradientColors;
  final Color? foregroundColor;

  /// Renders a flat, shadowless Apple-style pill button instead of the
  /// gradient-and-shadow default used elsewhere in the app.
  final bool applePill;
  final Color? disabledColor;
  final Color? disabledForegroundColor;

  @override
  State<NsPrimaryButton> createState() => _NsPrimaryButtonState();
}

class _NsPrimaryButtonState extends State<NsPrimaryButton> {
  late final NsPrimaryButtonViewModel _viewModel = NsPrimaryButtonViewModel(
    isLoading: widget.isLoading,
    onPressed: widget.onPressed,
    color: widget.color,
    gradientColors: widget.gradientColors,
    foregroundColor: widget.foregroundColor,
  );

  @override
  void didUpdateWidget(covariant NsPrimaryButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _viewModel.update(
      isLoading: widget.isLoading,
      onPressed: widget.onPressed,
      color: widget.color,
      gradientColors: widget.gradientColors,
      foregroundColor: widget.foregroundColor,
    );
  }

  @override
  void dispose() {
    _viewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _viewModel,
      builder: (context, _) => _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canTap = _viewModel.canTap;
    final fill = widget.color ?? scheme.primary;
    final onPrimary = widget.foregroundColor ?? scheme.onPrimary;
    final colors = widget.gradientColors ??
        [Color.lerp(fill, Colors.white, 0.08)!, fill];
    final disabledFill = widget.disabledColor ?? tokens.surfaceSoft;
    final disabledInk = widget.disabledForegroundColor ?? tokens.muted;

    return Semantics(
      button: true,
      enabled: canTap,
      label: widget.label,
      child: MouseRegion(
        cursor: canTap ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: canTap
              ? (_) {
                  HapticFeedback.selectionClick();
                  _viewModel.press();
                }
              : null,
          onTapUp: (_) => _viewModel.release(),
          onTapCancel: () => _viewModel.release(),
          onTap: canTap ? widget.onPressed : null,
          child: AnimatedScale(
            scale: _viewModel.pressed && canTap
                ? (widget.applePill ? 0.975 : 0.98)
                : 1.0,
            duration: const Duration(milliseconds: 90),
            curve: Curves.easeOut,
            child: AnimatedOpacity(
              opacity: widget.applePill && _viewModel.pressed && canTap
                  ? 0.86
                  : 1.0,
              duration: const Duration(milliseconds: 90),
              child: Container(
                height: widget.height,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                decoration: BoxDecoration(
                  gradient:
                      canTap && !widget.applePill && widget.gradientColors != null
                      ? LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: colors,
                        )
                      : null,
                  color: canTap ? fill : disabledFill,
                  borderRadius: BorderRadius.circular(
                    widget.applePill ? 999 : 14,
                  ),
                  border: canTap || widget.applePill
                      ? null
                      : Border.all(color: tokens.border, width: 1.2),
                  boxShadow:
                      canTap &&
                          !widget.applePill &&
                          widget.gradientColors != null
                      ? [
                          BoxShadow(
                            color: fill.withValues(
                              alpha: isDark ? 0.25 : 0.28,
                            ),
                            blurRadius: 14,
                            offset: const Offset(0, 6),
                          ),
                        ]
                      : const [],
                ),
                child: Center(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 160),
                    child: widget.isLoading
                        ? SizedBox(
                            key: const ValueKey('loader'),
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.6,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                onPrimary,
                              ),
                            ),
                          )
                        : FittedBox(
                            key: const ValueKey('label'),
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  widget.label,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: widget.applePill
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                    color: canTap ? onPrimary : disabledInk,
                                    letterSpacing: widget.applePill ? -0.2 : 0.1,
                                  ),
                                ),
                                if (widget.icon != null) ...[
                                  const SizedBox(width: 8),
                                  Icon(
                                    widget.icon,
                                    size: 19,
                                    color: canTap ? onPrimary : disabledInk,
                                  ),
                                ],
                              ],
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
