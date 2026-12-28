import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../model/issue_category.dart';
import '../model/issue_suggestion.dart';
import 'category_service.dart';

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
    this.timeout = const Duration(seconds: 60),
  }) : _backendUrl = (backendUrl ?? defaultAiBackendUrl).trim();

  /// Same central worker the rest of the app already calls.
  static const defaultBackendUrl = String.fromEnvironment(
    'CENTRAL_WORKER_URL',
    defaultValue: 'https://nagarsathi-central.sohailk2064.workers.dev',
  );

  /// Photograph reading runs on its own worker (`workers/ai-worker`), so the
  /// central worker is untouched by it. Point both at the central worker with
  /// `--dart-define=AI_WORKER_URL=...` when testing one deployment.
  static const defaultAiBackendUrl = String.fromEnvironment(
    'AI_WORKER_URL',
    defaultValue: 'https://nagarsathi-ai.sohailk2064.workers.dev',
  );

  /// There is no deadline on the answer: the card shows a spinner for as long
  /// as the model takes. This ceiling only stops a wedged request from spinning
  /// forever.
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
    String? location,
    double? latitude,
    double? longitude,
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
              if (location != null && location.trim().isNotEmpty)
                'location': location.trim(),
              // The exact map pin: the worker names the place from it when the
              // app has no address yet, and the summary uses it as the truth.
              if (latitude != null && longitude != null) ...{
                'latitude': latitude,
                'longitude': longitude,
              },
              'categories': [
                for (final category in categories)
                  {
                    'key': category.key,
                    'label': category.labelFor(language: language),
                    'parent': category.desk,
                    'parentLabel': issueCategoryDeskLabel(category.desk),
                  },
              ],
            }),
          )
          .timeout(timeout);

      if (response.statusCode != 200) {
        _debug('http ${response.statusCode}: ${response.body}');
        return null;
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map || decoded['unclear'] == true) {
        // A reason only shows on the console: the wizard stays quiet.
        _debug('no suggestion: ${response.body}');
        return null;
      }

      final suggestion = AiSuggestion.tryFromJson(decoded);
      if (suggestion == null || !suggestion.isConfident) return null;

      // A category deactivated since the picker opened must not be selected:
      // the grid could not show it.
      final known = categories.any(
        (category) => category.active && category.key == suggestion.categoryKey,
      );
      return known ? suggestion : null;
    } catch (error) {
      _debug('request failed: $error');
      return null;
    } finally {
      if (client == null) httpClient.close();
    }
  }

  /// Development-only breadcrumb: a silent fallback is otherwise impossible to
  /// tell apart from a photo the model could not read.
  static void _debug(String message) {
    assert(() {
      debugPrint('[classify-issue] $message');
      return true;
    }());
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
