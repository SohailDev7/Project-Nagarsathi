import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../model/report_comment.dart';
import 'anonymous_identity_service.dart';
import 'notification_sender.dart';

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
  ///
  /// Each emission refreshes the authors' current public profiles, so a photo
  /// changed after a comment was written still shows on that older comment.
  Stream<List<ReportComment>> watch(String reportId) {
    return comments(reportId)
        .orderBy('createdAt')
        .limit(300)
        .snapshots()
        .asyncMap((snapshot) async {
          final loaded = [
            for (final doc in snapshot.docs)
              ?ReportComment.fromDocument(reportId, doc.id, doc.data()),
          ];
          return _withCurrentAuthors(loaded);
        });
  }

  /// Replaces the author details a comment copied when it was posted with the
  /// author's current public profile.
  ///
  /// A comment stores the writer's name, handle, photo and colour, so a citizen
  /// who changes their avatar later would otherwise leave every older comment
  /// on the previous picture. `public_profiles` mirrors only those public
  /// fields and any signed-in citizen may read it, so a thread costs one
  /// chunked query instead of one read per comment.
  Future<List<ReportComment>> _withCurrentAuthors(
    List<ReportComment> comments,
  ) async {
    if (comments.isEmpty) return comments;

    // Anonymous comments must never be refreshed from the public profile,
    // or the author's real name and photo would return to the thread.
    final uids = <String>{
      for (final comment in comments)
        if (!comment.isAnonymous) comment.authorId,
    }.toList(growable: false);
    if (uids.isEmpty) return comments;
    final profiles = <String, Map<String, dynamic>>{};
    for (var start = 0; start < uids.length; start += 10) {
      final end = start + 10 < uids.length ? start + 10 : uids.length;
      try {
        final snapshot = await _firestore
            .collection('public_profiles')
            .where(FieldPath.documentId, whereIn: uids.sublist(start, end))
            .get();
        for (final doc in snapshot.docs) {
          profiles[doc.id] = doc.data();
        }
      } catch (_) {
        // Offline or rules refuse the lookup: keep what the comment stored.
      }
    }
    if (profiles.isEmpty) return comments;

    return [
      for (final comment in comments)
        _withCurrentAuthor(comment, profiles[comment.authorId]),
    ];
  }

  ReportComment _withCurrentAuthor(
    ReportComment comment,
    Map<String, dynamic>? data,
  ) {
    if (data == null || comment.isAnonymous) return comment;
    final name = (data['name'] as String?)?.trim() ?? '';
    final username = (data['username'] as String?)?.trim() ?? '';
    final photoUrl = (data['photoUrl'] as String?)?.trim() ?? '';
    final avatarColor = (data['avatarColor'] as String?)?.trim() ?? '';
    if (name.isEmpty &&
        username.isEmpty &&
        photoUrl.isEmpty &&
        avatarColor.isEmpty) {
      return comment;
    }
    return ReportComment(
      id: comment.id,
      reportId: comment.reportId,
      authorId: comment.authorId,
      body: comment.body,
      createdAt: comment.createdAt,
      authorName: name.isEmpty ? comment.authorName : name,
      authorUsername: username.isEmpty ? comment.authorUsername : username,
      authorPhotoUrl: photoUrl.isEmpty ? comment.authorPhotoUrl : photoUrl,
      authorAvatarColor: avatarColor.isEmpty
          ? comment.authorAvatarColor
          : avatarColor,
      isAnonymous: comment.isAnonymous,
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
    bool isAnonymous = false,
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
    // US-35: an anonymous comment stores no author fields at all. The backend
    // seals the identity and returns a keyed tag the author can use later.
    AnonymousIdentity? identity;
    if (isAnonymous) {
      try {
        identity = await AnonymousIdentityService.instance.issue(
          kind: 'comment',
          id: document.id,
          reportId: reportId,
        );
      } on AnonymousIdentityException catch (error) {
        throw CommentException(error.message);
      }
    }
    final comment = ReportComment(
      id: document.id,
      reportId: reportId,
      authorId: isAnonymous ? '' : uid,
      body: trimmed,
      createdAt: DateTime.now(),
      authorName: isAnonymous ? '' : authorName.trim(),
      authorUsername: isAnonymous ? null : authorUsername,
      authorPhotoUrl: isAnonymous ? null : authorPhotoUrl,
      authorAvatarColor: isAnonymous ? null : authorAvatarColor,
      isAnonymous: isAnonymous,
      identityTag: identity?.tag,
    );

    try {
      await document.set(comment.toJson(identityCipher: identity?.cipher));
    } on FirebaseException catch (error) {
      throw CommentException(
        error.message?.trim().isNotEmpty == true
            ? error.message!.trim()
            : 'Could not post that comment.',
      );
    }
    unawaited(_notifyReportAuthor(reportId, comment.id));
    _previews.remove(reportId);
    return comment;
  }

  /// Tells the reporter that someone commented, unless they wrote it.
  Future<void> _notifyReportAuthor(String reportId, String commentId) async {
    try {
      final doc = await _firestore
          .collection('reports')
          .doc(reportId)
          .get();
      final authorId = (doc.data()?['reporterId'] as String?)?.trim() ?? '';
      if (authorId.isEmpty || authorId == currentUserId) return;
      await const NotificationSender().send(
        event: 'report_comment',
        toUid: authorId,
        reportId: reportId,
        dedupeKey: 'report_comment_$commentId',
      );
    } catch (_) {
      // The comment is already saved; a missed notice is not fatal.
    }
  }

  /// Removes one of this citizen's own comments.
  ///
  /// An anonymous comment has no author UID for Firestore rules to check, so
  /// its owner is proved through the backend with the keyed identity tag.
  Future<void> delete(
    String reportId,
    String commentId, {
    bool isAnonymous = false,
  }) async {
    if (isAnonymous) {
      try {
        await AnonymousIdentityService.instance.deleteAnonymousComment(
          reportId: reportId,
          commentId: commentId,
        );
      } on AnonymousIdentityException catch (error) {
        throw CommentException(error.message);
      }
    } else {
      try {
        await comments(reportId).doc(commentId).delete();
      } on FirebaseException catch (error) {
        throw CommentException(
          error.message?.trim().isNotEmpty == true
              ? error.message!.trim()
              : 'Could not delete that comment.',
        );
      }
    }
    _previews.remove(reportId);
  }

  /// Drops the cached preview, so the card reloads its count and previews.
  void invalidate(String reportId) => _previews.remove(reportId);
}
