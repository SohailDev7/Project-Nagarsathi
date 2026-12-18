import 'package:cloud_firestore/cloud_firestore.dart';

/// One official comment a ward officer added to a report (US-27 Phase 3).
///
/// Official comments live in `reports/{reportId}/official_comments`. Only the
/// trusted worker writes them; this model only reads the stored fields.
class OfficialComment {
  const OfficialComment({
    required this.id,
    required this.authorName,
    required this.text,
    required this.createdAt,
  });

  final String id;
  final String authorName;
  final String text;
  final DateTime createdAt;

  /// Builds a comment from Firestore data, or null when a needed field is
  /// missing or unreadable. Bad rows are dropped instead of shown with a
  /// guessed value.
  static OfficialComment? tryFromMap(String id, Map<String, dynamic> data) {
    final text = _text(data['text']);
    final createdAt = _dateTime(data['createdAt']);
    if (text == null || createdAt == null) return null;
    return OfficialComment(
      id: id,
      authorName: _text(data['authorName']) ?? 'Ward Officer',
      text: text,
      createdAt: createdAt,
    );
  }

  static String? _text(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static DateTime? _dateTime(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value.trim());
    return null;
  }
}
