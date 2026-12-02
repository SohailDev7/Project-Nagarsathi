import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_strings.dart';
import '../../../services/auth_service.dart';
import '../../../utils/validators.dart';
import '../../../widgets/ns_mascot.dart';
import '../../../widgets/ns_shake.dart';

/// What should happen after a sign-up action.
enum SignUpOutcome {
  /// Nothing beyond the state change already applied.
  none,

  /// The email code was requested; step two is showing.
  codeSent,

  /// The account exists and the citizen may enter the app.
  created,

  /// The Google picker was closed without signing in.
  cancelled,
}

/// ViewModel for the two-step citizen sign-up flow.
class SignUpViewModel extends ChangeNotifier {
  SignUpViewModel({this.authService = const AuthService()});

  final AuthService authService;

  static const totalSteps = 2;
  static const lastStep = 1;
  static const resendCooldownSeconds = 45;

  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  final confirmController = TextEditingController();
  final otpController = TextEditingController();
  final shakeController = NsShakeController();

  final formKeys = List<GlobalKey<FormState>>.generate(
    totalSteps,
    (_) => GlobalKey<FormState>(),
  );

  int step = 0;
  int direction = 1;
  bool acceptedTerms = false;
  bool isLoading = false;
  bool googleLoading = false;
  bool celebrating = false;
  bool showError = false;
  bool fieldFocused = false;
  String? errorMessage;

  Timer? _resendTimer;
  int resendRemaining = 0;

  NsMascotMood get mood {
    if (celebrating) return NsMascotMood.celebrate;
    if (showError) return NsMascotMood.sad;
    if (fieldFocused) return NsMascotMood.curious;
    return NsMascotMood.happy;
  }

  (String, String) copy(AppStrings s) => switch (step) {
    0 => (s.createAccount, s.mascotStepYourDetails),
    _ => (s.verificationCode, s.mascotStepVerify),
  };

  String stepMessage(AppStrings s) {
    if (celebrating) return s.mascotAllSet;
    if (showError) return errorMessage ?? s.mascotTryAgain;
    if (googleLoading) return s.mascotGoogleLoading;
    if (isLoading) return s.mascotCreatingAccount;
    return copy(s).$2;
  }

  void triggerError([String? message]) {
    HapticFeedback.mediumImpact();
    shakeController.shake();
    isLoading = false;
    showError = true;
    if (message != null) errorMessage = message;
    notifyListeners();
  }

  Future<SignUpOutcome> next(AppStrings s) async {
    if (step == lastStep) return createAccount(s);
    if (!(formKeys[0].currentState?.validate() ?? false)) {
      triggerError();
      return SignUpOutcome.none;
    }
    if (!acceptedTerms) {
      triggerError(s.acceptTermsNotice);
      return SignUpOutcome.none;
    }
    HapticFeedback.selectionClick();
    return requestOtp();
  }

  /// Moves back a step. Returns true when the view should leave the screen.
  bool back() {
    if (step == 0) return true;
    direction = -1;
    step -= 1;
    showError = false;
    errorMessage = null;
    fieldFocused = false;
    notifyListeners();
    return false;
  }

  Future<SignUpOutcome> requestOtp() async {
    if (isLoading) return SignUpOutcome.none;
    isLoading = true;
    showError = false;
    errorMessage = null;
    notifyListeners();
    try {
      await authService.requestEmailOtp(emailController.text);
    } on AuthFailure catch (error) {
      triggerError(error.message);
      return SignUpOutcome.none;
    }

    _startResendCooldown();
    isLoading = false;
    direction = 1;
    step = lastStep;
    notifyListeners();
    return SignUpOutcome.codeSent;
  }

  Future<SignUpOutcome> createAccount(AppStrings s) async {
    final otpErr = Validators.otp(otpController.text, strings: s);
    if (otpErr != null) {
      triggerError(otpErr);
      return SignUpOutcome.none;
    }

    TextInput.finishAutofillContext();
    isLoading = true;
    showError = false;
    errorMessage = null;
    notifyListeners();

    try {
      await authService.verifyEmailOtp(
        email: emailController.text,
        otp: otpController.text,
      );
      await authService.createCitizenAccount(
        email: emailController.text,
        password: passwordController.text,
      );
    } on AuthFailure catch (error) {
      triggerError(error.message);
      return SignUpOutcome.none;
    }

    return SignUpOutcome.created;
  }

  Future<SignUpOutcome> signUpWithGoogle() async {
    if (isLoading || googleLoading) return SignUpOutcome.none;
    HapticFeedback.selectionClick();
    googleLoading = true;
    showError = false;
    errorMessage = null;
    notifyListeners();

    final bool signedIn;
    try {
      signedIn = await authService.signInWithGoogle();
    } on AuthFailure catch (error) {
      triggerError(error.message);
      googleLoading = false;
      return SignUpOutcome.none;
    }

    googleLoading = false;
    if (!signedIn) {
      notifyListeners();
      return SignUpOutcome.cancelled;
    }
    notifyListeners();
    return SignUpOutcome.created;
  }

  void editEmail() {
    direction = -1;
    step = 0;
    showError = false;
    errorMessage = null;
    notifyListeners();
  }

  void setTerms(bool value, AppStrings s) {
    HapticFeedback.selectionClick();
    acceptedTerms = value;
    if (showError && errorMessage == s.acceptTermsNotice && value) {
      showError = false;
      errorMessage = null;
    }
    notifyListeners();
  }

  void clearError() {
    if (!showError) return;
    showError = false;
    errorMessage = null;
    notifyListeners();
  }

  void onPasswordChanged() {
    showError = false;
    errorMessage = null;
    notifyListeners();
  }

  void setFieldFocus(bool value) {
    if (fieldFocused == value) return;
    fieldFocused = value;
    notifyListeners();
  }

  void startCelebrating() {
    isLoading = false;
    celebrating = true;
    notifyListeners();
    HapticFeedback.mediumImpact();
  }

  void stopCelebrating() {
    if (!celebrating) return;
    celebrating = false;
    notifyListeners();
  }

  void _startResendCooldown() {
    _resendTimer?.cancel();
    resendRemaining = resendCooldownSeconds;
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (resendRemaining <= 1) {
        timer.cancel();
        resendRemaining = 0;
      } else {
        resendRemaining -= 1;
      }
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    emailController.dispose();
    passwordController.dispose();
    confirmController.dispose();
    otpController.dispose();
    shakeController.dispose();
    super.dispose();
  }
}
