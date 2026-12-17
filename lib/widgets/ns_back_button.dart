import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';
import '../viewmodel/ns_back_button_view_model.dart';

/// Plain iOS-style back chevron with a 44 pt hit area.
class NsBackButton extends StatefulWidget {
  const NsBackButton({
    super.key,
    this.onPressed,
    this.icon = Icons.chevron_left_rounded,
    this.onDarkHeader = false,
  });

  final VoidCallback? onPressed;
  final IconData icon;
  final bool onDarkHeader;

  @override
  State<NsBackButton> createState() => _NsBackButtonState();
}

class _NsBackButtonState extends State<NsBackButton> {
  final NsBackButtonViewModel _viewModel = NsBackButtonViewModel();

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
    final darkChrome = widget.onDarkHeader || isDark;
    final iconColor = darkChrome ? Colors.white : tokens.accentText;

    return Semantics(
      button: true,
      label: 'Back',
      child: Tooltip(
        message: 'Back',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) {
            HapticFeedback.selectionClick();
            _viewModel.press();
          },
          onTapUp: (_) => _viewModel.release(),
          onTapCancel: () => _viewModel.release(),
          onTap: widget.onPressed ?? () => Navigator.of(context).maybePop(),
          child: AnimatedScale(
            scale: _viewModel.pressed ? 0.9 : 1.0,
            duration: const Duration(milliseconds: 90),
            curve: Curves.easeOut,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Center(
                child: Icon(widget.icon, size: 30, color: iconColor),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
