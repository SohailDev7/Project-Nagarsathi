import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../constants/app_strings.dart';
import '../repo/auth_service.dart';
import '../constants/app_theme.dart';
import 'ns_background.dart';
import 'ns_mascot.dart';
import 'ns_otp_input.dart';
import 'ns_outline_button.dart';
import 'ns_primary_button.dart';
import '../viewmodel/email_verification_gate_view_model.dart';

/// Holds a signed-in citizen at email verification until their address is
/// confirmed with a 6-digit code.
///
/// Google and Facebook sign-ins already carry a proven email, and accounts
/// without an email (phone-only) are not gated. The verification itself runs
/// through the same central worker as sign-up, then asks the worker to stamp
/// `emailVerified` on the Firebase account.
class NsEmailVerificationGate extends StatelessWidget {
  const NsEmailVerificationGate({
    super.key,
    required this.child,
    required this.onSignOut,
    this.authService = const AuthService(),
  });

  final Widget child;

  /// Sends the citizen back to the sign-in screen after signing out.
  final VoidCallback onSignOut;

  final AuthService authService;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<EmailVerificationGateViewModel>(
      create: (_) =>
          EmailVerificationGateViewModel(authService: authService)..start(),
      child: _EmailVerificationGateView(onSignOut: onSignOut, child: child),
    );
  }
}

class _EmailVerificationGateView extends StatelessWidget {
  const _EmailVerificationGateView({
    required this.child,
    required this.onSignOut,
  });

  final Widget child;
  final VoidCallback onSignOut;

  Future<void> _sendCode(
    BuildContext context,
    EmailVerificationGateViewModel viewModel,
  ) async {
    final message = await viewModel.sendCode(context.l10n);
    if (message != null && context.mounted) {
      _showMessage(context, message);
    }
  }

  Future<void> _verify(
    BuildContext context,
    EmailVerificationGateViewModel viewModel,
  ) async {
    final message = await viewModel.verify(context.l10n);
    if (!context.mounted || message == null) return;
    HapticFeedback.mediumImpact();
    _showMessage(context, message);
  }

  Future<void> _signOut(
    BuildContext context,
    EmailVerificationGateViewModel viewModel,
  ) async {
    HapticFeedback.selectionClick();
    await viewModel.signOut();
    if (!context.mounted) return;
    onSignOut();
  }

  void _showMessage(BuildContext context, String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<EmailVerificationGateViewModel>();
    if (viewModel.verified) return child;

    final tokens = NsColors.of(context);
    final strings = context.l10n;

    return Scaffold(
      key: const Key('verify-email-gate'),
      body: NsBackground(
        ambientGlow: true,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 28, 22, 28),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 430),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Center(
                      child: NsMascot(
                        size: 116,
                        mood: NsMascotMood.curious,
                        look: Offset(0, 0.2),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      strings.verifyEmailTitle,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 24,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.6,
                        color: tokens.heading,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      strings.verifyEmailBody,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.muted,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.mint,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: tokens.border),
                        ),
                        child: Text(
                          viewModel.email ?? '',
                          key: const Key('verify-email-address'),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: tokens.accentText,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    if (viewModel.codeSent) ...[
                      Text(
                        strings.verificationCode,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: tokens.muted,
                        ),
                      ),
                      const SizedBox(height: 8),
                      NsOtpInput(
                        key: const Key('verify-email-code'),
                        controller: viewModel.codeController,
                        enabled: !viewModel.verifying,
                        hasError: viewModel.error != null,
                        onCompleted: (_) => _verify(context, viewModel),
                      ),
                      const SizedBox(height: 16),
                      NsPrimaryButton(
                        key: const Key('verify-email-submit'),
                        label: strings.verifyEmailAction,
                        icon: Icons.verified_rounded,
                        isLoading: viewModel.verifying,
                        onPressed: () => _verify(context, viewModel),
                      ),
                      const SizedBox(height: 8),
                      NsOutlineButton(
                        key: const Key('verify-email-resend'),
                        label: viewModel.seconds > 0
                            ? strings.resendIn(viewModel.seconds)
                            : strings.resendCode,
                        icon: Icons.refresh_rounded,
                        onPressed: (viewModel.sending || viewModel.seconds > 0)
                            ? null
                            : () => _sendCode(context, viewModel),
                      ),
                    ] else
                      NsPrimaryButton(
                        key: const Key('verify-email-send'),
                        label: strings.sendCode,
                        icon: Icons.mark_email_unread_rounded,
                        isLoading: viewModel.sending,
                        onPressed: () => _sendCode(context, viewModel),
                      ),
                    if (viewModel.error != null) ...[
                      const SizedBox(height: 14),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          viewModel.error!,
                          key: const Key('verify-email-error'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
                            fontWeight: FontWeight.w700,
                            color: tokens.errorBorder,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextButton(
                      key: const Key('verify-email-sign-out'),
                      onPressed: () => _signOut(context, viewModel),
                      child: Text(
                        strings.signOut,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: tokens.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
