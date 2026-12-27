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
    this.isAnonymous = false,
    this.identityTag,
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

  /// True when the citizen posted this comment anonymously (US-35).
  final bool isAnonymous;

  /// Keyed pseudonym stored on an anonymous comment instead of the author UID.
  final String? identityTag;

  /// `@handle` when the author has one.
  String? get handle {
    if (isAnonymous) return null;
    final raw = authorUsername?.trim() ?? '';
    if (raw.isEmpty) return null;
    return raw.startsWith('@') ? raw : '@$raw';
  }

  /// Name shown next to the comment, falling back to the handle.
  String displayName(String fallback) {
    if (isAnonymous) return fallback;
    final name = authorName.trim();
    if (name.isNotEmpty) return name;
    return handle ?? fallback;
  }

  /// Bold name in front of the body: the handle when there is one.
  String captionName(String fallback) => handle ?? displayName(fallback);

  /// Whether the signed-in citizen wrote this comment. An anonymous comment
  /// has no UID, so ownership is checked with the keyed identity [ownerTag].
  bool isMine(String? uid, {String? ownerTag}) {
    if (isAnonymous) {
      return ownerTag != null &&
          ownerTag.isNotEmpty &&
          ownerTag == identityTag;
    }
    return uid != null && uid == authorId;
  }

  /// The document written for a new comment. An anonymous comment omits every
  /// author field and carries the encrypted identity instead.
  Map<String, Object?> toJson({String? identityCipher}) {
    if (isAnonymous) {
      return {
        'body': body,
        'createdAt': Timestamp.fromDate(createdAt),
        'isAnonymous': true,
        'identityTag': ?identityTag,
        'identityCipher': ?identityCipher,
      };
    }
    return {
      'authorId': authorId,
      'body': body,
      'createdAt': Timestamp.fromDate(createdAt),
      'authorName': authorName,
      'authorUsername': authorUsername,
      'authorPhotoUrl': authorPhotoUrl,
      'authorAvatarColor': authorAvatarColor,
      'isAnonymous': false,
    };
  }

  static ReportComment? fromDocument(
    String reportId,
    String id,
    Map<String, dynamic> data,
  ) {
    final body = data['body'];
    final anonymous = data['isAnonymous'] == true;
    final rawAuthor = data['authorId'] ?? data['userId'];
    if (body is! String || body.trim().isEmpty) return null;
    if (!anonymous && (rawAuthor is! String || rawAuthor.isEmpty)) return null;
    final authorId = rawAuthor is String ? rawAuthor : '';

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
      authorName: anonymous || data['authorName'] is! String
          ? ''
          : data['authorName'] as String,
      authorUsername:
          anonymous || data['authorUsername'] is! String
          ? null
          : data['authorUsername'] as String,
      authorPhotoUrl:
          anonymous || data['authorPhotoUrl'] is! String
          ? null
          : data['authorPhotoUrl'] as String,
      authorAvatarColor:
          anonymous || data['authorAvatarColor'] is! String
          ? null
          : data['authorAvatarColor'] as String,
      isAnonymous: anonymous,
      identityTag: data['identityTag'] is String
          ? data['identityTag'] as String
          : null,
    );
  }
}
