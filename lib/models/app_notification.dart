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
