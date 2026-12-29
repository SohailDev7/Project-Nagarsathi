import 'package:cloud_firestore/cloud_firestore.dart';

import '../model/department_qa_event.dart';
import 'firebase_bootstrap.dart';

/// Reads the department quality assurance log written by the central worker.
/// Super admins read; clients never write (enforced by Firestore rules).
class DepartmentQaService {
  DepartmentQaService._();

  static final DepartmentQaService instance = DepartmentQaService._();

  static const collection = 'department_qa';

  /// Newest dispute events first. Returns an empty list when Firebase is not
  /// ready or the read is refused, so the console still opens.
  Future<List<DepartmentQaEvent>> loadEvents({int limit = 100}) async {
    if (!FirebaseBootstrap.isReady) return const [];
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection(collection)
          .orderBy('createdAt', descending: true)
          .limit(limit)
          .get();
      return [
        for (final doc in snapshot.docs)
          ?DepartmentQaEvent.tryFromMap(doc.id, doc.data()),
      ];
    } catch (_) {
      return const [];
    }
  }
}
