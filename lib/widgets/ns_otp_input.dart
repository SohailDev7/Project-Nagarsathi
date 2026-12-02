import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'view_models/ns_otp_input_view_model.dart';

/// 6-box dedicated OTP input with auto-advance, paste support, and auto-submit.
class NsOtpInput extends StatefulWidget {
  const NsOtpInput({
    super.key,
    required this.controller,
    this.length = 6,
    this.onCompleted,
    this.onChanged,
    this.enabled = true,
    this.hasError = false,
    this.autofocus = true,
  });

  final TextEditingController controller;
  final int length;
  final ValueChanged<String>? onCompleted;
  final ValueChanged<String>? onChanged;
  final bool enabled;
  final bool hasError;
  final bool autofocus;

  @override
  State<NsOtpInput> createState() => _NsOtpInputState();
}

class _NsOtpInputState extends State<NsOtpInput> {
  late final NsOtpInputViewModel _viewModel;

  @override
  void initState() {
    super.initState();
    _viewModel = NsOtpInputViewModel(
      controller: widget.controller,
      length: widget.length,
      onCompleted: widget.onCompleted,
      onChanged: widget.onChanged,
    );
  }

  @override
  void didUpdateWidget(covariant NsOtpInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _viewModel.attachController(widget.controller);
    }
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

    return Row(
      children: [
        for (var i = 0; i < widget.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: _OtpDigitBox(
              key: Key('otp-box-$i'),
              controller: _viewModel.boxControllers[i],
              focusNode: _viewModel.focusNodes[i],
              enabled: widget.enabled,
              autofocus: widget.autofocus && i == 0,
              focused: _viewModel.focusedIndex == i,
              filled: _viewModel.isFilled(i),
              hasError: widget.hasError,
              tokens: tokens,
              primary: scheme.primary,
              onChanged: (val) => _viewModel.handleChanged(i, val),
            ),
          ),
        ],
      ],
    );
  }
}

class _OtpDigitBox extends StatelessWidget {
  const _OtpDigitBox({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.autofocus,
    required this.focused,
    required this.filled,
    required this.hasError,
    required this.tokens,
    required this.primary,
    required this.onChanged,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final bool autofocus;
  final bool focused;
  final bool filled;
  final bool hasError;
  final NsColors tokens;
  final Color primary;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final borderColor = hasError
        ? tokens.errorBorder
        : focused
        ? primary
        : filled
        ? tokens.primaryStrong.withValues(alpha: 0.7)
        : tokens.inputBorder;

    final fillColor = focused
        ? tokens.mint.withValues(alpha: 0.45)
        : filled
        ? tokens.surfaceSoft
        : tokens.surface;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOut,
      height: 54,
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: borderColor,
          width: focused ? 2.4 : 1.8,
        ),
      ),
      child: Center(
        child: TextField(
          controller: controller,
          focusNode: focusNode,
          enabled: enabled,
          autofocus: autofocus,
          textAlign: TextAlign.center,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.oneTimeCode],
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
          ],
          style: TextStyle(
            fontSize: 22,
            height: 1.1,
            fontWeight: FontWeight.w900,
            color: tokens.heading,
          ),
          cursorColor: tokens.accentText,
          decoration: const InputDecoration(
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            errorBorder: InputBorder.none,
            focusedErrorBorder: InputBorder.none,
            disabledBorder: InputBorder.none,
            filled: false,
            contentPadding: EdgeInsets.zero,
            isCollapsed: true,
          ),
          onChanged: onChanged,
        ),
      ),
    );
  }
}
