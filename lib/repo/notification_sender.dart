import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Asks the push worker to deliver one notification.
///
/// The phone never sends FCM messages itself: the worker holds the Firebase
/// service account, checks the target citizen's push and email preferences, and
/// delivers through FCM and the Gmail endpoint.
class NotificationSender {
  const NotificationSender({this.endpoint, this.client});

  /// Base URL of the deployed worker. Override it with
  /// `--dart-define=PUSH_WORKER_URL=https://other-host` when needed.
  static const String defaultEndpoint = String.fromEnvironment(
    'PUSH_WORKER_URL',
    defaultValue: 'https://nagarsathi-push.sohailk2064.workers.dev',
  );

  final String? endpoint;
  final http.Client? client;

  String get _base => (endpoint ?? defaultEndpoint).trim().replaceAll(
    RegExp(r'/+$'),
    '',
  );

  /// True when a worker URL is configured for this build.
  bool get isConfigured => _base.isNotEmpty;

  /// Sends one event. Returns true when the worker accepted it.
  ///
  /// [toUid] defaults to the signed-in citizen. Staff may pass the report
  /// author's uid; the worker refuses that for anyone who is not active staff.
  Future<bool> send({
    required String event,
    String? toUid,
    String? reportId,
    String? title,
    String? body,
    String? version,
    String? dedupeKey,
  }) async {
    if (!isConfigured) return false;

    String? idToken;
    try {
      idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
    } catch (_) {
      return false;
    }
    if (idToken == null || idToken.isEmpty) return false;

    try {
      final response = await (client ?? http.Client())
          .post(
            Uri.parse('$_base/notify'),
            headers: {
              'Authorization': 'Bearer $idToken',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'event': event,
              if (toUid != null && toUid.isNotEmpty) 'toUid': toUid,
              if (reportId != null && reportId.isNotEmpty) 'reportId': reportId,
              if (title != null && title.isNotEmpty) 'title': title,
              if (body != null && body.isNotEmpty) 'body': body,
              if (version != null && version.isNotEmpty) 'version': version,
              if (dedupeKey != null && dedupeKey.isNotEmpty)
                'dedupeKey': dedupeKey,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode >= 200 && response.statusCode < 300) return true;
      debugPrint(
        'Push worker refused $event: ${response.statusCode} '
        '${response.body}',
      );
      return false;
    } catch (error) {
      // Notifications are best effort; the report action already succeeded.
      debugPrint('Push worker unreachable for $event: $error');
      return false;
    }
  }
}
