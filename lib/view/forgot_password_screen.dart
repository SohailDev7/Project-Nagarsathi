import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../viewmodel/forgot_password_view_model.dart';
import '../constants/app_theme.dart';
import '../constants/validators.dart';
import '../widgets/ns_auth_controls.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_confetti.dart';
import '../widgets/ns_entrance.dart';
import '../widgets/ns_logo.dart';
import '../widgets/ns_mascot.dart';
import '../widgets/ns_primary_button.dart';
import '../widgets/ns_shake.dart';
import '../widgets/ns_speech_bubble.dart';
import '../widgets/ns_split_hero_scaffold.dart';
import '../widgets/ns_text_field.dart';

/// View for the password reset flow. All state and logic lives in
/// [ForgotPasswordViewModel].
class ForgotPasswordScreen extends StatelessWidget {
  const ForgotPasswordScreen({super.key, this.viewModel});

  /// Injectable for tests; a default ViewModel is created otherwise.
  final ForgotPasswordViewModel? viewModel;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<ForgotPasswordViewModel>(
      create: (_) => viewModel ?? ForgotPasswordViewModel(),
      child: const _ForgotPasswordView(),
    );
  }
}

class _ForgotPasswordView extends StatelessWidget {
  const _ForgotPasswordView();

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ForgotPasswordViewModel>();
    return Stack(
      children: [
        NsSplitHeroScaffold(
          topBar: _buildTopBar(context, vm),
          hero: _buildHero(context, vm),
          sheetChild: NsEntrance(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: KeyedSubtree(
                key: ValueKey(vm.sent),
                child: vm.sent
                    ? _buildSuccess(context, vm)
                    : _buildForm(context, vm),
              ),
            ),
          ),
        ),
        if (vm.celebrating)
          Positioned.fill(
            child: NsConfetti(pieces: 34, onCompleted: vm.stopCelebrating),
          ),
      ],
    );
  }

  Widget _buildTopBar(BuildContext context, ForgotPasswordViewModel vm) {
    final tokens = NsColors.of(context);
    return Row(
      children: [
        NsBackButton(onPressed: () => Navigator.of(context).pop()),
        const SizedBox(width: 6),
        const NsLogo(size: 28, depth: 0),
        const SizedBox(width: 8),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              'NagarSathi',
              style: TextStyle(
                fontSize: 18,
                height: 1.1,
                fontWeight: FontWeight.w700,
                color: tokens.heading,
                letterSpacing: -0.3,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        const NsAuthPreferencePills(),
      ],
    );
  }

  Widget _buildHero(BuildContext context, ForgotPasswordViewModel vm) {
    final tone = switch (vm.mood) {
      NsMascotMood.sad || NsMascotMood.angry => NsSpeechTone.error,
      NsMascotMood.celebrate || NsMascotMood.excited => NsSpeechTone.success,
      NsMascotMood.curious || NsMascotMood.sleepy => NsSpeechTone.info,
      _ => NsSpeechTone.neutral,
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 6, 0, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Align(
                alignment: Alignment.centerRight,
                child: NsSpeechBubble(
                  messages: [vm.message],
                  speaker: 'Sathi',
                  tailOnRight: true,
                  tone: tone,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          NsMascot(
            size: 82,
            mood: vm.mood,
            look: const Offset(0, 0.7),
            wave: vm.sent,
          ),
        ],
      ),
    );
  }

  Widget _buildForm(BuildContext context, ForgotPasswordViewModel vm) {
    final tokens = NsColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Forgot password?',
          style: TextStyle(
            fontSize: 30,
            height: 1.15,
            fontWeight: FontWeight.w700,
            color: tokens.heading,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 16),
        NsShake(
          controller: vm.shakeController,
          child: AutofillGroup(
            child: Form(
              key: vm.formKey,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: tokens.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: tokens.border, width: 1),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    NsTextField(
                      controller: vm.identifierController,
                      label: 'Email or phone',
                      hint: 'you@example.com or 98XXXXXXXX',
                      icon: vm.kind == IdentifierKind.phone
                          ? Icons.phone_iphone_rounded
                          : Icons.alternate_email_rounded,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.done,
                      validator: Validators.identifier,
                      autocorrect: false,
                      autofillHints: const [AutofillHints.username],
                      onChanged: vm.onChanged,
                      onFocusChange: vm.setFocused,
                      onFieldSubmitted: (_) => vm.sendInstructions(),
                      labelTrailing: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 160),
                        child: vm.kind == IdentifierKind.email
                            ? const NsChip(
                                key: ValueKey('email'),
                                label: 'EMAIL',
                                icon: Icons.mail_rounded,
                                compact: true,
                              )
                            : vm.kind == IdentifierKind.phone
                            ? const NsChip(
                                key: ValueKey('phone'),
                                label: 'PHONE',
                                icon: Icons.smartphone_rounded,
                                tone: NsChipTone.sky,
                                compact: true,
                              )
                            : const SizedBox.shrink(key: ValueKey('empty')),
                      ),
                    ),
                    const SizedBox(height: 18),
                    NsPrimaryButton(
                      label: 'Send reset link',
                      isLoading: vm.isLoading,
                      onPressed: vm.sendInstructions,
                      icon: Icons.send_rounded,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Back to sign in'),
          ),
        ),
      ],
    );
  }

  Widget _buildSuccess(BuildContext context, ForgotPasswordViewModel vm) {
    final tokens = NsColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: 56,
          height: 56,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: tokens.mint, shape: BoxShape.circle),
          child: Icon(
            Icons.mark_email_read_rounded,
            size: 26,
            color: tokens.accentText,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Reset link sent',
          style: TextStyle(
            fontSize: 28,
            height: 1.15,
            fontWeight: FontWeight.w700,
            color: tokens.heading,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Check ${vm.contact} for the reset instructions.',
          style: TextStyle(
            fontSize: 15,
            height: 1.45,
            fontWeight: FontWeight.w400,
            color: tokens.muted,
          ),
        ),
        const SizedBox(height: 22),
        NsPrimaryButton(
          label: 'Back to sign in',
          onPressed: () => Navigator.of(context).pop(),
          icon: Icons.arrow_forward_rounded,
        ),
        Center(
          child: TextButton(
            onPressed: vm.useAnotherContact,
            child: const Text('Use a different email or phone'),
          ),
        ),
      ],
    );
  }
}
