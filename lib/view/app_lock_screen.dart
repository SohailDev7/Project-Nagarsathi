import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../viewmodel/app_lock_view_model.dart';
import '../repo/biometric_service.dart';
import '../repo/session_service.dart';
import '../constants/app_theme.dart';
import '../widgets/ns_ios_alert.dart';
import '../widgets/ns_route.dart';
import 'login_screen.dart';
import 'staff_login_screen.dart';

/// Security checkpoint shown before a remembered session is opened.
///
/// The session itself already lives on the device through Firebase Auth. This
/// screen makes sure the person holding the phone is the person who owns that
/// session by asking for a fingerprint, face scan, or the phone's screen lock
/// PIN. It is only used when Remember me and App Lock are both on.
class AppLockScreen extends StatelessWidget {
  const AppLockScreen({
    super.key,
    required this.target,
    this.isStaff = false,
    this.resumeMode = false,
    this.autoPrompt = true,
    this.biometricService,
    this.sessionService = const SessionService(),
  });

  /// The screen to open after a successful unlock.
  final WidgetBuilder target;

  /// Staff and admin sessions return to the staff sign-in flow when signed out.
  final bool isStaff;

  /// When true the lock was pushed over a running session and simply pops on
  /// success instead of replacing itself with [target].
  final bool resumeMode;

  /// Starts the system prompt automatically once the screen is visible.
  final bool autoPrompt;

  final BiometricService? biometricService;
  final SessionService sessionService;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<AppLockViewModel>(
      create: (_) => AppLockViewModel(
        isStaff: isStaff,
        biometricService: biometricService,
        sessionService: sessionService,
      ),
      child: _AppLockView(
        target: target,
        isStaff: isStaff,
        resumeMode: resumeMode,
        autoPrompt: autoPrompt,
      ),
    );
  }
}

class _AppLockView extends StatefulWidget {
  const _AppLockView({
    required this.target,
    required this.isStaff,
    required this.resumeMode,
    required this.autoPrompt,
  });

  final WidgetBuilder target;
  final bool isStaff;
  final bool resumeMode;
  final bool autoPrompt;

  @override
  State<_AppLockView> createState() => _AppLockViewState();
}

class _AppLockViewState extends State<_AppLockView>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _prepare());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final vm = context.read<AppLockViewModel>();
    // Re-check device lock status if the user went to phone Settings to add a
    // fingerprint, face scan, or PIN and came back.
    if (state == AppLifecycleState.resumed &&
        !vm.checking &&
        !vm.authenticating &&
        !vm.signingOut &&
        !vm.supported) {
      vm.refreshAvailability();
    }
  }

  Future<void> _prepare() async {
    final vm = context.read<AppLockViewModel>();
    await vm.prepare();
    if (!mounted) return;

    if (widget.autoPrompt && vm.supported) {
      await Future<void>.delayed(const Duration(milliseconds: 320));
      if (mounted) await _unlock(vm);
    }
  }

  Future<void> _unlock(AppLockViewModel vm) async {
    if (!vm.supported) return;
    HapticFeedback.selectionClick();

    final unlocked = await vm.unlock();
    if (!mounted || !unlocked) return;

    HapticFeedback.mediumImpact();
    if (widget.resumeMode && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).pushReplacement(
        NsPageRoute<void>(
          style: NsTransitionStyle.fade,
          builder: widget.target,
        ),
      );
    }
  }

  Future<void> _confirmSignOut(AppLockViewModel vm) async {
    if (vm.signingOut) return;
    final confirmed = await showNsIosAlert(
      context: context,
      title: 'Sign out instead?',
      message: widget.isStaff
          ? 'The saved staff session will be removed from this phone. You can '
                'sign in again with your staff credentials.'
          : 'The saved session will be removed from this phone. You can sign '
                'in again with your password, Google, or Facebook.',
      cancelLabel: 'Stay locked',
      confirmLabel: 'Sign out',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;

    final navigator = Navigator.of(context);
    await vm.signOut();
    if (!mounted) return;
    navigator.pushAndRemoveUntil(
      NsPageRoute<void>(
        style: NsTransitionStyle.fade,
        builder: (_) =>
            widget.isStaff ? const StaffLoginScreen() : const LoginScreen(),
      ),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final vm = context.watch<AppLockViewModel>();
    final availability = vm.availability;
    final supported = vm.supported;
    final methodSummary = supported
        ? availability!.methodSummary.toLowerCase()
        : null;

    return PopScope(
      // Never allow hardware/gesture back to dismiss the lock over an active
      // session; the user must either unlock or explicitly sign out.
      canPop: false,
      child: Scaffold(
        backgroundColor: tokens.background,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: _LockGlyph(
                        icon: supported
                            ? _iconFor(availability!)
                            : Icons.lock_rounded,
                      ),
                    ),
                    const SizedBox(height: 26),
                    Text(
                      widget.resumeMode
                          ? 'Welcome back'
                          : widget.isStaff
                          ? 'Staff workspace locked'
                          : 'NagarSathi is locked',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 28,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.6,
                        color: tokens.heading,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _description(methodSummary),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.42,
                        fontWeight: FontWeight.w400,
                        color: tokens.muted,
                      ),
                    ),
                    if (supported && availability != null) ...[
                      const SizedBox(height: 18),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 6,
                        runSpacing: 6,
                        children: _methodChips(availability),
                      ),
                    ],
                    if (vm.message != null) ...[
                      const SizedBox(height: 16),
                      Text(
                        vm.message!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.35,
                          fontWeight: FontWeight.w500,
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                    const SizedBox(height: 28),
                    _CapsuleButton(
                      label: vm.checking
                          ? 'Checking this device…'
                          : supported
                          ? vm.authenticating
                                ? 'Waiting for your device…'
                                : availability!.actionLabel
                          : 'Sign in with password',
                      loading: vm.checking || vm.authenticating,
                      onPressed: vm.checking || vm.signingOut
                          ? null
                          : supported
                          ? () => _unlock(vm)
                          : () => _confirmSignOut(vm),
                    ),
                    if (supported) ...[
                      const SizedBox(height: 6),
                      Center(
                        child: TextButton(
                          onPressed: vm.signingOut
                              ? null
                              : () => _confirmSignOut(vm),
                          style: TextButton.styleFrom(
                            foregroundColor: Theme.of(
                              context,
                            ).colorScheme.primary,
                            minimumSize: const Size(0, 40),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Text(
                            'Not you? Sign out',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.lock_outline_rounded,
                          size: 13,
                          color: tokens.muted,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            'Your face, fingerprint, and PIN stay on your '
                            'phone.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11.5,
                              height: 1.35,
                              fontWeight: FontWeight.w400,
                              color: tokens.muted,
                            ),
                          ),
                        ),
                      ],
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

  String _description(String? methods) {
    final intro = widget.resumeMode
        ? 'You were away for a moment, so the app locked itself.'
        : 'Remember me is on for this device.';
    if (methods == null) {
      return '$intro Set up a fingerprint, face scan, or screen lock PIN in '
          'your phone settings, then try again.';
    }
    return '$intro Confirm it is you with $methods to open your saved '
        'session.';
  }

  List<Widget> _methodChips(BiometricAvailability availability) {
    return <Widget>[
      if (availability.hasFace)
        const _MethodChip(label: 'FACE UNLOCK'),
      if (availability.hasFingerprint)
        const _MethodChip(label: 'FINGERPRINT'),
      if (availability.hasIris) const _MethodChip(label: 'IRIS UNLOCK'),
      if (availability.hasGenericBiometric)
        const _MethodChip(label: 'BIOMETRIC'),
      if (availability.deviceSupported)
        const _MethodChip(label: 'SCREEN LOCK PIN'),
    ];
  }

  static IconData _iconFor(BiometricAvailability availability) {
    if (availability.hasFace) return Icons.face_rounded;
    if (availability.hasFingerprint) return Icons.fingerprint_rounded;
    if (availability.hasIris) return Icons.remove_red_eye_rounded;
    if (availability.hasGenericBiometric) return Icons.security_rounded;
    return Icons.pin_rounded;
  }
}

class _LockGlyph extends StatelessWidget {
  const _LockGlyph({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Container(
      width: 84,
      height: 84,
      decoration: BoxDecoration(color: tokens.mint, shape: BoxShape.circle),
      child: Icon(icon, size: 36, color: tokens.accentText),
    );
  }
}

class _MethodChip extends StatelessWidget {
  const _MethodChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: tokens.surfaceSoft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          height: 1.2,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
          color: tokens.muted,
        ),
      ),
    );
  }
}

/// The one wide action of the lock screen, in the style of an iOS lock button.
class _CapsuleButton extends StatelessWidget {
  const _CapsuleButton({
    required this.label,
    required this.onPressed,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return SizedBox(
      height: 50,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          disabledBackgroundColor: scheme.primary.withValues(alpha: 0.45),
          disabledForegroundColor: scheme.onPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        child: loading
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: scheme.onPrimary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      label,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              )
            : Text(
                label,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
      ),
    );
  }
}
