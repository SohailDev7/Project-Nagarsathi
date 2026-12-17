import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../model/app_notification.dart';

/// Reads and updates this citizen's own notification history (US-27 Phase 5).
///
/// Rows live in `users/{uid}/notifications` and are written only by the
/// trusted Worker. The app can read its own rows and change `read` to true;
/// Firestore rules refuse any create, delete or other field change.
class NotificationHistoryService {
  const NotificationHistoryService({this.firestore});

  /// Injectable for tests; production uses the app-wide instance.
  final FirebaseFirestore? firestore;

  FirebaseFirestore get _db => firestore ?? FirebaseFirestore.instance;

  static const String collection = 'notifications';
  static const int historyLimit = 50;

  /// The signed-in citizen uid, or null when Firebase is unavailable.
  static String? currentUid() {
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  /// Newest notifications first.
  Stream<List<ReportNotification>> watch(String uid) {
    return _db
        .collection('users')
        .doc(uid)
        .collection(collection)
        .orderBy('createdAt', descending: true)
        .limit(historyLimit)
        .snapshots()
        .map(parseSnapshot);
  }

  /// Converts a snapshot into models, newest first. Bad rows are dropped.
  static List<ReportNotification> parseSnapshot(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) {
    final items = <ReportNotification>[];
    for (final doc in snapshot.docs) {
      final parsed = ReportNotification.tryFromMap(doc.id, doc.data());
      if (parsed != null) items.add(parsed);
    }
    items.sort((a, b) {
      final left = a.createdAt;
      final right = b.createdAt;
      if (left == null && right == null) return 0;
      if (left == null) return 1;
      if (right == null) return -1;
      return right.compareTo(left);
    });
    return items;
  }

  /// Marks one notification as read. Only the `read` flag is sent, which is
  /// the single change the security rules accept.
  Future<void> markRead(String uid, String notificationId) async {
    await _db
        .collection('users')
        .doc(uid)
        .collection(collection)
        .doc(notificationId)
        .update({'read': true});
  }

  /// Marks every unread notification of this citizen as read.
  Future<void> markAllRead(String uid) async {
    final snapshot = await _db
        .collection('users')
        .doc(uid)
        .collection(collection)
        .where('read', isEqualTo: false)
        .get();
    if (snapshot.docs.isEmpty) return;
    final batch = _db.batch();
    for (final doc in snapshot.docs) {
      batch.update(doc.reference, {'read': true});
    }
    await batch.commit();
  }
}
