import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../services/auth_service.dart';
import '../../../utils/validators.dart';
import '../../../widgets/ns_mascot.dart';
import '../../../widgets/ns_shake.dart';

/// ViewModel for the forgot-password screen.
///
/// Owns all mutable state and talks to [AuthService]; the view only renders
/// what this exposes and reacts to the result of [sendInstructions].
class ForgotPasswordViewModel extends ChangeNotifier {
  ForgotPasswordViewModel({this.authService = const AuthService()});

  final AuthService authService;

  final formKey = GlobalKey<FormState>();
  final identifierController = TextEditingController();
  final shakeController = NsShakeController();

  bool isLoading = false;
  bool sent = false;
  bool celebrating = false;
  bool showError = false;
  bool focused = false;
  String? errorMessage;
  IdentifierKind kind = IdentifierKind.empty;

  String get contact => identifierController.text.trim();

  NsMascotMood get mood {
    if (sent) return NsMascotMood.celebrate;
    if (showError) return NsMascotMood.sad;
    if (focused) return NsMascotMood.curious;
    return NsMascotMood.happy;
  }

  String get message {
    if (sent) return 'Sent! Check your inbox in a moment.';
    if (showError) {
      return errorMessage ?? 'I need an email or phone number first.';
    }
    if (isLoading) return 'Sending the reset link…';
    if (focused) return 'Email or phone — either one works.';
    return 'Forgot it? Happens to everyone.';
  }

  void onChanged(String value) {
    final next = Validators.identifierKind(value);
    if (next != kind || showError) {
      kind = next;
      showError = false;
      errorMessage = null;
      notifyListeners();
    }
  }

  void setFocused(bool value) {
    if (focused == value) return;
    focused = value;
    notifyListeners();
  }

  /// Sends the reset link. Returns true when it was sent.
  Future<bool> sendInstructions() async {
    if (!(formKey.currentState?.validate() ?? false)) {
      HapticFeedback.mediumImpact();
      shakeController.shake();
      showError = true;
      notifyListeners();
      return false;
    }

    TextInput.finishAutofillContext();
    isLoading = true;
    errorMessage = null;
    notifyListeners();

    try {
      await authService.sendPasswordReset(contact);
    } on AuthFailure catch (error) {
      HapticFeedback.mediumImpact();
      shakeController.shake();
      isLoading = false;
      showError = true;
      errorMessage = error.message;
      notifyListeners();
      return false;
    }

    isLoading = false;
    sent = true;
    celebrating = true;
    notifyListeners();
    HapticFeedback.mediumImpact();
    return true;
  }

  void stopCelebrating() {
    if (!celebrating) return;
    celebrating = false;
    notifyListeners();
  }

  /// Returns to step one with a clean field.
  void useAnotherContact() {
    sent = false;
    kind = IdentifierKind.empty;
    errorMessage = null;
    showError = false;
    identifierController.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    identifierController.dispose();
    shakeController.dispose();
    super.dispose();
  }
}
