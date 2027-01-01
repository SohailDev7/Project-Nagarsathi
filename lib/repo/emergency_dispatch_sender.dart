import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Asks the central worker to dispatch an emergency report to responder
/// devices (US-38).
///
/// The worker verifies the caller, checks that the report is an emergency,
/// and queues loud high-priority alerts for the active ward officers of the
/// report's ward and its assigned field worker.
class EmergencyDispatchSender {
  const EmergencyDispatchSender({this.endpoint, this.client, this.idToken});

  static const String defaultEndpoint = String.fromEnvironment(
    'CENTRAL_WORKER_URL',
    defaultValue: 'https://nagarsathi-central.sohailk2064.workers.dev',
  );

  final String? endpoint;
  final http.Client? client;

  /// Injectable for tests; production reads the signed-in Firebase user.
  final Future<String?> Function()? idToken;

  String get _base => (endpoint ?? defaultEndpoint).trim().replaceAll(
    RegExp(r'/+$'),
    '',
  );

  bool get isConfigured => _base.isNotEmpty;

  /// Sends the emergency report to the central worker. Returns true when the
  /// worker accepted the dispatch request.
  ///
  /// Transient failures (network, timeout, 5xx) are retried a few times with
  /// a short backoff. Client errors (4xx) are not retried because they will
  /// not succeed on a repeat request.
  Future<bool> dispatch({
    required String reportId,
    int maxAttempts = 3,
  }) async {
    if (!isConfigured) return false;
    final id = reportId.trim();
    if (id.isEmpty) return false;

    String? token;
    try {
      token = idToken != null
          ? await idToken!()
          : await FirebaseAuth.instance.currentUser?.getIdToken();
    } catch (_) {
      return false;
    }
    if (token == null || token.trim().isEmpty) return false;

    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      try {
        final response = await (client ?? http.Client())
            .post(
              Uri.parse('$_base/reports/emergency'),
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({'reportId': id}),
            )
            .timeout(const Duration(seconds: 10));
        if (response.statusCode >= 200 && response.statusCode < 300) {
          return true;
        }
        if (response.statusCode >= 400 && response.statusCode < 500) {
          debugPrint(
            'Emergency dispatch refused: ${response.statusCode} '
            '${response.body}',
          );
          return false;
        }
        debugPrint(
          'Emergency dispatch failed: ${response.statusCode} '
          '${response.body}',
        );
      } catch (error) {
        debugPrint('Emergency dispatch unreachable: $error');
      }
      if (attempt < maxAttempts - 1) {
        await Future<void>.delayed(
          Duration(milliseconds: 300 * (attempt + 1)),
        );
      }
    }
    return false;
  }
}
