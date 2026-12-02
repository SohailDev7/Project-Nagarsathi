import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../services/auth_service.dart';

/// Owns the destructive profile-deletion flow: the verification method, the
/// SMS challenge and its resend clock, and the deletion call itself.
class DeleteProfileViewModel extends ChangeNotifier {
  DeleteProfileViewModel({this.authService = const AuthService()}) {
    try {
      _method = authService.deletionMethod;
      if (_method == CitizenDeletionMethod.sms) {
        _phone = authService.deletionPhoneNumber;
      }
    } on AuthFailure catch (error) {
      _error = error.message;
    }
  }

  final AuthService authService;

  final TextEditingController passwordController = TextEditingController();
  final TextEditingController codeController = TextEditingController();

  CitizenDeletionMethod? _method;
  CitizenDeletionSmsChallenge? _smsChallenge;
  CitizenDeletionResult? _result;
  String? _phone;
  String? _error;
  bool _confirmed = false;
  bool _isLoading = false;
  int _resendSeconds = 0;
  Timer? _resendTimer;
  bool _disposed = false;

  CitizenDeletionMethod? get method => _method;
  CitizenDeletionSmsChallenge? get smsChallenge => _smsChallenge;
  CitizenDeletionResult? get result => _result;
  String? get phone => _phone;
  String? get error => _error;
  bool get confirmed => _confirmed;
  bool get isLoading => _isLoading;
  int get resendSeconds => _resendSeconds;

  void setConfirmed(bool value) {
    _confirmed = value;
    notifyListeners();
  }

  Future<void> sendSms() async {
    if (_isLoading || _resendSeconds > 0) return;
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final challenge = await authService.requestDeletionSmsCode(
        previous: _smsChallenge,
      );
      if (_disposed) return;
      codeController.clear();
      _smsChallenge = challenge;
      _resendSeconds = 60;
      _resendTimer?.cancel();
      _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (_disposed) {
          timer.cancel();
          return;
        }
        _resendSeconds--;
        notifyListeners();
        if (_resendSeconds == 0) timer.cancel();
      });
    } on AuthFailure catch (error) {
      _error = error.message;
    } catch (_) {
      _error = 'We could not send the code. Please try again.';
    } finally {
      _isLoading = false;
      _notify();
    }
  }

  /// Confirms deletion. The view has already checked the form and the
  /// permanent-deletion checkbox.
  Future<void> deleteProfile() async {
    if (_isLoading || _method == null) return;
    if (!_confirmed) {
      _error = 'Confirm that you understand deletion is permanent.';
      notifyListeners();
      return;
    }
    if (_method == CitizenDeletionMethod.sms && _smsChallenge == null) {
      _error = 'Request an SMS verification code first.';
      notifyListeners();
      return;
    }

    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      final result = await authService.deleteCitizenProfile(
        password: passwordController.text,
        smsChallenge: _smsChallenge,
        smsCode: codeController.text,
      );
      if (_disposed) return;
      passwordController.clear();
      codeController.clear();
      TextInput.finishAutofillContext(shouldSave: false);
      _result = result;
    } on AuthFailure catch (error) {
      _error = error.message;
    } catch (_) {
      _error = 'We could not confirm deletion. Please try again.';
    } finally {
      _isLoading = false;
      _notify();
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
    passwordController.dispose();
    codeController.dispose();
    super.dispose();
  }
}
