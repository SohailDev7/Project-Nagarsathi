import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/issue_category.dart';
import '../models/issue_suggestion.dart';

/// Reads a Firebase ID token. Overridable so tests do not need Firebase.
typedef IdTokenReader = Future<String?> Function();

/// Asks the trusted backend for the category and severity of a report photo.
///
/// The AI provider keys stay on the Cloudflare worker (`POST
/// /ai/classify-issue`): this client only sends one compressed JPEG plus the
/// catalogue the citizen can actually pick from.
///
/// Every failure — signed out, offline, timeout, refused token, rate limit,
/// low confidence, unknown category — resolves to `null`, so the wizard quietly
/// keeps manual selection instead of showing an error for a nicety.
class IssueClassifierService {
  IssueClassifierService({
    this.client,
    String? backendUrl,
    this.idTokenReader,
    this.timeout = const Duration(seconds: 3),
  }) : _backendUrl = (backendUrl ?? defaultBackendUrl).trim();

  /// Same worker the rest of the app already calls.
  static const defaultBackendUrl = String.fromEnvironment(
    'OTP_WORKER_URL',
    defaultValue: 'https://nagarsathi-otp.sohailk2064.workers.dev',
  );

  /// US-24 promises a suggestion within 3 seconds; an answer that arrives later
  /// is dropped rather than being shown after the citizen moved on.
  final Duration timeout;

  static final IssueClassifierService instance = IssueClassifierService();

  /// Overridable for tests; production uses a short-lived client.
  final http.Client? client;

  final String _backendUrl;
  final IdTokenReader? idTokenReader;

  /// Returns the model's answer, or null to keep manual selection.
  Future<AiSuggestion?> classify({
    required Uint8List photo,
    required List<IssueCategory> categories,
    String language = 'en',
  }) async {
    if (photo.isEmpty || categories.isEmpty) return null;

    final token = await _readToken();
    if (token == null || token.isEmpty) return null;

    final httpClient = client ?? http.Client();
    try {
      final response = await httpClient
          .post(
            Uri.parse('$_backendUrl/ai/classify-issue'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'image': base64Encode(photo),
              'mimeType': 'image/jpeg',
              'language': language,
              'categories': [
                for (final category in categories)
                  {
                    'key': category.key,
                    'label': category.labelFor(language: language),
                  },
              ],
            }),
          )
          .timeout(timeout);

      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(response.body);
      if (decoded is! Map || decoded['unclear'] == true) return null;

      final suggestion = AiSuggestion.tryFromJson(decoded);
      if (suggestion == null || !suggestion.isConfident) return null;

      // A category deactivated since the picker opened must not be selected:
      // the grid could not show it.
      final known = categories.any(
        (category) => category.active && category.key == suggestion.categoryKey,
      );
      return known ? suggestion : null;
    } catch (_) {
      return null;
    } finally {
      if (client == null) httpClient.close();
    }
  }

  Future<String?> _readToken() async {
    final reader = idTokenReader;
    if (reader != null) return reader();
    try {
      return await FirebaseAuth.instance.currentUser?.getIdToken();
    } catch (_) {
      return null;
    }
  }
}
