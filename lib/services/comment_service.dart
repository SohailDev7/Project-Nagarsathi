import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/report_comment.dart';

/// What a feed card shows under a post: how many comments it has and the two
/// newest, so the card can offer "View all 12 comments" without loading the
/// whole thread.
class CommentPreview {
  const CommentPreview({required this.count, required this.latest});

  final int count;

  /// The newest comments, oldest first.
  final List<ReportComment> latest;

  static const empty = CommentPreview(count: 0, latest: []);
}

/// Thrown when a comment cannot be written.
class CommentException implements Exception {
  const CommentException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Reads and writes report comments.
///
/// Comments are stored in `reports/{reportId}/comments`, so they are scoped to
/// the report and removed with it. The sheet keeps a live listener while it is
/// open; feed cards read a one-shot preview that is cached until the citizen
/// comments.
class CommentService {
  CommentService({FirebaseFirestore? firestore}) : _firestoreOverride = firestore;

  static final CommentService instance = CommentService();

  /// Longest comment the composer accepts, matching the Firestore rule.
  static const maxLength = 280;

  /// Newest comments shown under a feed card.
  static const previewCount = 2;

  final FirebaseFirestore? _firestoreOverride;
  final Map<String, CommentPreview> _previews = {};

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  String? get currentUserId {
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  CollectionReference<Map<String, dynamic>> comments(String reportId) =>
      _firestore.collection('reports').doc(reportId).collection('comments');

  /// Live comments for [reportId], oldest first so the thread reads like a
  /// conversation with the composer at the bottom.
  Stream<List<ReportComment>> watch(String reportId) {
    return comments(reportId)
        .orderBy('createdAt')
        .limit(300)
        .snapshots()
        .map(
          (snapshot) => [
            for (final doc in snapshot.docs)
              ?ReportComment.fromDocument(reportId, doc.id, doc.data()),
          ],
        );
  }

  /// The count and the newest comments for a feed card.
  Future<CommentPreview> preview(String reportId, {bool refresh = false}) async {
    final cached = _previews[reportId];
    if (cached != null && !refresh) return cached;

    try {
      final collection = comments(reportId);
      final newest = await collection
          .orderBy('createdAt', descending: true)
          .limit(previewCount)
          .get();
      final total = await collection.count().get();
      final latest = [
        for (final doc in newest.docs)
          ?ReportComment.fromDocument(reportId, doc.id, doc.data()),
      ];
      final preview = CommentPreview(
        count: total.count ?? latest.length,
        latest: latest.reversed.toList(growable: false),
      );
      _previews[reportId] = preview;
      return preview;
    } catch (_) {
      // A failed preview must never stop the feed from drawing.
      return cached ?? CommentPreview.empty;
    }
  }

  /// Writes a comment and returns it, so the sheet can show the same object
  /// before Firestore echoes it back.
  Future<ReportComment> add({
    required String reportId,
    required String body,
    required String authorName,
    String? authorUsername,
    String? authorPhotoUrl,
    String? authorAvatarColor,
  }) async {
    final uid = currentUserId;
    if (uid == null) {
      throw const CommentException('Sign in to comment on a report.');
    }
    final trimmed = body.trim();
    if (trimmed.isEmpty) {
      throw const CommentException('Write something first.');
    }
    if (trimmed.length > maxLength) {
      throw const CommentException('That comment is too long.');
    }

    final document = comments(reportId).doc();
    final comment = ReportComment(
      id: document.id,
      reportId: reportId,
      authorId: uid,
      body: trimmed,
      createdAt: DateTime.now(),
      authorName: authorName.trim(),
      authorUsername: authorUsername,
      authorPhotoUrl: authorPhotoUrl,
      authorAvatarColor: authorAvatarColor,
    );

    try {
      await document.set(comment.toJson());
    } on FirebaseException catch (error) {
      throw CommentException(
        error.message?.trim().isNotEmpty == true
            ? error.message!.trim()
            : 'Could not post that comment.',
      );
    }
    _previews.remove(reportId);
    return comment;
  }

  /// Removes one of this citizen's own comments.
  Future<void> delete(String reportId, String commentId) async {
    try {
      await comments(reportId).doc(commentId).delete();
    } on FirebaseException catch (error) {
      throw CommentException(
        error.message?.trim().isNotEmpty == true
            ? error.message!.trim()
            : 'Could not delete that comment.',
      );
    }
    _previews.remove(reportId);
  }

  /// Drops the cached preview, so the card reloads its count and previews.
  void invalidate(String reportId) => _previews.remove(reportId);
}
