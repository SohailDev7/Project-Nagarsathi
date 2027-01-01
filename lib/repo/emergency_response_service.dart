import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Result of a responder \"On My Way\" request (US-38 Stage 3).
class EmergencyOnMyWayResult {
  const EmergencyOnMyWayResult({
    required this.ok,
    this.duplicate = false,
    this.etaMinutes,
    this.responderRole,
    this.error,
  });

  final bool ok;

  /// True when this responder already marked On My Way for this report.
  final bool duplicate;

  /// Server-calculated estimate in minutes, when both locations were available.
  final int? etaMinutes;

  /// `ward_officer` or `field_worker`, as verified by the server.
  final String? responderRole;

  final String? error;

  bool get hasEta => etaMinutes != null && etaMinutes! > 0;

  /// User-facing confirmation. The ETA is always labelled as an estimate.
  String get confirmationMessage {
    if (duplicate) {
      return 'You already marked On My Way for this report.';
    }
    if (hasEta) {
      return 'On My Way sent. Estimated arrival: about $etaMinutes minutes. '
          'This is an estimate, not a guaranteed arrival time.';
    }
    return 'On My Way sent. Estimated arrival time is not available right now.';
  }

  String get errorMessage =>
      (error ?? '').trim().isNotEmpty
          ? error!.trim()
          : 'Could not send On My Way. Check your connection and try again.';
}

/// Sends the responder's \"On My Way\" action to the central worker.
///
/// The worker verifies the responder from the Firebase ID token, checks the
/// ward or worker assignment, records the audit entry, and notifies the
/// citizen. The client only supplies the report ID and its current GPS fix.
class EmergencyResponseService {
  const EmergencyResponseService({this.endpoint, this.client, this.idToken});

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

  Future<EmergencyOnMyWayResult> markOnMyWay({
    required String reportId,
    double? latitude,
    double? longitude,
  }) async {
    final id = reportId.trim();
    if (id.isEmpty) {
      return const EmergencyOnMyWayResult(
        ok: false,
        error: 'A valid report is required.',
      );
    }
    if (_base.isEmpty) {
      return const EmergencyOnMyWayResult(
        ok: false,
        error: 'Emergency response is not available right now.',
      );
    }

    String? token;
    try {
      token = idToken != null
          ? await idToken!()
          : await FirebaseAuth.instance.currentUser?.getIdToken();
    } catch (_) {
      token = null;
    }
    if (token == null || token.trim().isEmpty) {
      return const EmergencyOnMyWayResult(
        ok: false,
        error: 'Sign in again to respond.',
      );
    }

    final body = <String, Object?>{
      'reportId': id,
      if (latitude != null && longitude != null)
        'latitude': latitude,
      if (latitude != null && longitude != null)
        'longitude': longitude,
    };

    final http.Response response;
    try {
      response = await (client ?? http.Client())
          .post(
            Uri.parse('$_base/reports/emergency/on-my-way'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 12));
    } catch (error) {
      debugPrint('On My Way request failed: $error');
      return const EmergencyOnMyWayResult(
        ok: false,
        error:
            'Could not reach NagarSathi. Check your connection and try again.',
      );
    }

    Map<String, dynamic>? decoded;
    try {
      final parsed = jsonDecode(response.body);
      if (parsed is Map) decoded = Map<String, dynamic>.from(parsed);
    } catch (_) {
      decoded = null;
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final rawEta = decoded?['etaMinutes'];
      return EmergencyOnMyWayResult(
        ok: true,
        duplicate: decoded?['duplicate'] == true,
        etaMinutes: rawEta is num && rawEta > 0 ? rawEta.truncate() : null,
        responderRole: decoded?['responderRole'] is String
            ? (decoded!['responderRole'] as String).trim()
            : null,
      );
    }

    final message = decoded?['error'] is String
        ? (decoded!['error'] as String).trim()
        : '';
    return EmergencyOnMyWayResult(
      ok: false,
      error: message.isNotEmpty
          ? message
          : 'Could not send On My Way. Try again.',
    );
  }
}
