import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../model/civic_report.dart';
import '../model/issue_category.dart';
import '../model/issue_suggestion.dart';
import 'category_service.dart';

/// Reads a Firebase ID token. Overridable so tests do not need Firebase.
typedef IdTokenReader = Future<String?> Function();

/// What one scan came back with.
enum AiScanStatus {
  /// A category was found. It may be a best guess the citizen confirms.
  suggestion,

  /// The photo could not be read clearly.
  unclear,

  /// The photo does not show a civic issue.
  notCivic,

  /// The request failed, so the citizen can retry.
  failed,
}

/// The outcome of one scan: a suggestion, an unclear photo, a photo that is not
/// a civic issue, or a failure the citizen can retry.
class AiScanResult {
  const AiScanResult._(this.status, [this.suggestion]);

  const AiScanResult.suggestion(AiSuggestion suggestion)
    : this._(AiScanStatus.suggestion, suggestion);

  static const unclear = AiScanResult._(AiScanStatus.unclear);
  static const notCivic = AiScanResult._(AiScanStatus.notCivic);
  static const failed = AiScanResult._(AiScanStatus.failed);

  final AiScanStatus status;
  final AiSuggestion? suggestion;

  bool get hasSuggestion =>
      status == AiScanStatus.suggestion && suggestion != null;
}

/// Asks the trusted backend for the category, severity, quick tags and summary
/// of a report photo.
///
/// The AI provider keys stay on the Cloudflare worker (`POST
/// /ai/classify-issue`): this client only sends one compressed JPEG plus the
/// catalogue the citizen can actually pick from.
///
/// A failure — signed out, offline, timeout, refused token, rate limit — comes
/// back as [AiScanStatus.failed], so the wizard offers a Retry button. An
/// unclear photo or a photo that is not a civic issue has its own answer.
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

  /// Reads one photo and returns the suggestion or the reason there is none.
  Future<AiScanResult> classify({
    required Uint8List photo,
    required List<IssueCategory> categories,
    List<ReportQuickTag> quickTags = const [],
    String language = 'en',
    String? location,
    double? latitude,
    double? longitude,
  }) async {
    if (photo.isEmpty || categories.isEmpty) return AiScanResult.failed;

    final token = await _readToken();
    if (token == null || token.isEmpty) return AiScanResult.failed;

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
              if (quickTags.isNotEmpty)
                'quickTags': [
                  for (final tag in quickTags)
                    {'key': tag.key, 'label': tag.label},
                ],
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
        return AiScanResult.failed;
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return AiScanResult.failed;
      if (decoded['unclear'] == true) {
        _debug('no suggestion: ${response.body}');
        if (decoded['reason'] == 'not-civic') return AiScanResult.notCivic;
        // Every provider down is a failure the citizen can retry, not a
        // verdict on the photo.
        if (decoded['reason'] == 'unavailable') return AiScanResult.failed;
        return AiScanResult.unclear;
      }

      final parsed = AiSuggestion.tryFromJson(decoded);
      if (parsed == null ||
          parsed.confidence < AiSuggestion.bestGuessFloor) {
        _debug('no usable suggestion: ${response.body}');
        return AiScanResult.unclear;
      }

      // A category deactivated since the picker opened must not be selected:
      // the grid could not show it.
      final known = categories.any(
        (category) => category.active && category.key == parsed.categoryKey,
      );
      if (!known) return AiScanResult.unclear;

      // Keep only quick tags the app actually offered for this report.
      final allowedTags = {for (final tag in quickTags) tag.key};
      final suggestion = AiSuggestion(
        categoryKey: parsed.categoryKey,
        confidence: parsed.confidence,
        severity: parsed.severity,
        provider: parsed.provider,
        description: parsed.description,
        quickTagKeys: [
          for (final key in parsed.quickTagKeys)
            if (allowedTags.contains(key)) key,
        ],
      );
      return AiScanResult.suggestion(suggestion);
    } catch (error) {
      _debug('request failed: $error');
      return AiScanResult.failed;
    } finally {
      if (client == null) httpClient.close();
    }
  }

  /// Sends a quick thumbs up or down on a suggestion. A failed send is ignored:
  /// the vote is a nice-to-have for quality review.
  Future<bool> sendFeedback({
    required String vote,
    required AiSuggestion suggestion,
  }) async {
    if (vote != 'up' && vote != 'down') return false;
    final token = await _readToken();
    if (token == null || token.isEmpty) return false;

    final httpClient = client ?? http.Client();
    try {
      final response = await httpClient
          .post(
            Uri.parse('$_backendUrl/ai/feedback'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'vote': vote,
              'category': suggestion.categoryKey,
              'confidence': suggestion.confidence,
              'severity': suggestion.severity.key,
              if (suggestion.provider != null) 'provider': suggestion.provider,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        _debug('feedback failed: http ${response.statusCode}');
        return false;
      }
      return true;
    } catch (error) {
      _debug('feedback failed: $error');
      return false;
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
