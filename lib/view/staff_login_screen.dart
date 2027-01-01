import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../viewmodel/staff_login_view_model.dart';
import '../constants/app_strings.dart';
import '../repo/session_service.dart';
import '../repo/staff_auth_service.dart';
import '../constants/app_theme.dart';
import '../constants/validators.dart';
import '../widgets/app_lock_gate.dart';
import '../widgets/ns_auth_controls.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_confetti.dart';
import '../widgets/ns_entrance.dart';
import '../widgets/ns_otp_input.dart';
import '../widgets/ns_primary_button.dart';
import '../widgets/ns_process_splash.dart';
import '../widgets/ns_route.dart';
import '../widgets/ns_shake.dart';
import '../widgets/ns_text_field.dart';
import 'login_screen.dart';
import 'municipality_home_screen.dart';
import 'staff_home_screen.dart';
import 'superadmin_home_screen.dart';

class StaffLoginScreen extends StatelessWidget {
  const StaffLoginScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<StaffLoginViewModel>(
      create: (_) => StaffLoginViewModel(),
      child: const _StaffLoginView(),
    );
  }
}

class _StaffLoginView extends StatefulWidget {
  const _StaffLoginView();

  @override
  State<_StaffLoginView> createState() => _StaffLoginViewState();
}

class _StaffLoginViewState extends State<_StaffLoginView> {
  final _formKey = GlobalKey<FormState>();
  final _passwordFocusNode = FocusNode();
  final _shakeController = NsShakeController();

  /// Kept true from a successful sign-in until the workspace route replaces this
  /// one, so the splash covers the whole hand-over.
  bool _leaving = false;

  @override
  void dispose() {
    _passwordFocusNode.dispose();
    _shakeController.dispose();
    super.dispose();
  }

  bool get _isCurrentRoute => ModalRoute.of(context)?.isCurrent ?? false;

  void _failValidation(StaffLoginViewModel vm) {
    HapticFeedback.mediumImpact();
    _shakeController.shake();
    vm.failValidation();
  }

  void _fail(StaffLoginViewModel vm, String message) {
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    _shakeController.shake();
    vm.fail(message);
  }

  Future<void> _signIn(StaffLoginViewModel vm) async {
    if (vm.isLoading) return;
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) {
      _failValidation(vm);
      return;
    }

    TextInput.finishAutofillContext();
    final result = await vm.signInWithEmail();
    if (!mounted) return;
    switch (result) {
      case StaffSignInSuccess(:final session):
        await _openStaffHome(vm, session);
      case StaffSignInInvalid():
        _failValidation(vm);
      case StaffSignInFailure(:final message):
        _fail(vm, message);
    }
  }

  /// Emails a reset link to the address typed above.
  Future<void> _forgotPassword(StaffLoginViewModel vm) async {
    if (vm.isLoading) return;
    FocusScope.of(context).unfocus();
    final strings = context.l10n;

    final result = await vm.sendPasswordReset(strings);
    if (!mounted) return;
    switch (result) {
      case StaffResetSent(:final email):
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.staffPasswordResetSent(email))),
        );
      case StaffResetNeedsEmail():
        _fail(vm, strings.staffPasswordResetNeedsEmail);
      case StaffResetFailure(:final message):
        _fail(vm, message);
    }
  }

  Future<void> _sendCode(
    StaffLoginViewModel vm, {
    bool resending = false,
  }) async {
    if (vm.isLoading) return;
    FocusScope.of(context).unfocus();
    if (!resending && !(_formKey.currentState?.validate() ?? false)) {
      _failValidation(vm);
      return;
    }

    final result = await vm.sendCode(resending: resending);
    if (!mounted) return;
    switch (result) {
      case StaffCodeSent(:final autoVerify):
        if (!_isCurrentRoute) return;
        HapticFeedback.selectionClick();
        if (autoVerify) await _verifyCode(vm, autoVerified: true);
      case StaffCodeFailure(:final message):
        if (message.isNotEmpty) _fail(vm, message);
    }
  }

  Future<void> _verifyCode(
    StaffLoginViewModel vm, {
    bool autoVerified = false,
  }) async {
    if (vm.isLoading) return;
    FocusScope.of(context).unfocus();

    final result = await vm.verifyCode(
      autoVerified: autoVerified,
      strings: context.l10n,
    );
    if (!mounted) return;
    switch (result) {
      case StaffSignInSuccess(:final session):
        await _openStaffHome(vm, session);
      case StaffSignInInvalid():
        break;
      case StaffSignInFailure(:final message):
        _fail(vm, message);
    }
  }

  Future<void> _openStaffHome(
    StaffLoginViewModel vm,
    StaffSession session,
  ) async {
    if (!mounted || !_isCurrentRoute) return;

    if (session.mustChangePassword) {
      final changed = await _promptPasswordChange(vm);
      if (!changed) {
        await StaffAuthService.signOut();
        if (mounted) {
          vm.setCelebrating(false);
          vm.failValidation();
        }
        return;
      }
    }

    if (!mounted || !_isCurrentRoute) return;
    vm.setCelebrating(true);
    if (mounted) setState(() => _leaving = true);
    HapticFeedback.mediumImpact();

    await Future<void>.delayed(const Duration(milliseconds: 520));
    if (!mounted || !_isCurrentRoute) {
      await StaffAuthService.signOut();
      return;
    }

    // Default to a remembered session so reopening the app restores the staff
    // workspace; the remember-me prompt can still clear it if declined.
    await const SessionService().saveStaffSession(
      identifier: session.identifier,
      isPhone: session.isPhone,
      isSuperAdmin: session.isSuperAdmin,
    );
    await const SessionService().saveRememberMe(true);

    TextInput.finishAutofillContext();
    if (session.municipality != null) {
      await const SessionService().saveStaffSession(
        identifier: session.identifier,
        isPhone: session.isPhone,
        municipality: session.municipality,
      );
    }
    if (!mounted || !_isCurrentRoute) return;
    Navigator.of(context).pushAndRemoveUntil(
      NsPageRoute<void>(
        style: NsTransitionStyle.fade,
        builder: (_) => AppLockGate(
          isStaff: true,
          child: session.municipality != null
              ? MunicipalityHomeScreen(
                  staffIdentifier: session.identifier,
                  municipality: session.municipality!,
                )
              : session.isSuperAdmin
              ? SuperAdminHomeScreen(
                  staffIdentifier: session.identifier,
                  showRememberMePrompt: true,
                )
              : StaffHomeScreen(
                  staffIdentifier: session.identifier,
                  isPhone: session.isPhone,
                  showRememberMePrompt: true,
                ),
        ),
      ),
      (route) => false,
    );
  }

  Future<bool> _promptPasswordChange(StaffLoginViewModel vm) async {
    final newPasswordController = TextEditingController();
    final confirmPasswordController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    var isSubmitting = false;
    String? localError;

    final result = await showModalBottomSheet<bool>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (bottomSheetContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final tokens = NsColors.of(context);
            final isDark = Theme.of(context).brightness == Brightness.dark;
            final viewInsets = MediaQuery.of(context).viewInsets;

            return Container(
              padding: EdgeInsets.fromLTRB(24, 20, 24, 24 + viewInsets.bottom),
              decoration: BoxDecoration(
                color: isDark ? tokens.surface : Colors.white,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(20),
                ),
              ),
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 5,
                        decoration: BoxDecoration(
                          color: tokens.hairline,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      context.l10n.staffSetPermanentPassword,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: tokens.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      context.l10n.staffTemporaryPasswordInstructions,
                      style: TextStyle(
                        fontSize: 13,
                        color: tokens.muted,
                        height: 1.4,
                      ),
                    ),
                    if (localError != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.error.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppColors.error.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Text(
                          localError!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.error,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    NsTextField(
                      controller: newPasswordController,
                      label: context.l10n.staffNewPassword,
                      hint: context.l10n.staffPasswordLengthHint,
                      icon: Icons.lock_outline_rounded,
                      obscureText: true,
                      validator: (v) {
                        if (v == null || v.trim().length < 6) {
                          return context.l10n.staffPasswordLengthError;
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    NsTextField(
                      controller: confirmPasswordController,
                      label: context.l10n.staffConfirmNewPassword,
                      hint: context.l10n.staffReenterPassword,
                      icon: Icons.lock_reset_rounded,
                      obscureText: true,
                      validator: (v) {
                        if (v != newPasswordController.text) {
                          return context.l10n.errPasswordMatch;
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 20),
                    NsPrimaryButton(
                      label: context.l10n.staffUpdateAndSignIn,
                      isLoading: isSubmitting,
                      onPressed: isSubmitting
                          ? null
                          : () async {
                              if (!formKey.currentState!.validate()) return;
                              setModalState(() {
                                isSubmitting = true;
                                localError = null;
                              });
                              final error = await vm.updateStaffPassword(
                                newPasswordController.text.trim(),
                              );
                              if (error == null) {
                                if (bottomSheetContext.mounted) {
                                  Navigator.of(bottomSheetContext).pop(true);
                                }
                              } else {
                                setModalState(() {
                                  isSubmitting = false;
                                  localError = error;
                                });
                              }
                            },
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: isSubmitting
                          ? null
                          : () => Navigator.of(bottomSheetContext).pop(false),
                      child: Text(
                        context.l10n.staffCancelAndSignOut,
                        style: TextStyle(color: tokens.muted),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    // Wait for the modal sheet's exit animation to finish before disposing
    // controllers so the closing frame doesn't flash a disposed-controller error.
    Future<void>.delayed(const Duration(milliseconds: 400), () {
      newPasswordController.dispose();
      confirmPasswordController.dispose();
    });
    return result == true;
  }

  void _backToCitizenSignIn() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
      return;
    }

    navigator.pushReplacement(
      NsPageRoute<void>(builder: (_) => const LoginScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final vm = context.watch<StaffLoginViewModel>();
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: tokens.background,
      body: Stack(
        children: [
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final horizontal = constraints.maxWidth < 380 ? 20.0 : 24.0;
                final maxW = constraints.maxWidth - horizontal * 2;
                final contentWidth = maxW > 440
                    ? 440.0
                    : (maxW < 0 ? 0.0 : maxW);

                return Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        horizontal,
                        8,
                        horizontal,
                        4,
                      ),
                      child: Center(
                        child: SizedBox(
                          width: contentWidth,
                          child: _buildTopBar(tokens, scheme),
                        ),
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        physics: const BouncingScrollPhysics(
                          parent: AlwaysScrollableScrollPhysics(),
                        ),
                        padding: EdgeInsets.fromLTRB(
                          horizontal,
                          8,
                          horizontal,
                          28,
                        ),
                        child: Center(
                          child: SizedBox(
                            width: contentWidth,
                            child: NsEntrance(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _buildHero(tokens),
                                  const SizedBox(height: 28),
                                  _buildCard(vm, tokens, scheme),
                                  const SizedBox(height: 20),
                                  _buildFooter(tokens, scheme),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          if (vm.celebrating)
            Positioned.fill(
              child: NsConfetti(
                onCompleted: () {
                  if (mounted) vm.setCelebrating(false);
                },
              ),
            ),
          Positioned.fill(
            child: NsProcessSplash(
              visible: vm.isLoading || vm.celebrating || _leaving,
              title: context.l10n.processSigningIn,
              subtitle: context.l10n.staffSignInTitle,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(NsColors tokens, ColorScheme scheme) {
    final strings = context.l10n;
    return Row(
      children: [
        NsBackButton(onPressed: _backToCitizenSignIn),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: tokens.surfaceSoft,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: tokens.hairline, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.verified_user_rounded,
                size: 13,
                color: tokens.accentText,
              ),
              const SizedBox(width: 5),
              Text(
                strings.staffBadgeShort.toUpperCase(),
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: tokens.heading,
                  letterSpacing: 0.8,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        NsAuthPreferencePills(onDarkHeader: false),
      ],
    );
  }

  Widget _buildHero(NsColors tokens) {
    final strings = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: tokens.surfaceSoft,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tokens.hairline, width: 1),
          ),
          child: Icon(
            Icons.shield_moon_outlined,
            size: 27,
            color: tokens.accentText,
          ),
        ),
        const SizedBox(height: 22),
        Text(
          strings.staffSignInTitle,
          style: TextStyle(
            fontSize: 34,
            height: 1.1,
            fontWeight: FontWeight.w700,
            letterSpacing: -1.1,
            color: tokens.heading,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          strings.staffWorkspaceSubtitle,
          style: TextStyle(
            fontSize: 15.5,
            height: 1.4,
            fontWeight: FontWeight.w500,
            color: tokens.muted,
          ),
        ),
      ],
    );
  }

  Widget _buildCard(
    StaffLoginViewModel vm,
    NsColors tokens,
    ColorScheme scheme,
  ) {
    final strings = context.l10n;

    return NsShake(
      controller: _shakeController,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: tokens.hairline, width: 1),
        ),
        child: AutofillGroup(
          child: AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildIdentifierField(vm),
                  if (vm.showError && vm.errorMessage != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.errorBorder.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: tokens.errorBorder.withValues(alpha: 0.32),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            size: 18,
                            color: tokens.errorBorder,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              vm.errorMessage!,
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.35,
                                fontWeight: FontWeight.w600,
                                color: tokens.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (!vm.isPhoneFlow) ...[
                    NsTextField(
                      controller: vm.passwordController,
                      focusNode: _passwordFocusNode,
                      label: strings.password,
                      hint: strings.passwordHint,
                      icon: Icons.lock_rounded,
                      obscureText: true,
                      textInputAction: TextInputAction.done,
                      validator: (value) => value == null || value.isEmpty
                          ? strings.staffEnterPassword
                          : null,
                      autofillHints: const [AutofillHints.password],
                      onFieldSubmitted: (_) => _signIn(vm),
                      onChanged: (_) => vm.clearError(),
                    ),
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: vm.isLoading
                            ? null
                            : () => _forgotPassword(vm),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 6,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          strings.staffForgotPassword,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: tokens.primaryStrong,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    NsPrimaryButton(
                      label: strings.signIn,
                      isLoading: vm.isLoading,
                      onPressed: () => _signIn(vm),
                      applePill: true,
                      color: scheme.primary,
                      foregroundColor: scheme.onPrimary,
                    ),
                  ] else ...[
                    if (vm.step == StaffLoginStep.code) ...[
                      const SizedBox(height: 14),
                      NsOtpInput(
                        controller: vm.otpController,
                        enabled: !vm.isLoading,
                        hasError: vm.showError,
                        onChanged: (_) => vm.clearError(),
                        onCompleted: (_) => _verifyCode(vm),
                      ),
                      const SizedBox(height: 10),
                      Center(
                        child: vm.resendRemaining > 0
                            ? Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.surfaceSoft,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: tokens.hairline),
                                ),
                                child: Text(
                                  strings.resendIn(vm.resendRemaining),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.muted,
                                  ),
                                ),
                              )
                            : TextButton.icon(
                                onPressed: vm.isLoading
                                    ? null
                                    : () => _sendCode(vm, resending: true),
                                icon: const Icon(
                                  Icons.refresh_rounded,
                                  size: 16,
                                ),
                                label: Text(strings.resendCode),
                              ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    if (vm.step == StaffLoginStep.phone)
                      NsPrimaryButton(
                        label: strings.staffSendCode,
                        isLoading: vm.isLoading,
                        onPressed: () => _sendCode(vm),
                        applePill: true,
                        color: scheme.primary,
                        foregroundColor: scheme.onPrimary,
                      )
                    else ...[
                      NsPrimaryButton(
                        label: strings.verifyAndSignIn,
                        isLoading: vm.isLoading,
                        onPressed: () => _verifyCode(vm),
                        applePill: true,
                        color: scheme.primary,
                        foregroundColor: scheme.onPrimary,
                      ),
                      const SizedBox(height: 8),
                      Center(
                        child: TextButton(
                          onPressed: vm.isLoading ? null : vm.changeNumber,
                          child: Text(strings.changeIdentifier),
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildIdentifierField(StaffLoginViewModel vm) {
    final strings = context.l10n;
    final isPhone = vm.isPhoneFlow;

    return NsTextField(
      controller: vm.identifierController,
      label: strings.emailOrPhone,
      hint: isPhone ? strings.staffMobileNumberHint : strings.emailOrPhoneHint,
      icon: isPhone
          ? Icons.phone_android_rounded
          : Icons.alternate_email_rounded,
      keyboardType: TextInputType.emailAddress,
      textInputAction: isPhone ? TextInputAction.done : TextInputAction.next,
      validator: (value) {
        if (Validators.identifierKind(value) == IdentifierKind.phone) {
          return Validators.nepaliPhone(value, strings: strings);
        }
        return Validators.identifier(value, strings: strings);
      },
      autocorrect: false,
      enabled: vm.step == StaffLoginStep.phone,
      autofillHints: isPhone
          ? const [AutofillHints.telephoneNumber]
          : const [AutofillHints.username],
      helper: isPhone ? strings.staffNepaliMobileOnly : null,
      onChanged: vm.onIdentifierChanged,
      onFieldSubmitted: (_) {
        if (isPhone) {
          _sendCode(vm);
        } else {
          _passwordFocusNode.requestFocus();
        }
      },
      labelTrailing: AnimatedSwitcher(
        duration: const Duration(milliseconds: 160),
        child: isPhone
            ? NsChip(
                key: const ValueKey('phone'),
                label: strings.phone,
                icon: Icons.smartphone_rounded,
                tone: NsChipTone.sky,
                compact: true,
              )
            : vm.kind == IdentifierKind.email
            ? NsChip(
                key: const ValueKey('email'),
                label: strings.email,
                icon: Icons.mail_rounded,
                compact: true,
              )
            : const SizedBox.shrink(key: ValueKey('empty')),
      ),
    );
  }

  Widget _buildFooter(NsColors tokens, ColorScheme scheme) {
    final strings = context.l10n;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(Icons.shield_outlined, size: 15, color: tokens.muted),
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                strings.staffAccessIssued,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  fontWeight: FontWeight.w500,
                  color: tokens.muted,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: _backToCitizenSignIn,
          child: Text(
            strings.citizenPortal,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: tokens.primaryStrong,
            ),
          ),
        ),
      ],
    );
  }
}
