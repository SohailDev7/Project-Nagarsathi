import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'view_models/ns_primary_button_view_model.dart';

/// Modern gradient-accented primary CTA with subtle soft shadow and crisp tap scale.
class NsPrimaryButton extends StatefulWidget {
  const NsPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
    this.icon,
    this.height = 52,
    this.color = AppColors.primary,
    this.shadowColor = AppColors.primaryDark,
    this.borderColor = AppColors.primaryDark,
    this.gradientColors,
    this.foregroundColor,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;
  final IconData? icon;
  final double height;
  final Color color;
  final Color shadowColor;
  final Color borderColor;
  final List<Color>? gradientColors;
  final Color? foregroundColor;

  @override
  State<NsPrimaryButton> createState() => _NsPrimaryButtonState();
}

class _NsPrimaryButtonState extends State<NsPrimaryButton> {
  late final NsPrimaryButtonViewModel _viewModel =
      NsPrimaryButtonViewModel(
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canTap = _viewModel.canTap;
    final onPrimary =
        widget.foregroundColor ?? Theme.of(context).colorScheme.onPrimary;
    final colors = _viewModel.colors;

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
            scale: _viewModel.pressed && canTap ? 0.98 : 1.0,
            duration: const Duration(milliseconds: 90),
            curve: Curves.easeOut,
            child: Container(
              height: widget.height,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                gradient: canTap
                    ? LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: colors,
                      )
                    : null,
                color: canTap ? null : tokens.surfaceSoft,
                borderRadius: BorderRadius.circular(15),
                border: canTap
                    ? null
                    : Border.all(color: tokens.border, width: 1.2),
                boxShadow: canTap
                    ? [
                        BoxShadow(
                          color: widget.color.withValues(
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
                                  fontWeight: FontWeight.w800,
                                  color: canTap ? onPrimary : tokens.muted,
                                  letterSpacing: 0.1,
                                ),
                              ),
                              if (widget.icon != null) ...[
                                const SizedBox(width: 8),
                                Icon(
                                  widget.icon,
                                  size: 19,
                                  color: canTap ? onPrimary : tokens.muted,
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
    );
  }
}
