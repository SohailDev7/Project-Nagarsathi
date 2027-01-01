import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../repo/auth_service.dart';
import '../repo/session_service.dart';
import '../constants/validators.dart';
import '../widgets/ns_mascot.dart';
import '../widgets/ns_shake.dart';

/// The outcome of an asynchronous sign-in attempt, so the view can decide how
/// to present it (navigation, dialog, snackbar) without owning the logic.
sealed class LoginOutcome {
  const LoginOutcome();
}

/// Signed in and allowed to enter the app.
final class LoginSuccess extends LoginOutcome {
  const LoginSuccess({this.name, this.email});

  final String? name;
  final String? email;
}

/// Signed in, but the account is inside its deletion window.
final class LoginDeactivated extends LoginOutcome {
  const LoginDeactivated(this.state);

  final CitizenDeletionState state;
}

/// The citizen backed out (closed a picker) — nothing to show.
final class LoginCancelled extends LoginOutcome {
  const LoginCancelled();
}

/// Something needs to be shown to the citizen; [shake] triggers the error
/// animation and [showBanner] decides whether the message is also an inline
/// error state.
final class LoginFailure extends LoginOutcome {
  const LoginFailure(this.message, {this.shake = true});

  final String message;
  final bool shake;
}

/// An email sign-in link was requested.
final class LoginLinkSent extends LoginOutcome {
  const LoginLinkSent(this.identifier);

  final String identifier;
}

/// A link arrived but the app does not know which email it belongs to.
final class LoginLinkNeedsEmail extends LoginOutcome {
  const LoginLinkNeedsEmail(this.link);

  final String link;
}

/// ViewModel for the citizen sign-in screen.
class LoginViewModel extends ChangeNotifier {
  LoginViewModel({
    this.authService = const AuthService(),
    this.sessionService = const SessionService(),
    String? initialEmail,
  }) {
    final email = initialEmail?.trim() ?? '';
    if (email.isNotEmpty) {
      identifierController.text = email;
      kind = Validators.identifierKind(email);
    }
  }

  final AuthService authService;
  final SessionService sessionService;

  final formKey = GlobalKey<FormState>();
  final identifierController = TextEditingController();
  final passwordController = TextEditingController();
  final passwordFocusNode = FocusNode();
  final shakeController = NsShakeController();

  bool isEmailLinkMode = false;
  bool isLoading = false;
  bool celebrating = false;
  bool showError = false;

  /// Surfaces a sign-in failure that happened outside a form submission, such
  /// as a broken incoming app link.
  void showSignInFailure(String message) {
    showError = true;
    errorMessage = message;
    notifyListeners();
  }

  bool googleLoading = false;
  bool facebookLoading = false;
  bool identifierFocused = false;
  bool passwordFocused = false;
  String? errorMessage;
  IdentifierKind kind = IdentifierKind.empty;
  String? pendingEmailLink;
  String? _lastHandledEmailLink;
  bool _handlingEmailLink = false;

  bool get isBusy => isLoading || googleLoading || facebookLoading;

  NsMascotMood get mood {
    if (celebrating) return NsMascotMood.celebrate;
    if (showError) {
      return isWrongCredentials ? NsMascotMood.angry : NsMascotMood.sad;
    }
    if (passwordFocused) return NsMascotMood.sleepy;
    if (identifierFocused) return NsMascotMood.curious;
    return NsMascotMood.happy;
  }

  Offset get look {
    if (passwordFocused) return const Offset(0, 0.9);
    if (identifierFocused) return const Offset(0.1, 0.7);
    return const Offset(0.2, 0.1);
  }

  bool get isWrongCredentials {
    if (!showError || errorMessage == null) return false;
    final message = errorMessage!.toLowerCase();
    return message.contains('incorrect') || message.contains('wrong password');
  }

  String messageFor(AppStrings s) {
    if (celebrating) return s.mascotOpeningCity;
    if (showError) {
      if (errorMessage != null &&
          (errorMessage!.contains('No account found') ||
              errorMessage == s.noAccountFoundBanner)) {
        return s.mascotAccountNotFound;
      }
      return errorMessage ?? s.mascotTryAgain;
    }
    if (googleLoading) return s.mascotOpeningGoogle;
    if (facebookLoading) return s.mascotOpeningFacebook;
    if (isLoading) {
      return isEmailLinkMode ? s.emailSignInLink : s.mascotCheckingDetails;
    }
    if (isEmailLinkMode) return s.emailSignInLink;
    if (passwordFocused) return s.mascotPasswordPrivate;
    switch (kind) {
      case IdentifierKind.email:
        return s.mascotEmailSpotted;
      case IdentifierKind.phone:
        return s.mascotPhoneSpotted;
      case IdentifierKind.unknown:
        return s.mascotTypeEither;
      case IdentifierKind.empty:
        return s.mascotLoginReady;
    }
  }

  bool showCredentialHelpFor(AppStrings s) {
    if (!showError || errorMessage == null) return false;
    final message = errorMessage!.toLowerCase();
    return message.contains('incorrect') ||
        message.contains('never set a password') ||
        message.contains('no account found') ||
        message.contains(s.noAccountFoundBanner.toLowerCase());
  }

  bool isNotFoundErrorFor(AppStrings s) {
    if (!showError || errorMessage == null) return false;
    return errorMessage!.contains('No account found') ||
        errorMessage == s.noAccountFoundBanner;
  }

  void triggerValidationError([String? message]) {
    HapticFeedback.mediumImpact();
    shakeController.shake();
    isLoading = false;
    showError = true;
    if (message != null) errorMessage = message;
    notifyListeners();
  }

  void onIdentifierChanged(String value) {
    final next = Validators.identifierKind(value);
    if (next != kind || showError) {
      kind = next;
      showError = false;
      errorMessage = null;
      notifyListeners();
    }
  }

  void clearError() {
    if (!showError) return;
    showError = false;
    errorMessage = null;
    notifyListeners();
  }

  void setIdentifierFocused(bool value) {
    if (identifierFocused == value) return;
    identifierFocused = value;
    notifyListeners();
  }

  void setPasswordFocused(bool value) {
    if (passwordFocused == value) return;
    passwordFocused = value;
    notifyListeners();
  }

  void usePasswordMode() {
    isEmailLinkMode = false;
    pendingEmailLink = null;
    showError = false;
    errorMessage = null;
    notifyListeners();
  }

  void useEmailLinkMode() {
    isEmailLinkMode = true;
    showError = false;
    errorMessage = null;
    notifyListeners();
  }

  /// Runs whatever the primary button means in the current mode.
  Future<LoginOutcome> submitPrimary(AppStrings s) async {
    if (isLoading) return const LoginCancelled();

    if (pendingEmailLink != null) {
      return completePendingEmailSignInLink(s);
    }
    if (isEmailLinkMode) {
      return requestEmailSignInLink(s);
    }

    if (!(formKey.currentState?.validate() ?? false)) {
      triggerValidationError();
      return const LoginCancelled();
    }
    if (kind == IdentifierKind.phone) {
      triggerValidationError(s.phoneOtpSoon);
      return const LoginCancelled();
    }

    TextInput.finishAutofillContext();
    isLoading = true;
    showError = false;
    errorMessage = null;
    notifyListeners();

    try {
      await authService
          .signIn(
            identifier: identifierController.text,
            password: passwordController.text,
          )
          .timeout(const Duration(seconds: 30));
    } on AuthFailure catch (error) {
      triggerValidationError(error.message);
      return LoginFailure(error.message, shake: false);
    } on TimeoutException {
      triggerValidationError(s.firebaseNoResponse);
      return LoginFailure(s.firebaseNoResponse, shake: false);
    } catch (_) {
      triggerValidationError(s.signInFailure);
      return LoginFailure(s.signInFailure, shake: false);
    }

    return _afterAuthSuccess();
  }

  Future<LoginOutcome> _afterAuthSuccess() async {
    // Stay signed in by default so reopening the app restores the session.
    await sessionService.saveRememberMe(true);
    isLoading = false;
    notifyListeners();

    final CitizenDeletionState state;
    try {
      state = await authService.loadDeletionState();
    } catch (_) {
      return const LoginSuccess();
    }
    if (state.deactivated) return LoginDeactivated(state);
    return const LoginSuccess();
  }

  Future<LoginOutcome> requestEmailSignInLink(
    AppStrings s, {
    String? locale,
  }) async {
    if (isLoading) return const LoginCancelled();
    final identifier = identifierController.text.trim();
    final emailErr = Validators.email(identifier, strings: s);
    if (emailErr != null) {
      triggerValidationError(emailErr);
      return const LoginCancelled();
    }

    isLoading = true;
    showError = false;
    errorMessage = null;
    notifyListeners();
    try {
      await authService.sendEmailSignInLink(identifier, locale: locale);
    } on AuthFailure catch (error) {
      triggerValidationError(error.message);
      return LoginFailure(error.message, shake: false);
    } catch (_) {
      triggerValidationError(s.emailSignInLinkFailure);
      return LoginFailure(s.emailSignInLinkFailure, shake: false);
    }

    isLoading = false;
    isEmailLinkMode = true;
    notifyListeners();
    return LoginLinkSent(identifier);
  }

  /// Handles a link delivered by the OS. Returns [LoginLinkNeedsEmail] when the
  /// app no longer knows the requested address.
  Future<LoginOutcome> handleIncomingEmailLink(
    String link,
    AppStrings s,
  ) async {
    if (_handlingEmailLink || _lastHandledEmailLink == link) {
      return const LoginCancelled();
    }
    if (!authService.isEmailSignInLink(link)) return const LoginCancelled();

    _lastHandledEmailLink = link;
    final String? savedEmail;
    try {
      savedEmail = await authService.pendingEmailSignInLinkEmail();
    } catch (_) {
      _lastHandledEmailLink = null;
      showError = true;
      errorMessage = s.signInFailure;
      notifyListeners();
      return LoginFailure(s.signInFailure, shake: false);
    }

    if (savedEmail == null) {
      pendingEmailLink = link;
      isEmailLinkMode = true;
      showError = false;
      errorMessage = null;
      notifyListeners();
      return LoginLinkNeedsEmail(link);
    }

    return _completeEmailSignInLink(email: savedEmail, link: link, s: s);
  }

  Future<LoginOutcome> completePendingEmailSignInLink(AppStrings s) async {
    final email = identifierController.text.trim();
    final link = pendingEmailLink;
    if (link == null) return const LoginCancelled();

    final emailErr = Validators.identifier(email, strings: s);
    if (emailErr != null) {
      triggerValidationError(emailErr);
      return const LoginCancelled();
    }
    if (kind != IdentifierKind.email) {
      triggerValidationError(s.emailSignInLinkEnterEmail);
      return const LoginCancelled();
    }
    return _completeEmailSignInLink(email: email, link: link, s: s);
  }

  Future<LoginOutcome> _completeEmailSignInLink({
    required String email,
    required String link,
    required AppStrings s,
  }) async {
    if (isLoading || _handlingEmailLink) return const LoginCancelled();
    _handlingEmailLink = true;
    TextInput.finishAutofillContext();
    isLoading = true;
    showError = false;
    errorMessage = null;
    notifyListeners();

    try {
      await authService.signInWithEmailLink(email: email, emailLink: link);
    } on AuthFailure catch (error) {
      triggerValidationError(error.message);
      _lastHandledEmailLink = null;
      _handlingEmailLink = false;
      return LoginFailure(error.message, shake: false);
    } catch (_) {
      triggerValidationError(s.signInFailure);
      _lastHandledEmailLink = null;
      _handlingEmailLink = false;
      return LoginFailure(s.signInFailure, shake: false);
    }

    _handlingEmailLink = false;
    pendingEmailLink = null;
    return _afterAuthSuccess();
  }

  Future<LoginOutcome> signInWithGoogle() async {
    if (isBusy) return const LoginCancelled();
    HapticFeedback.selectionClick();
    googleLoading = true;
    showError = false;
    errorMessage = null;
    notifyListeners();

    final bool signedIn;
    try {
      signedIn = await authService.signInWithGoogle();
    } on AuthFailure catch (error) {
      HapticFeedback.mediumImpact();
      googleLoading = false;
      showError = true;
      errorMessage = error.message;
      notifyListeners();
      return LoginFailure(error.message, shake: false);
    }

    if (!signedIn) {
      googleLoading = false;
      notifyListeners();
      return const LoginCancelled();
    }

    final outcome = await _afterAuthSuccess();
    googleLoading = false;
    notifyListeners();
    return outcome;
  }

  /// Returns the signed-in account for the confirmation sheet, or an outcome
  /// describing why there is none.
  Future<Object> signInWithFacebook(AppStrings s) async {
    if (isBusy) return const LoginCancelled();
    HapticFeedback.selectionClick();
    facebookLoading = true;
    showError = false;
    errorMessage = null;
    notifyListeners();

    try {
      final result = await authService.signInWithFacebook();

      if (result == null) {
        facebookLoading = false;
        notifyListeners();
        return const LoginCancelled();
      }

      return FacebookAccount(
        name: result['name'] ?? '',
        email: result['email'] ?? '',
      );
    } on AuthFailure catch (error) {
      facebookLoading = false;
      showError = true;
      errorMessage = error.message;
      notifyListeners();
      return LoginFailure(error.message, shake: false);
    } catch (_) {
      facebookLoading = false;
      showError = true;
      errorMessage = s.facebookSignInFailure;
      notifyListeners();
      return LoginFailure(s.facebookSignInFailure, shake: false);
    }
  }

  /// Called after the citizen confirms the Facebook account in the sheet.
  Future<LoginOutcome> finishFacebookSignIn() => _afterAuthSuccess();

  Future<void> cancelFacebookSignIn() async {
    try {
      await authService.signOut();
    } catch (_) {}
    facebookLoading = false;
    notifyListeners();
  }

  /// Returns an error message, or null when the reset email was sent.
  Future<String?> sendResetLink() async {
    try {
      await authService.sendPasswordReset(identifierController.text.trim());
      return null;
    } on AuthFailure catch (error) {
      showError = true;
      errorMessage = error.message;
      notifyListeners();
      return error.message;
    } catch (_) {
      return null;
    }
  }

  Future<void> clearStaffSession() => sessionService.clearStaffSession();

  Future<bool> signOut() async {
    try {
      await authService.signOut();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> confirmSignIn() async {
    await sessionService.clearStaffSession();
  }

  void startCelebration() {
    celebrating = true;
    isLoading = false;
    googleLoading = false;
    facebookLoading = false;
    notifyListeners();
    HapticFeedback.mediumImpact();
  }

  void stopCelebration() {
    if (!celebrating) return;
    celebrating = false;
    notifyListeners();
  }

  void stopBusy() {
    if (!isBusy) return;
    isLoading = false;
    googleLoading = false;
    facebookLoading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    identifierController.dispose();
    passwordController.dispose();
    passwordFocusNode.dispose();
    shakeController.dispose();
    super.dispose();
  }
}

/// The profile Facebook returned, awaiting the citizen's confirmation.
class FacebookAccount {
  const FacebookAccount({required this.name, required this.email});

  final String name;
  final String email;
}
