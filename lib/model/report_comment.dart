import 'package:cloud_firestore/cloud_firestore.dart';

/// One citizen's comment on a report.
///
/// Comments live under `reports/{reportId}/comments`, so they belong to the
/// report they discuss and can be read by any signed-in citizen.
class ReportComment {
  const ReportComment({
    required this.id,
    required this.reportId,
    required this.authorId,
    required this.body,
    required this.createdAt,
    this.authorName = '',
    this.authorUsername,
    this.authorPhotoUrl,
    this.authorAvatarColor,
  });

  final String id;
  final String reportId;

  /// Firebase UID of the citizen who wrote the comment.
  final String authorId;

  final String body;
  final DateTime createdAt;

  /// Author details copied onto the comment, so the feed reads one query
  /// instead of joining against the profile.
  final String authorName;
  final String? authorUsername;
  final String? authorPhotoUrl;
  final String? authorAvatarColor;

  /// `@handle` when the author has one.
  String? get handle {
    final raw = authorUsername?.trim() ?? '';
    if (raw.isEmpty) return null;
    return raw.startsWith('@') ? raw : '@$raw';
  }

  /// Name shown next to the comment, falling back to the handle.
  String displayName(String fallback) {
    final name = authorName.trim();
    if (name.isNotEmpty) return name;
    return handle ?? fallback;
  }

  /// Bold name in front of the body: the handle when there is one.
  String captionName(String fallback) => handle ?? displayName(fallback);

  bool isMine(String? uid) => uid != null && uid == authorId;

  Map<String, Object?> toJson() => {
    'authorId': authorId,
    'body': body,
    'createdAt': Timestamp.fromDate(createdAt),
    'authorName': authorName,
    'authorUsername': authorUsername,
    'authorPhotoUrl': authorPhotoUrl,
    'authorAvatarColor': authorAvatarColor,
  };

  static ReportComment? fromDocument(
    String reportId,
    String id,
    Map<String, dynamic> data,
  ) {
    final body = data['body'];
    final authorId = data['authorId'] ?? data['userId'];
    if (body is! String || body.trim().isEmpty) return null;
    if (authorId is! String || authorId.isEmpty) return null;

    final createdAt = switch (data['createdAt']) {
      final Timestamp value => value.toDate(),
      final String value => DateTime.tryParse(value),
      _ => null,
    };

    return ReportComment(
      id: id,
      reportId: reportId,
      authorId: authorId,
      body: body.trim(),
      createdAt: createdAt ?? DateTime.now(),
      authorName: data['authorName'] is String
          ? data['authorName'] as String
          : '',
      authorUsername: data['authorUsername'] is String
          ? data['authorUsername'] as String
          : null,
      authorPhotoUrl: data['authorPhotoUrl'] is String
          ? data['authorPhotoUrl'] as String
          : null,
      authorAvatarColor: data['authorAvatarColor'] is String
          ? data['authorAvatarColor'] as String
          : null,
    );
  }
}
