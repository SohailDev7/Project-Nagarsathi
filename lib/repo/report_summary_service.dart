import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import 'issue_classifier_service.dart';

/// Asks the AI worker for a short staff briefing on one report.
///
/// The briefing is two sentences for a ward officer: what the problem is and
/// the first action to take. It reads the report text only; no photo is sent.
/// Any failure returns null so the case detail card can offer Retry.
class ReportSummaryService {
  ReportSummaryService({
    this.client,
    String? backendUrl,
    this.idTokenReader,
    this.timeout = const Duration(seconds: 30),
  }) : _backendUrl = (backendUrl ?? IssueClassifierService.defaultAiBackendUrl)
           .trim();

  static final ReportSummaryService instance = ReportSummaryService();

  /// Overridable for tests; production uses a short-lived client.
  final http.Client? client;
  final IdTokenReader? idTokenReader;
  final Duration timeout;
  final String _backendUrl;

  /// Returns the short summary, or null when it could not be written.
  Future<String?> summarize({
    required String description,
    required String categoryLabel,
    String? priority,
    int? ward,
    String? location,
    String language = 'en',
  }) async {
    final text = description.trim();
    final category = categoryLabel.trim();
    if (text.isEmpty || category.isEmpty) return null;

    final token = await _readToken();
    if (token == null || token.isEmpty) return null;

    final httpClient = client ?? http.Client();
    try {
      final response = await httpClient
          .post(
            Uri.parse('$_backendUrl/ai/summarize-report'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'description': text,
              'categoryLabel': category,
              if (priority != null && priority.trim().isNotEmpty)
                'priority': priority.trim(),
              'ward': ?ward,
              if (location != null && location.trim().isNotEmpty)
                'location': location.trim(),
              'language': language,
            }),
          )
          .timeout(timeout);
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return null;
      final summary = decoded['summary'];
      if (summary is! String || summary.trim().isEmpty) return null;
      return summary.trim();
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
