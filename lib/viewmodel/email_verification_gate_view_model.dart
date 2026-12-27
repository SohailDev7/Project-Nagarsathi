import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../repo/account_switcher_service.dart';
import '../repo/auth_service.dart';

/// Owns the email-verification checkpoint: deciding whether the signed-in
/// account needs verification, sending and resending 6-digit codes, and
/// stamping `emailVerified` on the Firebase account.
///
/// The view only renders the state and shows the snackbars.
class EmailVerificationGateViewModel extends ChangeNotifier {
  EmailVerificationGateViewModel({this.authService = const AuthService()});

  final AuthService authService;

  final codeController = TextEditingController();

  bool _verified = true;
  String? _email;
  bool _codeSent = false;
  bool _sending = false;
  bool _verifying = false;
  int _seconds = 0;
  Timer? _timer;
  String? _error;
  bool _disposed = false;

  bool get verified => _verified;
  String? get email => _email;
  bool get codeSent => _codeSent;
  bool get sending => _sending;
  bool get verifying => _verifying;
  int get seconds => _seconds;
  String? get error => _error;

  /// Reads the current Firebase user once the gate starts.
  void start() {
    User? user;
    try {
      user = AuthService.isConfigured
          ? FirebaseAuth.instance.currentUser
          : null;
    } catch (_) {
      user = null;
    }
    _email = user?.email;
    _verified = user == null || !_needsVerification(user);
    _notify();
  }

  static bool _needsVerification(User user) {
    final email = user.email;
    if (email == null || email.isEmpty) return false;
    final providers = user.providerData.map((item) => item.providerId).toSet();
    if (providers.contains('google.com') ||
        providers.contains('facebook.com')) {
      return false;
    }
    return !user.emailVerified;
  }

  /// Sends a new code. Returns the snackbar message on success, or null when
  /// the error field was filled instead.
  Future<String?> sendCode(AppStrings strings) async {
    final email = _email;
    if (email == null || _sending || _seconds > 0) return null;

    _sending = true;
    _error = null;
    _notify();
    try {
      await authService.requestEmailOtp(email);
      if (_disposed) return null;
      _sending = false;
      _codeSent = true;
      _notify();
      _startCountdown();
      return strings.verificationCodeSent(email);
    } on AuthFailure catch (error) {
      if (_disposed) return null;
      _sending = false;
      _error = error.message;
      _notify();
      return null;
    } catch (_) {
      if (_disposed) return null;
      _sending = false;
      _error = strings.sendCodeFailure;
      _notify();
      return null;
    }
  }

  /// Verifies the typed code. Returns the snackbar message on success, or null
  /// when the error field was filled instead.
  Future<String?> verify(AppStrings strings) async {
    final email = _email;
    final code = codeController.text.trim();
    if (email == null || _verifying) return null;

    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      _error = strings.enterCode;
      _notify();
      return null;
    }

    _verifying = true;
    _error = null;
    _notify();
    try {
      await authService.verifyEmailOtp(email: email, otp: code);
      final verified = await authService.markEmailVerified();
      if (_disposed) return null;
      if (!verified) {
        _verifying = false;
        _error = 'We could not verify this email. Try again.';
        _notify();
        return null;
      }
      _verifying = false;
      _verified = true;
      _notify();
      return strings.verifyEmailDone;
    } on AuthFailure catch (error) {
      if (_disposed) return null;
      _verifying = false;
      _error = error.message;
      _notify();
      return null;
    } catch (_) {
      if (_disposed) return null;
      _verifying = false;
      _error = 'We could not verify this email. Try again.';
      _notify();
      return null;
    }
  }

  Future<void> signOut() async {
    await AccountSwitcherService.instance.clearAll();
    await authService.signOut();
  }

  void _startCountdown() {
    _timer?.cancel();
    _seconds = 60;
    _notify();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_disposed) {
        timer.cancel();
        return;
      }
      _seconds--;
      _notify();
      if (_seconds <= 0) timer.cancel();
    });
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    codeController.dispose();
    super.dispose();
  }
}
