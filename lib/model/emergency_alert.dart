import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';

/// One emergency responder alert (US-38).
///
/// The central worker sends these as data-only FCM messages to active
/// responder devices. The phone builds the loud notification and the alert
/// modal from this payload.
class EmergencyAlertPayload {
  const EmergencyAlertPayload({
    required this.reportId,
    this.trackingCode,
    this.category = '',
    this.severity = 'critical',
    this.latitude,
    this.longitude,
    this.title = 'EMERGENCY HAZARD',
    this.body = 'Emergency response needed.',
  });

  static const String typeKey = 'emergency_hazard';
  static const String localPrefix = 'emergency_alert:';

  final String reportId;
  final String? trackingCode;
  final String category;
  final String severity;

  /// Exact coordinate text as stored on the report, so the modal never rounds
  /// away the value that the citizen submitted.
  final String? latitude;
  final String? longitude;
  final String title;
  final String body;

  bool get hasLocation {
    final lat = double.tryParse(latitude ?? '');
    final lng = double.tryParse(longitude ?? '');
    return lat != null &&
        lng != null &&
        lat >= -90 &&
        lat <= 90 &&
        lng >= -180 &&
        lng <= 180;
  }

  String get coordinatesLabel =>
      hasLocation ? '${latitude!.trim()}, ${longitude!.trim()}' : '';

  /// Google Maps directions link for the exact hazard location.
  Uri? navigationUri({double? fallbackLatitude, double? fallbackLongitude}) {
    double? lat = double.tryParse(latitude ?? '');
    double? lng = double.tryParse(longitude ?? '');
    if ((lat == null || lng == null) &&
        fallbackLatitude != null &&
        fallbackLongitude != null) {
      lat = fallbackLatitude;
      lng = fallbackLongitude;
    }
    if (lat == null || lng == null) return null;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
    return Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': '$lat,$lng',
    });
  }

  /// True only for responder emergency pushes. The central worker always sets
  /// `emergency=1`; the `type` alone is not enough because the push-worker
  /// citizen confirmation uses the `emergency_hazard` event name.
  static bool isEmergencyData(Map<String, dynamic> data) {
    final flag = (data['emergency'] ?? '').toString().trim().toLowerCase();
    return flag == '1' || flag == 'true';
  }

  static EmergencyAlertPayload? tryParseData(
    Map<String, dynamic> data, {
    String? title,
    String? body,
  }) {
    if (!isEmergencyData(data)) return null;

    final reportId = (data['reportId'] ?? '').toString().trim();
    if (!RegExp(r'^[A-Za-z0-9_-]{3,128}$').hasMatch(reportId)) return null;

    String? clean(Object? value) {
      final text = value?.toString().trim() ?? '';
      return text.isEmpty ? null : text;
    }

    final cleanTitle = clean(title) ?? clean(data['title']);
    final cleanBody = clean(body) ?? clean(data['body']);

    return EmergencyAlertPayload(
      reportId: reportId,
      trackingCode: clean(data['trackingCode']),
      category: clean(data['category']) ?? '',
      severity: clean(data['severity']) ?? 'critical',
      latitude: clean(data['latitude']),
      longitude: clean(data['longitude']),
      title: cleanTitle ?? 'EMERGENCY HAZARD',
      body: cleanBody ?? 'Emergency response needed.',
    );
  }

  static EmergencyAlertPayload? fromRemoteMessage(RemoteMessage message) {
    final notificationTitle = (message.notification?.title ?? '').trim();
    final notificationBody = (message.notification?.body ?? '').trim();
    return tryParseData(
      Map<String, dynamic>.from(message.data),
      title: notificationTitle.isEmpty ? null : notificationTitle,
      body: notificationBody.isEmpty ? null : notificationBody,
    );
  }

  Map<String, Object?> toJson() => {
    'type': typeKey,
    'emergency': '1',
    'reportId': reportId,
    if (trackingCode != null) 'trackingCode': trackingCode,
    'category': category,
    'severity': severity,
    if (latitude != null) 'latitude': latitude,
    if (longitude != null) 'longitude': longitude,
    'title': title,
    'body': body,
  };

  String toLocalPayload() => '$localPrefix${jsonEncode(toJson())}';

  static EmergencyAlertPayload? tryParseLocalPayload(String? payload) {
    final text = payload?.trim() ?? '';
    if (!text.startsWith(localPrefix)) return null;
    try {
      final decoded = jsonDecode(text.substring(localPrefix.length));
      if (decoded is! Map) return null;
      return tryParseData(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }
}
