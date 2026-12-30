import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import 'auth_service.dart';

/// Outcome of the automatic profile photo check.
enum AvatarCheckResult {
  /// The photo clearly shows a person and can be kept.
  person,

  /// The photo does not show a person and must not be used.
  notPerson,

  /// The check could not run (offline, signed out or no AI key).
  unavailable,
}

/// Reads a Firebase ID token. Overridable so tests do not need Firebase.
typedef AvatarTokenReader = Future<String?> Function();

/// Asks the moderation worker (`workers/moderation-worker`) whether a profile
/// photo shows a person, using the existing Gemini vision setup there.
///
/// The photo is sent as base64 to `POST /avatar-check` and is never stored by
/// the worker. Any network or server problem returns [AvatarCheckResult.unavailable]
/// so the citizen is not blocked when the check cannot run.
class AvatarModerationService {
  AvatarModerationService({
    this.client,
    this.idTokenReader,
    String? workerUrl,
    this.timeout = const Duration(seconds: 20),
  }) : _workerUrl = (workerUrl ?? defaultWorkerUrl).trim();

  /// AI helper worker that holds the Gemini and Groq API keys. Overridable with
  /// `--dart-define=MODERATION_WORKER_URL=...`.
  static const String defaultWorkerUrl = String.fromEnvironment(
    'MODERATION_WORKER_URL',
    defaultValue: 'https://nagarsathi-moderation.sohailk2064.workers.dev',
  );

  static final AvatarModerationService instance = AvatarModerationService();

  final http.Client? client;
  final AvatarTokenReader? idTokenReader;
  final Duration timeout;
  final String _workerUrl;

  /// Checks one cropped avatar image.
  Future<AvatarCheckResult> checkPerson(Uint8List bytes) async {
    try {
      final token = await _readToken();
      if (token == null || token.isEmpty) return AvatarCheckResult.unavailable;

      final httpClient = client ?? http.Client();
      final http.Response response;
      try {
        response = await httpClient
            .post(
              Uri.parse('$_workerUrl/avatar-check'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
              body: jsonEncode({'imageBase64': base64Encode(bytes)}),
            )
            .timeout(timeout);
      } finally {
        if (client == null) httpClient.close();
      }

      if (response.statusCode != 200) return AvatarCheckResult.unavailable;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map || decoded['person'] is! bool) {
        return AvatarCheckResult.unavailable;
      }
      return decoded['person'] == true
          ? AvatarCheckResult.person
          : AvatarCheckResult.notPerson;
    } catch (_) {
      return AvatarCheckResult.unavailable;
    }
  }

  Future<String?> _readToken() async {
    final reader = idTokenReader;
    if (reader != null) return reader();
    if (!AuthService.isConfigured) return null;
    try {
      return await FirebaseAuth.instance.currentUser?.getIdToken();
    } catch (_) {
      return null;
    }
  }
}
