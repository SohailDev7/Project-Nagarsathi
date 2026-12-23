import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../viewmodel/login_view_model.dart';
import '../constants/app_strings.dart';
import '../constants/language_controller.dart';
import '../repo/auth_service.dart';
import '../constants/app_theme.dart';
import '../constants/theme_controller.dart';
import '../constants/validators.dart';
import '../widgets/app_lock_gate.dart';
import '../widgets/ns_auth_controls.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_confetti.dart';
import '../widgets/ns_email_verification_gate.dart';
import '../widgets/ns_deactivated_account_dialog.dart';
import '../widgets/ns_entrance.dart';
import '../widgets/ns_floating_mascot.dart';
import '../widgets/ns_google_button.dart';
import '../widgets/ns_logo.dart';
import '../widgets/ns_mascot.dart';
import '../widgets/ns_outline_button.dart';
import '../widgets/ns_primary_button.dart';
import '../widgets/ns_process_splash.dart';
import '../widgets/ns_route.dart';
import '../widgets/ns_shake.dart';
import '../widgets/ns_speech_bubble.dart';
import '../widgets/ns_split_hero_scaffold.dart';
import '../widgets/ns_text_field.dart';
import 'forgot_password_screen.dart';
import 'home_screen.dart';
import 'sign_up_screen.dart';
import 'staff_login_screen.dart';

/// View for citizen sign-in. State and business rules live in
/// [LoginViewModel]; this widget renders it and owns navigation/dialogs.
class LoginScreen extends StatelessWidget {
  const LoginScreen({
    super.key,
    this.themeController,
    this.languageController,
    this.authService = const AuthService(),
    this.viewModel,
    this.initialEmail,
  });

  /// Injectable for tests; defaults to the app-wide controller.
  final ThemeController? themeController;
  final LanguageController? languageController;

  /// Injectable for tests; checks the account's deletion stage on sign-in.
  final AuthService authService;

  /// Injectable for tests; replaces the default ViewModel.
  final LoginViewModel? viewModel;

  /// Prefills the email field when switching back to a saved account that
  /// needs a fresh sign-in.
  final String? initialEmail;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<LoginViewModel>(
      create: (_) =>
          viewModel ??
          LoginViewModel(
            authService: authService,
            initialEmail: initialEmail,
          ),
      child: _LoginView(
        themeController: themeController,
        languageController: languageController,
      ),
    );
  }
}

class _LoginView extends StatefulWidget {
  const _LoginView({this.themeController, this.languageController});

  final ThemeController? themeController;
  final LanguageController? languageController;

  @override
  State<_LoginView> createState() => _LoginViewState();
}

class _LoginViewState extends State<_LoginView> with WidgetsBindingObserver {
  static const _authChannel = MethodChannel('com.softwarica.nagarsathi/auth');

  LoginViewModel get vm => context.read<LoginViewModel>();

  StreamSubscription<Uri>? _emailLinkSubscription;
  bool _wiredEmailLinks = false;

  /// Set once sign-in succeeds and kept true, so the splash stays up until the
  /// home screen replaces this route. The form must never flash back between
  /// "Signing you in" and the home screen.
  bool _leaving = false;

  ThemeController get _themeController =>
      widget.themeController ?? ThemeController.instance;

  LanguageController get _languageController =>
      widget.languageController ?? LanguageController.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_wiredEmailLinks) return;
    _wiredEmailLinks = true;
    if (!AuthService.isConfigured) return;

    _emailLinkSubscription = AppLinks().uriLinkStream.listen(
      (uri) => _handleIncomingEmailSignInLink(uri.toString()),
      onError: (Object error) {
        if (error is MissingPluginException) return;
        if (!mounted) return;
        vm.showSignInFailure(context.l10n.signInFailure);
      },
    );
    unawaited(_handleInitialEmailSignInLink());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final sub = _emailLinkSubscription;
    if (sub != null) {
      unawaited(sub.cancel().catchError((Object _) {}));
    }
    super.dispose();
  }

  Future<void> _handleInitialEmailSignInLink() async {
    try {
      final link = await AppLinks().getInitialLink();
      if (link != null) {
        await _handleIncomingEmailSignInLink(link.toString());
      }
    } on MissingPluginException {
      // App-link delivery is unavailable in widget tests and unsupported hosts.
    } catch (_) {
      if (!mounted) return;
      vm.showSignInFailure(context.l10n.signInFailure);
    }
  }

  Future<void> _handleIncomingEmailSignInLink(String link) async {
    if (!mounted) return;
    final outcome = await vm.handleIncomingEmailLink(link, context.l10n);
    if (!mounted) return;
    switch (outcome) {
      case LoginLinkNeedsEmail():
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.emailSignInLinkEnterEmail)),
        );
      case LoginLinkSent(:final identifier):
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.emailSignInLinkSent(identifier)),
            duration: const Duration(seconds: 6),
          ),
        );
      default:
        await _completeSignIn(outcome);
    }
  }

  Future<void> _submitPrimary() async {
    FocusScope.of(context).unfocus();
    final outcome = await vm.submitPrimary(context.l10n);
    if (!mounted) return;
    if (outcome is LoginLinkSent) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.emailSignInLinkSent(outcome.identifier)),
          duration: const Duration(seconds: 6),
        ),
      );
      return;
    }
    await _completeSignIn(outcome);
  }

  /// Applies a successful sign-in: asks about a deactivated account, celebrates
  /// and moves to the citizen home.
  Future<void> _completeSignIn(LoginOutcome outcome) async {
    if (outcome is! LoginSuccess && outcome is! LoginDeactivated) return;

    await vm.clearStaffSession();
    if (!mounted) return;

    if (outcome is LoginDeactivated) {
      vm.stopBusy();
      final choice = await showDeactivatedAccountDialog(
        context: context,
        state: outcome.state,
        authService: vm.authService,
      );
      if (!mounted) return;
      if (choice == DeactivatedAccountChoice.continueDeactivation) {
        await vm.signOut();
        if (!mounted) return;
        final deleteAt = outcome.state.deleteAt;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              deleteAt == null
                  ? 'Your account stays deactivated and will be deleted when '
                        'the 30 days end.'
                  : 'Your account stays deactivated and will be deleted on '
                        '${formatDeletionDate(deleteAt)}.',
            ),
            duration: const Duration(seconds: 6),
          ),
        );
        return;
      }
    }

    vm.startCelebration();
    if (mounted) setState(() => _leaving = true);
    await Future<void>.delayed(const Duration(milliseconds: 520));
    if (!mounted) return;

    final name = outcome is LoginSuccess ? outcome.name : null;
    final email = outcome is LoginSuccess ? outcome.email : null;
    Navigator.of(context).pushAndRemoveUntil(
      NsPageRoute<void>(
        style: NsTransitionStyle.fade,
        builder: (homeContext) => NsEmailVerificationGate(
          onSignOut: () => Navigator.of(homeContext).pushAndRemoveUntil(
            NsPageRoute<void>(
              style: NsTransitionStyle.fade,
              builder: (_) => const LoginScreen(),
            ),
            (route) => false,
          ),
          child: AppLockGate(
            child: HomeScreen(
              initialName: name,
              initialEmail: email,
              showRememberMePrompt: true,
            ),
          ),
        ),
      ),
      (route) => false,
    );
  }

  Future<void> _signInWithGoogle() async {
    FocusScope.of(context).unfocus();
    final outcome = await vm.signInWithGoogle();
    if (!mounted) return;
    await _completeSignIn(outcome);
  }

  Future<void> _signInWithFacebook() async {
    FocusScope.of(context).unfocus();
    final result = await vm.signInWithFacebook(context.l10n);
    if (!mounted) return;
    if (result is! FacebookAccount) return;

    final strings = context.l10n;
    final confirmed = await _showFacebookConfirmationSheet(
      name: result.name.isNotEmpty ? result.name : strings.neighbour,
      email: result.email,
    );
    if (!mounted) return;

    if (confirmed != true) {
      await vm.cancelFacebookSignIn();
      return;
    }

    final outcome = await vm.finishFacebookSignIn();
    if (!mounted) return;
    await _completeSignIn(outcome);
  }

  Future<void> _requestEmailSignInLink() async {
    final outcome = await vm.requestEmailSignInLink(
      context.l10n,
      locale: _languageController.value.code,
    );
    if (!mounted) return;
    if (outcome is LoginLinkSent) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.emailSignInLinkSent(outcome.identifier)),
          duration: const Duration(seconds: 6),
        ),
      );
    }
  }

  Future<void> _sendResetLink() async {
    final identifier = vm.identifierController.text.trim();
    final error = await vm.sendResetLink();
    if (!mounted || error != null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.l10n.passwordResetLinkSent(identifier))),
    );
  }

  Future<void> _closeBrowser() async {
    try {
      await _authChannel.invokeMethod('closeBrowser');
    } catch (_) {}
    try {
      await closeInAppWebView();
    } catch (_) {}
  }

  Future<bool?> _showFacebookConfirmationSheet({
    required String name,
    required String email,
  }) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    return showModalBottomSheet<bool>(
      context: context,
      isDismissible: true,
      enableDrag: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return Container(
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
          child: SafeArea(
            top: false,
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
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: const Color(0xFF1466D8),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.facebook_rounded,
                        color: Colors.white,
                        size: 26,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.continueAs(name),
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: tokens.heading,
                            ),
                          ),
                          Text(
                            email,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                NsPrimaryButton(
                  label: strings.continueAs(name),
                  icon: Icons.check_circle_rounded,
                  onPressed: () {
                    _closeBrowser();
                    Navigator.of(sheetContext).pop(true);
                  },
                ),
                const SizedBox(height: 10),
                NsOutlineButton(
                  label: strings.cancel,
                  onPressed: () {
                    _closeBrowser();
                    Navigator.of(sheetContext).pop(false);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openTryAnotherWaySheet() {
    FocusScope.of(context).unfocus();
    HapticFeedback.selectionClick();
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final identifier = vm.identifierController.text.trim();

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (bottomSheetContext) {
        return Container(
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
          child: SafeArea(
            top: false,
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
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  strings.tryAnotherWay,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: tokens.ink,
                  ),
                ),
                if (identifier.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    strings.chooseSignInMethodFor(identifier),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: tokens.muted,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                _OptionTile(
                  icon: Icons.lock_rounded,
                  title: strings.usePassword,
                  subtitle: strings.passwordMethodSubtitle,
                  selected: !vm.isEmailLinkMode,
                  onTap: () {
                    Navigator.of(bottomSheetContext).pop();
                    vm.usePasswordMode();
                  },
                ),
                const SizedBox(height: 10),
                _OptionTile(
                  icon: Icons.mark_email_read_rounded,
                  title: strings.emailSignInLink,
                  subtitle: strings.emailSignInLinkSubtitle,
                  selected: vm.isEmailLinkMode,
                  onTap: () {
                    Navigator.of(bottomSheetContext).pop();
                    vm.useEmailLinkMode();
                    if (Validators.email(identifier) == null) {
                      _requestEmailSignInLink();
                    }
                  },
                ),
                const SizedBox(height: 10),
                _OptionTile(
                  icon: Icons.g_mobiledata_rounded,
                  title: strings.continueWithGoogle,
                  subtitle: strings.googleSignInSubtitle,
                  selected: false,
                  onTap: () {
                    Navigator.of(bottomSheetContext).pop();
                    _signInWithGoogle();
                  },
                ),
                const SizedBox(height: 10),
                _OptionTile(
                  icon: Icons.facebook_rounded,
                  title: strings.continueWithFacebook,
                  subtitle: strings.facebookSignInSubtitle,
                  selected: false,
                  onTap: () {
                    Navigator.of(bottomSheetContext).pop();
                    _signInWithFacebook();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openSignUp() {
    Navigator.of(context)
        .push(NsPageRoute<void>(builder: (_) => const SignUpScreen()));
  }

  void _openForgotPassword() {
    Navigator.of(context)
        .push(NsPageRoute<void>(builder: (_) => const ForgotPasswordScreen()));
  }

  void _openStaffSignIn() {
    Navigator.of(context)
        .push(NsPageRoute<void>(builder: (_) => const StaffLoginScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<LoginViewModel>();
    return Stack(
      children: [
        NsSplitHeroScaffold(
          topBar: NsEntrance(
            offset: const Offset(0, -10),
            scale: 1,
            child: _buildTopBar(vm),
          ),
          hero: NsEntrance(
            delay: const Duration(milliseconds: 80),
            offset: const Offset(0, 12),
            child: _buildHero(vm),
          ),
          sheetChild: _buildSheetContent(vm),
        ),
        if (vm.celebrating)
          Positioned.fill(child: NsConfetti(onCompleted: vm.stopCelebration)),
        Positioned.fill(
          child: NsProcessSplash(
            visible: vm.isBusy || _leaving,
            title: context.l10n.processSigningIn,
            subtitle: context.l10n.welcomeBack,
          ),
        ),
      ],
    );
  }

  Widget _buildTopBar(LoginViewModel vm) {
    final tokens = NsColors.of(context);
    return Row(
      children: [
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
        NsAuthPreferencePills(
          themeController: _themeController,
          languageController: _languageController,
        ),
      ],
    );
  }

  /// Locked height for the spoken bubble, tall enough for three lines.
  static const double _bubbleHeight = 100;

  Widget _buildHero(LoginViewModel vm) {
    final strings = context.l10n;
    final msg = vm.messageFor(strings);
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
          // Fixed box: the bubble keeps the same footprint whatever the
          // message says, so a longer line never shifts the hero.
          Expanded(
            child: SizedBox(
              height: _bubbleHeight,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                switchInCurve: Curves.easeOutBack,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale: Tween<double>(
                      begin: 0.94,
                      end: 1,
                    ).animate(animation),
                    alignment: Alignment.centerRight,
                    child: child,
                  ),
                ),
                child: NsSpeechBubble(
                  key: ValueKey<String>('$msg|${tone.name}'),
                  messages: [msg],
                  speaker: 'Sathi',
                  tailOnRight: true,
                  tone: tone,
                  maxLines: 3,
                  typewriter: true,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          NsFloatingMascot(
            size: 88,
            mood: vm.mood,
            look: vm.look,
            wave: vm.celebrating,
            focused: vm.identifierFocused || vm.passwordFocused,
          ),
        ],
      ),
    );
  }

  Widget _buildSheetContent(LoginViewModel vm) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NsEntrance(
          delay: const Duration(milliseconds: 90),
          offset: const Offset(0, 10),
          child: Text(
            strings.welcomeBack,
            style: TextStyle(
              fontSize: 30,
              height: 1.15,
              fontWeight: FontWeight.w700,
              color: tokens.heading,
              letterSpacing: -0.4,
            ),
          ),
        ),
        const SizedBox(height: 16),
        NsEntrance(
          delay: const Duration(milliseconds: 150),
          offset: const Offset(0, 14),
          child: NsShake(
            controller: vm.shakeController,
            child: AutofillGroup(
              child: Form(
                key: vm.formKey,
                child: AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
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
                        if (vm.showError && vm.errorMessage != null) ...[
                          if (vm.isNotFoundErrorFor(strings))
                            _buildNotFoundBanner(vm)
                          else if (vm.showCredentialHelpFor(strings))
                            _buildCredentialHelp(vm)
                          else
                            _buildInlineErrorBanner(vm),
                          const SizedBox(height: 14),
                        ],
                        NsTextField(
                          controller: vm.identifierController,
                          label: strings.emailOrPhone,
                          hint: strings.emailOrPhoneHint,
                          icon: vm.kind == IdentifierKind.phone
                              ? Icons.phone_iphone_rounded
                              : Icons.alternate_email_rounded,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: vm.isEmailLinkMode
                              ? TextInputAction.done
                              : TextInputAction.next,
                          validator: Validators.identifier,
                          autocorrect: false,
                          autofillHints: const [AutofillHints.username],
                          onChanged: vm.onIdentifierChanged,
                          onFieldSubmitted: (_) {
                            if (vm.isEmailLinkMode) {
                              _submitPrimary();
                            } else {
                              vm.passwordFocusNode.requestFocus();
                            }
                          },
                          onFocusChange: vm.setIdentifierFocused,
                          labelTrailing: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 160),
                            child: vm.kind == IdentifierKind.email
                                ? NsChip(
                                    key: const ValueKey('email'),
                                    label: strings.email,
                                    icon: Icons.mail_rounded,
                                    compact: true,
                                  )
                                : vm.kind == IdentifierKind.phone
                                ? NsChip(
                                    key: const ValueKey('phone'),
                                    label: strings.phone,
                                    icon: Icons.smartphone_rounded,
                                    tone: NsChipTone.sky,
                                    compact: true,
                                  )
                                : const SizedBox.shrink(key: ValueKey('empty')),
                          ),
                        ),
                        if (!vm.isEmailLinkMode) ...[
                          const SizedBox(height: 14),
                          NsTextField(
                            controller: vm.passwordController,
                            focusNode: vm.passwordFocusNode,
                            label: strings.password,
                            hint: strings.passwordHint,
                            icon: Icons.lock_rounded,
                            obscureText: true,
                            textInputAction: TextInputAction.done,
                            validator: Validators.loginPassword,
                            autofillHints: const [AutofillHints.password],
                            onFieldSubmitted: (_) => _submitPrimary(),
                            onChanged: (_) => vm.clearError(),
                            onFocusChange: vm.setPasswordFocused,
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            children: [
                              _AuthLink(
                                label: strings.emailLinkAction,
                                onPressed: _openTryAnotherWaySheet,
                              ),
                              _AuthLink(
                                label: strings.forgotPassword,
                                onPressed: _openForgotPassword,
                              ),
                            ],
                          ),
                        ] else ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: tokens.background,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: tokens.border),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.mark_email_read_rounded,
                                  size: 18,
                                  color: tokens.accentText,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    vm.pendingEmailLink != null
                                        ? strings.emailSignInLinkEnterEmail
                                        : strings.emailSignInLinkSubtitle,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      height: 1.35,
                                      fontWeight: FontWeight.w700,
                                      color: tokens.ink,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 4),
                          Align(
                            alignment: Alignment.centerRight,
                            child: _AuthLink(
                              label: strings.usePassword,
                              onPressed: vm.usePasswordMode,
                            ),
                          ),
                        ],
                        const SizedBox(height: 18),
                        NsPrimaryButton(
                          label: vm.isEmailLinkMode
                              ? strings.emailSignInLink
                              : strings.signIn,
                          isLoading: vm.isLoading,
                          onPressed: _submitPrimary,
                          icon: vm.isEmailLinkMode
                              ? Icons.mark_email_read_rounded
                              : Icons.arrow_forward_rounded,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 22),
        NsAuthDivider(label: strings.orContinueWith),
        const SizedBox(height: 12),
        NsEntrance(
          delay: const Duration(milliseconds: 210),
          offset: const Offset(0, 14),
          child: NsSocialAuthRow(
            onGooglePressed: _signInWithGoogle,
            onFacebookPressed: _signInWithFacebook,
            googleLoading: vm.googleLoading,
            facebookLoading: vm.facebookLoading,
          ),
        ),
        const SizedBox(height: 18),
        NsEntrance(
          delay: const Duration(milliseconds: 270),
          offset: const Offset(0, 14),
          child: _buildFooter(),
        ),
      ],
    );
  }

  Widget _buildInlineErrorBanner(LoginViewModel vm) {
    final tokens = NsColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.errorBorder.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tokens.errorBorder.withValues(alpha: 0.25)),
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
              vm.errorMessage ?? '',
              style: TextStyle(
                fontSize: 13,
                height: 1.35,
                fontWeight: FontWeight.w500,
                color: tokens.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNotFoundBanner(LoginViewModel vm) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: tokens.errorBorder.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tokens.errorBorder.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 17, color: tokens.errorBorder),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              vm.errorMessage ?? strings.noAccountFoundBanner,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: tokens.ink,
              ),
            ),
          ),
          TextButton(
            onPressed: _openSignUp,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              strings.signUp,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: tokens.accentText,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCredentialHelp(LoginViewModel vm) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: tokens.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 16,
                color: tokens.accentText,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  vm.errorMessage ?? strings.credentialHelp,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.32,
                    fontWeight: FontWeight.w700,
                    color: tokens.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: [
              _AuthLink(
                label: strings.sendResetLink,
                onPressed: vm.isLoading ? null : _sendResetLink,
              ),
              _AuthLink(
                label: strings.emailLinkAction,
                onPressed: vm.isLoading ? null : _requestEmailSignInLink,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFooter() {
    final tokens = NsColors.of(context);
    final strings = context.l10n;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              strings.newToNagarSathi,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w400,
                color: tokens.muted,
              ),
            ),
            TextButton(
              onPressed: _openSignUp,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                strings.signUp,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: tokens.accentText,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Center(
          child: InkWell(
            key: const Key('staff-portal-pill'),
            onTap: _openStaffSignIn,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                runSpacing: 2,
                children: [
                  Icon(Icons.badge_outlined, size: 15, color: tokens.muted),
                  Text(
                    strings.areYouStaff,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      color: tokens.muted,
                    ),
                  ),
                  Text(
                    strings.staffPortal,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: tokens.accentText,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: tokens.accentText,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AuthLink extends StatelessWidget {
  const _AuthLink({required this.label, this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        minimumSize: const Size(0, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: tokens.accentText,
        disabledForegroundColor: tokens.muted,
        textStyle: const TextStyle(
          fontFamily: 'Nunito',
          fontSize: 13.5,
          height: 1.2,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
      ),
      child: Text(label),
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: tokens.background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? tokens.accentText : tokens.border,
            width: 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: selected ? tokens.mint : tokens.surface,
                shape: BoxShape.circle,
                border: Border.all(color: tokens.border, width: 1),
              ),
              child: Icon(icon, size: 19, color: tokens.accentText),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: tokens.ink,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      color: tokens.muted,
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              Icon(
                Icons.check_circle_rounded,
                color: tokens.accentText,
                size: 22,
              ),
          ],
        ),
      ),
    );
  }
}
