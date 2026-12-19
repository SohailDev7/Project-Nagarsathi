import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../constants/validators.dart';
import 'auth_service.dart';
import 'firebase_bootstrap.dart';

/// One pending SMS verification for a worker phone number.
class WorkerSmsChallenge {
  const WorkerSmsChallenge({
    required this.phoneNumber,
    this.verificationId,
    this.resendToken,
    this.autoCredential,
  });

  /// E.164 phone number the code was sent to.
  final String phoneNumber;
  final String? verificationId;
  final int? resendToken;
  final PhoneAuthCredential? autoCredential;
}

/// Email and phone verification used when a super admin creates a field
/// worker account.
///
/// The email code goes through the same OTP worker as citizen sign-up. The
/// SMS code uses Firebase phone auth on a throwaway secondary app, so the
/// signed-in super admin session is never touched.
class WorkerVerificationService {
  WorkerVerificationService({AuthService? authService})
    : _authService = authService ?? const AuthService();

  final AuthService _authService;

  FirebaseApp? _phoneApp;
  FirebaseAuth? _phoneAuth;

  /// Sends a 6-digit code to the worker's email inbox.
  Future<void> sendEmailCode(String email) async {
    if (!AuthService.isConfigured) {
      throw const AuthFailure(
        'Firebase is not connected. Email verification is unavailable.',
      );
    }
    await _authService.requestEmailOtp(email.trim(), locale: 'en');
  }

  /// Checks the 6-digit email code.
  Future<void> verifyEmailCode({
    required String email,
    required String code,
  }) async {
    final cleanCode = code.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(cleanCode)) {
      throw const AuthFailure(
        'Enter the 6-digit code sent to the worker email.',
      );
    }
    await _authService.verifyEmailOtp(email: email.trim(), otp: cleanCode);
  }

  /// Sends an SMS code to a Nepali mobile number.
  Future<WorkerSmsChallenge> sendPhoneCode(
    String rawPhone, {
    WorkerSmsChallenge? previous,
  }) async {
    final phone = Validators.normalizeNepaliPhone(rawPhone);
    if (phone == null) {
      throw const AuthFailure(
        'Enter a valid Nepali mobile number. Example: 98XXXXXXXX',
      );
    }

    final auth = await _phoneAuthInstance();
    final completer = Completer<WorkerSmsChallenge>();

    void complete(WorkerSmsChallenge challenge) {
      if (!completer.isCompleted) completer.complete(challenge);
    }

    void fail(FirebaseAuthException error) {
      if (!completer.isCompleted) {
        completer.completeError(AuthFailure(_friendlyPhoneMessage(error)));
      }
    }

    try {
      await auth.verifyPhoneNumber(
        phoneNumber: phone,
        forceResendingToken: previous?.resendToken,
        timeout: const Duration(seconds: 60),
        verificationCompleted: (credential) {
          complete(
            WorkerSmsChallenge(phoneNumber: phone, autoCredential: credential),
          );
        },
        verificationFailed: fail,
        codeSent: (verificationId, resendToken) {
          complete(
            WorkerSmsChallenge(
              phoneNumber: phone,
              verificationId: verificationId,
              resendToken: resendToken,
            ),
          );
        },
        codeAutoRetrievalTimeout: (verificationId) {
          complete(
            WorkerSmsChallenge(
              phoneNumber: phone,
              verificationId: verificationId,
              resendToken: previous?.resendToken,
            ),
          );
        },
      );
    } on FirebaseAuthException catch (error) {
      fail(error);
    } catch (_) {
      if (!completer.isCompleted) {
        completer.completeError(
          const AuthFailure('We could not send the code. Please try again.'),
        );
      }
    }

    return completer.future;
  }

  /// Checks the SMS code against [challenge].
  Future<void> verifyPhoneCode({
    required WorkerSmsChallenge challenge,
    String? code,
  }) async {
    final credential = challenge.autoCredential;
    if (credential == null &&
        (challenge.verificationId == null ||
            challenge.verificationId!.isEmpty ||
            !RegExp(r'^\d{6}$').hasMatch(code?.trim() ?? ''))) {
      throw const AuthFailure('Enter the 6-digit SMS code.');
    }

    final auth = await _phoneAuthInstance();
    try {
      await auth.signInWithCredential(
        credential ??
            PhoneAuthProvider.credential(
              verificationId: challenge.verificationId!,
              smsCode: code!.trim(),
            ),
      );
      // The throwaway sign-in is only proof of the SMS code. Drop it so the
      // secondary app holds no session.
      try {
        await auth.signOut();
      } catch (_) {}
    } on FirebaseAuthException catch (error) {
      throw AuthFailure(_friendlyPhoneMessage(error));
    }
  }

  /// Releases the throwaway Firebase app used for phone verification.
  Future<void> dispose() async {
    _phoneAuth = null;
    final app = _phoneApp;
    _phoneApp = null;
    if (app == null) return;
    try {
      await app.delete();
    } catch (_) {
      // Already deleted or never initialised.
    }
  }

  Future<FirebaseAuth> _phoneAuthInstance() async {
    final existing = _phoneAuth;
    if (existing != null) return existing;
    if (!FirebaseBootstrap.isReady) {
      throw const AuthFailure(
        'Firebase is not connected. Phone verification is unavailable.',
      );
    }
    final name = 'WorkerPhoneVerify_${DateTime.now().microsecondsSinceEpoch}';
    final app = await Firebase.initializeApp(
      name: name,
      options: Firebase.app().options,
    );
    final auth = FirebaseAuth.instanceFor(app: app);
    _phoneApp = app;
    _phoneAuth = auth;
    return auth;
  }

  static String _friendlyPhoneMessage(FirebaseAuthException error) {
    switch (error.code) {
      case 'invalid-phone-number':
        return 'Enter a valid Nepali mobile number. Example: 98XXXXXXXX';
      case 'invalid-verification-code':
        return 'That code is not right. Try again.';
      case 'invalid-verification-id':
      case 'session-expired':
        return 'That code has expired. Request a new one.';
      case 'quota-exceeded':
        return 'Too many codes requested. Please try again later.';
      case 'operation-not-allowed':
        return 'Phone verification is not enabled in Firebase yet.';
      case 'credential-already-in-use':
      case 'account-exists-with-different-credential':
        return 'This number is linked to another account. Contact the ward office.';
      default:
        return AuthService.friendlyMessage(error);
    }
  }
}
