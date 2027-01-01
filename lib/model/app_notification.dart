import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';

/// The kind of event behind one in-app notification.
enum AppNotificationType {
  submitted('report_submitted'),
  accepted('report_accepted'),
  rejected('report_rejected'),
  resolved('report_resolved'),
  comment('report_comment'),
  update('app_update'),
  general('general');

  const AppNotificationType(this.key);

  final String key;

  static AppNotificationType fromKey(String? key) {
    final normalized = (key ?? '').trim().toLowerCase();
    for (final value in values) {
      if (value.key == normalized) return value;
    }
    return AppNotificationType.general;
  }
}

/// One message shown in the notification bell. Messages live on the phone only.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    required this.createdAt,
    this.read = false,
    this.reportId,
    this.version,
  });

  final String id;
  final AppNotificationType type;
  final String title;
  final String body;
  final DateTime createdAt;
  final bool read;

  /// Report this message is about, when there is one.
  final String? reportId;

  /// Release version for [AppNotificationType.update].
  final String? version;

  bool get isUpdate => type == AppNotificationType.update;

  AppNotification copyWith({bool? read}) {
    return AppNotification(
      id: id,
      type: type,
      title: title,
      body: body,
      createdAt: createdAt,
      read: read ?? this.read,
      reportId: reportId,
      version: version,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'type': type.key,
      'title': title,
      'body': body,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'read': read,
      if (reportId != null) 'reportId': reportId,
      if (version != null) 'version': version,
    };
  }

  static AppNotification? fromJson(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString();
    final title = (json['title'] ?? '').toString();
    if (id.isEmpty || title.isEmpty) return null;
    return AppNotification(
      id: id,
      type: AppNotificationType.fromKey(json['type'] as String?),
      title: title,
      body: (json['body'] ?? '').toString(),
      createdAt:
          DateTime.tryParse((json['createdAt'] ?? '').toString())?.toLocal() ??
          DateTime.now(),
      read: json['read'] == true,
      reportId: (json['reportId'] as String?)?.trim().isEmpty == false
          ? (json['reportId'] as String).trim()
          : null,
      version: (json['version'] as String?)?.trim().isEmpty == false
          ? (json['version'] as String).trim()
          : null,
    );
  }

  /// Builds a notification from an incoming FCM data message.
  ///
  /// [fallbackTitle] and [fallbackBody] are used when the payload has no text,
  /// so a malformed message still lands in the bell with a readable line.
  static AppNotification fromPushData(
    Map<String, dynamic> data, {
    required String id,
    String fallbackTitle = 'NagarSathi',
    String fallbackBody = 'You have a new update.',
  }) {
    final type = AppNotificationType.fromKey(data['type'] as String?);
    final title = (data['title'] ?? '').toString().trim();
    final body = (data['body'] ?? '').toString().trim();
    final createdRaw = (data['createdAt'] ?? '').toString().trim();
    final createdAt = DateTime.tryParse(createdRaw)?.toLocal();

    return AppNotification(
      id: id,
      type: type,
      title: title.isEmpty ? fallbackTitle : title,
      body: body.isEmpty ? fallbackBody : body,
      createdAt: createdAt ?? DateTime.now(),
      reportId: (data['reportId'] as String?)?.trim().isEmpty == false
          ? (data['reportId'] as String).trim()
          : null,
      version: (data['version'] as String?)?.trim().isEmpty == false
          ? (data['version'] as String).trim()
          : null,
    );
  }
}

/// Notification type keys shared with the Worker FCM payloads (US-27).
const String reportStatusNotificationType = 'report_status';
const String reportCommentNotificationType = 'report_comment';
const String reportStatusSupporterNotificationType = 'report_status_supporter';
const String reportCommentSupporterNotificationType =
    'report_comment_supporter';
const String emergencyOnWayNotificationType = 'emergency_on_way';

/// Status update for a report the citizen follows with "Notify me".
const String reportStatusWatcherNotificationType = 'report_status_watcher';

/// In-app warning written by moderation when a report is flagged as spam,
/// false or abusive. The same row offers the author a dispute action.
const String reportModerationNotificationType = 'moderation_warning';

// Older push-worker events carry a status slug as the type. They still open a
// report timeline and use the same report notification pipeline.
const Map<String, String> _reportTypeAliases = {
  'report_update': reportStatusNotificationType,
  'report_resolved': reportStatusNotificationType,
  'report_accepted': reportStatusNotificationType,
  'report_rejected': reportStatusNotificationType,
  'report_submitted': reportStatusNotificationType,
};

String _canonicalReportType(String raw) => _reportTypeAliases[raw] ?? raw;

const Set<String> _reportNotificationTypes = {
  reportStatusNotificationType,
  reportCommentNotificationType,
  reportStatusSupporterNotificationType,
  reportCommentSupporterNotificationType,
  reportStatusWatcherNotificationType,
  emergencyOnWayNotificationType,
};

/// Same shape the Worker enforces for a report id.
final RegExp _reportIdPattern = RegExp(r'^[A-Za-z0-9_-]{3,128}$');

bool isReportNotificationType(Object? value) {
  final type = (value ?? '').toString().trim().toLowerCase();
  return _reportNotificationTypes.contains(type);
}

bool _isValidReportId(String value) => _reportIdPattern.hasMatch(value);

String? _clean(Object? value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

/// A report notification taken from an FCM message or a stored history row.
///
/// Only the routing keys are kept. The build refuses a payload whose type is
/// unknown or whose report id is missing or malformed, so a bad push can never
/// open an arbitrary screen.
class ReportNotificationPayload {
  const ReportNotificationPayload({
    required this.type,
    required this.reportId,
    this.trackingCode,
    this.commentId,
    this.title,
    this.body,
    this.notificationId,
    this.status,
    this.phase,
  });

  final String type;
  final String reportId;
  final String? trackingCode;
  final String? commentId;
  final String? title;
  final String? body;

  /// Server history row id for this event, when the push carries one. The
  /// phone's local bell uses it so the row merges with server history.
  final String? notificationId;
  final String? status;
  final String? phase;

  bool get isComment =>
      type == reportCommentNotificationType ||
      type == reportCommentSupporterNotificationType;

  bool get isSupporter =>
      type == reportStatusSupporterNotificationType ||
      type == reportCommentSupporterNotificationType;

  static ReportNotificationPayload? tryParseData(
    Map<String, dynamic> data, {
    String? title,
    String? body,
  }) {
    final rawType = _clean(data['type']);
    if (rawType == null) return null;
    final type = _canonicalReportType(rawType.toLowerCase());
    if (!_reportNotificationTypes.contains(type)) return null;

    final reportId = _clean(data['reportId']) ?? '';
    if (!_isValidReportId(reportId)) return null;

    return ReportNotificationPayload(
      type: type,
      reportId: reportId,
      trackingCode: _clean(data['trackingCode']),
      commentId: _clean(data['commentId']),
      title: _clean(title),
      body: _clean(body),
      notificationId: _clean(data['notificationId']),
      status: _clean(data['status']),
      phase: _clean(data['phase']),
    );
  }

  /// Prefix used by the local foreground notification payload.
  static const String localPrefix = 'report_update:';

  String toLocalPayload() =>
      '$localPrefix${jsonEncode({
        'type': type,
        'reportId': reportId,
        if (trackingCode != null) 'trackingCode': trackingCode,
        if (commentId != null) 'commentId': commentId,
        if (title != null) 'title': title,
        if (body != null) 'body': body,
        if (notificationId != null) 'notificationId': notificationId,
        if (status != null) 'status': status,
        if (phase != null) 'phase': phase,
      })}';

  static ReportNotificationPayload? tryParseLocalPayload(String? payload) {
    final text = payload?.trim() ?? '';
    if (!text.startsWith(localPrefix)) return null;
    try {
      final decoded = jsonDecode(text.substring(localPrefix.length));
      if (decoded is! Map) return null;
      return tryParseData(
        Map<String, dynamic>.from(decoded),
        title: _clean(decoded['title']),
        body: _clean(decoded['body']),
      );
    } catch (_) {
      return null;
    }
  }
}

/// One row in `users/{uid}/notifications` (US-27 server history).
///
/// Kept separate from the local bell [AppNotification] model so teammate code
/// and existing local notifications stay unchanged.
class ReportNotification {
  const ReportNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.type,
    required this.reportId,
    required this.trackingCode,
    required this.read,
    required this.createdAt,
    this.commentId,
    this.status,
    this.canDispute = false,
    this.canAppeal = false,
    this.disputeStatus,
    this.moderationReason,
    this.disputeReason,
    this.disputeNote,
    this.holdUntil,
  });

  final String id;
  final String title;
  final String body;
  final String type;
  final String reportId;
  final String trackingCode;
  final bool read;
  final DateTime? createdAt;
  final String? commentId;

  /// Report status slug carried by the server notification row, when present.
  final String? status;

  /// True when the warning row carries a dispute action for the author.
  final bool canDispute;

  /// True when an upheld flag can still be appealed once.
  final bool canAppeal;

  /// `none`, `pending`, `resolved` or `upheld`.
  final String? disputeStatus;

  /// `spam`, `false` or `abusive` when written by moderation.
  final String? moderationReason;

  /// Preset reason picked by the admin (outcome) or the author (dispute).
  final String? disputeReason;

  /// Optional note the admin wrote with the outcome.
  final String? disputeNote;

  /// When the 7-day hold ends and the report is auto-deleted.
  final DateTime? holdUntil;

  bool get isUnread => !read;

  /// True for a moderation warning or outcome row.
  bool get isModerationWarning => type == reportModerationNotificationType;

  /// True while the author may still press Dispute on this warning.
  bool get canDisputeNow =>
      isModerationWarning &&
      canDispute &&
      (disputeStatus == null || disputeStatus!.trim().isEmpty || disputeStatus == 'none');

  /// True while the author's dispute waits for an admin decision.
  bool get hasPendingDispute => disputeStatus == 'pending';

  /// True when an admin accepted the dispute and restored the report.
  bool get disputeAccepted => disputeStatus == 'resolved';

  /// True when an admin upheld the flag after a dispute.
  bool get disputeUpheld => disputeStatus == 'upheld';

  /// True when the author can still send one appeal on this notice.
  bool get canAppealNow =>
      isModerationWarning && canAppeal && disputeUpheld;

  /// True when this notification can open a report timeline.
  bool get hasReport =>
      isReportNotificationType(type) &&
      reportId.isNotEmpty &&
      _isValidReportId(reportId);

  /// The routing payload for a tap, or null when the row has no valid report.
  ReportNotificationPayload? toPayload() {
    if (!hasReport) return null;
    return ReportNotificationPayload(
      type: type,
      reportId: reportId,
      trackingCode: trackingCode.isEmpty ? null : trackingCode,
      commentId: commentId,
      title: title.isEmpty ? null : title,
      body: body.isEmpty ? null : body,
      status: status,
    );
  }

  ReportNotification copyWith({
    bool? read,
    String? disputeStatus,
    String? status,
  }) =>
      ReportNotification(
        id: id,
        title: title,
        body: body,
        type: type,
        reportId: reportId,
        trackingCode: trackingCode,
        read: read ?? this.read,
        createdAt: createdAt,
        commentId: commentId,
        status: status ?? this.status,
        canDispute: canDispute,
        canAppeal: canAppeal,
        disputeStatus: disputeStatus ?? this.disputeStatus,
        moderationReason: moderationReason,
        disputeReason: disputeReason,
        disputeNote: disputeNote,
        holdUntil: holdUntil,
      );

  /// Reads a stored history row. Rows with no title and no body are dropped.
  static ReportNotification? tryFromMap(String id, Map<String, dynamic> data) {
    if (id.trim().isEmpty) return null;
    final title = _clean(data['title']) ?? '';
    final body = _clean(data['body']) ?? '';
    if (title.isEmpty && body.isEmpty) return null;

    final rawReportId = _clean(data['reportId']) ?? '';
    final rawType = _canonicalReportType(
      (_clean(data['type']) ?? '').toLowerCase(),
    );
    final createdAt = _dateTime(data['createdAt']);

    return ReportNotification(
      id: id.trim(),
      title: title,
      body: body,
      type: rawType,
      reportId: _isValidReportId(rawReportId) ? rawReportId : '',
      trackingCode: _clean(data['trackingCode']) ?? '',
      read: data['read'] == true,
      createdAt: createdAt,
      commentId: _clean(data['commentId']),
      status: _clean(data['status']),
      canDispute: data['canDispute'] == true,
      canAppeal: data['canAppeal'] == true,
      disputeStatus: _clean(data['disputeStatus']),
      moderationReason: _clean(data['moderationReason']),
      disputeReason: _clean(data['disputeReason']),
      disputeNote: _clean(data['disputeNote']),
      holdUntil: _dateTime(data['holdUntil']),
    );
  }

  static DateTime? _dateTime(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value.trim());
    return null;
  }
}
