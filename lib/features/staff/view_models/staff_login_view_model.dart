import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../l10n/app_strings.dart';
import '../../../services/auth_service.dart';
import '../../../services/staff_auth_service.dart';
import '../../../utils/validators.dart';

/// Which half of the phone sign-in the command card shows.
enum StaffLoginStep { phone, code }

/// Result of a staff sign-in attempt.
sealed class StaffSignInResult {
  const StaffSignInResult();
}

class StaffSignInSuccess extends StaffSignInResult {
  const StaffSignInSuccess(this.session);
  final StaffSession session;
}

class StaffSignInInvalid extends StaffSignInResult {
  const StaffSignInInvalid();
}

class StaffSignInFailure extends StaffSignInResult {
  const StaffSignInFailure(this.message);
  final String message;
}

/// Result of sending a phone code.
sealed class StaffCodeResult {
  const StaffCodeResult();
}

class StaffCodeSent extends StaffCodeResult {
  const StaffCodeSent(this.autoVerify);
  final bool autoVerify;
}

class StaffCodeFailure extends StaffCodeResult {
  const StaffCodeFailure(this.message);
  final String message;
}

/// Result of asking for a password reset email.
sealed class StaffResetResult {
  const StaffResetResult();
}

class StaffResetSent extends StaffResetResult {
  const StaffResetSent(this.email);
  final String email;
}

class StaffResetNeedsEmail extends StaffResetResult {
  const StaffResetNeedsEmail();
}

class StaffResetFailure extends StaffResetResult {
  const StaffResetFailure(this.message);
  final String message;
}

/// Owns the staff sign-in: identifier detection, email/password, SMS code and
/// the resend clock.
class StaffLoginViewModel extends ChangeNotifier {
  static const resendCooldownSeconds = 45;

  final StaffAuthService _staffAuth = const StaffAuthService();

  final TextEditingController identifierController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();
  final TextEditingController otpController = TextEditingController();

  StaffLoginStep _step = StaffLoginStep.phone;
  IdentifierKind _kind = IdentifierKind.empty;
  StaffPhoneChallenge? _challenge;
  bool _isLoading = false;
  bool _celebrating = false;
  bool _showError = false;
  String? _errorMessage;
  Timer? _resendTimer;
  int _resendRemaining = 0;
  bool _disposed = false;

  StaffLoginStep get step => _step;
  IdentifierKind get kind => _kind;
  StaffPhoneChallenge? get challenge => _challenge;
  bool get isLoading => _isLoading;
  bool get celebrating => _celebrating;
  bool get showError => _showError;
  String? get errorMessage => _errorMessage;
  int get resendRemaining => _resendRemaining;

  bool get isPhoneFlow => _kind == IdentifierKind.phone;

  void _startResendCooldown() {
    _resendTimer?.cancel();
    _resendRemaining = resendCooldownSeconds;
    notifyListeners();
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_disposed) {
        timer.cancel();
        return;
      }
      if (_resendRemaining <= 1) {
        timer.cancel();
        _resendRemaining = 0;
      } else {
        _resendRemaining -= 1;
      }
      notifyListeners();
    });
  }

  void clearError() {
    if (!_showError && _errorMessage == null) return;
    _showError = false;
    _errorMessage = null;
    notifyListeners();
  }

  void failValidation() {
    _isLoading = false;
    _showError = true;
    _errorMessage = null;
    notifyListeners();
  }

  void fail(String message) {
    _isLoading = false;
    _showError = true;
    _errorMessage = message;
    notifyListeners();
  }

  void setCelebrating(bool value) {
    _celebrating = value;
    notifyListeners();
  }

  /// The single identifier box detects an email (password sign-in) or a phone
  /// number (SMS code sign-in) as it is typed, so no method tab is needed.
  void onIdentifierChanged(String value) {
    final kind = Validators.identifierKind(value);
    if (kind == _kind && !_showError) return;
    _kind = kind;
    _showError = false;
    _errorMessage = null;
    if (kind != IdentifierKind.phone && _step == StaffLoginStep.code) {
      _resendTimer?.cancel();
      _step = StaffLoginStep.phone;
      _challenge = null;
      otpController.clear();
      _resendRemaining = 0;
    }
    notifyListeners();
  }

  Future<StaffSignInResult> signInWithEmail() async {
    if (_isLoading) return const StaffSignInInvalid();
    final email = identifierController.text.trim();
    if (Validators.identifierKind(email) != IdentifierKind.email) {
      return const StaffSignInInvalid();
    }

    _isLoading = true;
    _showError = false;
    _errorMessage = null;
    notifyListeners();
    try {
      final session = await _staffAuth.signInWithEmail(
        email: email,
        password: passwordController.text,
      );
      _isLoading = false;
      _notify();
      return StaffSignInSuccess(session);
    } on AuthFailure catch (error) {
      fail(error.message);
      return StaffSignInFailure(error.message);
    }
  }

  /// Emails a reset link to the address typed above.
  Future<StaffResetResult> sendPasswordReset(AppStrings strings) async {
    if (_isLoading) return const StaffResetNeedsEmail();
    final email = identifierController.text.trim();
    if (Validators.email(email, strings: strings) != null) {
      return const StaffResetNeedsEmail();
    }

    _isLoading = true;
    _showError = false;
    notifyListeners();
    try {
      await _staffAuth.sendPasswordReset(email);
      _isLoading = false;
      _notify();
      return StaffResetSent(email);
    } on AuthFailure catch (error) {
      fail(error.message);
      return StaffResetFailure(error.message);
    }
  }

  Future<StaffCodeResult> sendCode({bool resending = false}) async {
    if (_isLoading) return const StaffCodeFailure('');
    _isLoading = true;
    _showError = false;
    _errorMessage = null;
    notifyListeners();

    try {
      final challenge = await _staffAuth.sendPhoneCode(
        identifierController.text,
        previous: resending ? _challenge : null,
      );
      _startResendCooldown();
      _challenge = challenge;
      _step = StaffLoginStep.code;
      _isLoading = false;
      notifyListeners();
      return StaffCodeSent(challenge.autoCredential != null);
    } on AuthFailure catch (error) {
      fail(error.message);
      return StaffCodeFailure(error.message);
    }
  }

  Future<StaffSignInResult> verifyCode({
    bool autoVerified = false,
    required AppStrings strings,
  }) async {
    if (_isLoading) return const StaffSignInInvalid();
    final challenge = _challenge;
    if (challenge == null) return const StaffSignInInvalid();

    if (!autoVerified) {
      final otpError = Validators.otp(otpController.text, strings: strings);
      if (otpError != null) {
        fail(otpError);
        return StaffSignInFailure(otpError);
      }
    }

    _isLoading = true;
    _showError = false;
    _errorMessage = null;
    notifyListeners();
    try {
      final session = await _staffAuth.verifyPhoneOtp(
        challenge: challenge,
        code: otpController.text.trim(),
      );
      _isLoading = false;
      _notify();
      return StaffSignInSuccess(session);
    } on AuthFailure catch (error) {
      fail(error.message);
      return StaffSignInFailure(error.message);
    }
  }

  void changeNumber() {
    _resendTimer?.cancel();
    _step = StaffLoginStep.phone;
    _challenge = null;
    otpController.clear();
    _resendRemaining = 0;
    _showError = false;
    _errorMessage = null;
    notifyListeners();
  }

  /// Sets the permanent password for a temporary one. Returns an error message,
  /// or null on success.
  Future<String?> updateStaffPassword(String password) async {
    try {
      await _staffAuth.updateStaffPassword(password);
      return null;
    } on AuthFailure catch (error) {
      return error.message;
    } catch (_) {
      return 'Failed to update password. Please try again.';
    }
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _resendTimer?.cancel();
    identifierController.dispose();
    passwordController.dispose();
    otpController.dispose();
    super.dispose();
  }
}
