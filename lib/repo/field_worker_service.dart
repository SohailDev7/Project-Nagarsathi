import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;

import '../model/civic_report.dart';
import '../model/field_worker.dart';
import 'firebase_bootstrap.dart';

/// Reads field worker accounts and the reports assigned to them.
class FieldWorkerService {
  const FieldWorkerService();

  static const String collection = 'field_workers';

  /// Finds an active worker account by worker ID, or null when none matches.
  Future<FieldWorker?> findActiveByWorkerId(String workerId) async {
    final clean = FieldWorker.normalizeId(workerId);
    if (clean.isEmpty || !FieldWorker.isValidId(clean)) return null;
    if (!FirebaseBootstrap.isReady) {
      throw StateError('Firebase is not initialized.');
    }
    final snapshot = await FirebaseFirestore.instance
        .collection(collection)
        .where('workerIdLower', isEqualTo: clean.toLowerCase())
        .limit(1)
        .get();
    if (snapshot.docs.isEmpty) return null;
    final doc = snapshot.docs.first;
    final worker = FieldWorker.fromFirestore(doc.data(), id: doc.id);
    return worker.active ? worker : null;
  }

  /// Loads the signed-in worker's own account, or null when unavailable.
  Future<FieldWorker?> loadCurrentWorker() async {
    if (!FirebaseBootstrap.isReady) return null;
    final user = fb.FirebaseAuth.instance.currentUser;
    if (user == null) return null;
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection(collection)
          .doc(user.uid)
          .get();
      if (snapshot.exists) {
        return FieldWorker.fromFirestore(snapshot.data() ?? {}, id: user.uid);
      }
    } catch (_) {
      // Fall through to the email lookup below.
    }
    final email = user.email?.trim().toLowerCase();
    if (email == null || email.isEmpty) return null;
    try {
      final query = await FirebaseFirestore.instance
          .collection(collection)
          .where('emailLower', isEqualTo: email)
          .limit(1)
          .get();
      if (query.docs.isEmpty) return null;
      final doc = query.docs.first;
      return FieldWorker.fromFirestore(doc.data(), id: doc.id);
    } catch (_) {
      return null;
    }
  }

  /// Live list of reports assigned to [workerId], newest first.
  Stream<List<SubmittedReport>> watchWorkerReports(String workerId) {
    return FirebaseFirestore.instance
        .collection('reports')
        .where('assignedWorkerId', isEqualTo: workerId)
        .snapshots()
        .map((snapshot) {
          final reports = <SubmittedReport>[];
          for (final doc in snapshot.docs) {
            final raw = Map<String, dynamic>.from(doc.data())..['id'] = doc.id;
            for (final field in ['createdAt', 'updatedAt']) {
              if (raw[field] is Timestamp) {
                raw[field] = (raw[field] as Timestamp)
                    .toDate()
                    .toUtc()
                    .toIso8601String();
              }
            }
            final report = SubmittedReport.tryFromJson(raw);
            if (report != null && !report.isCancelled) reports.add(report);
          }
          reports.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return reports;
        });
  }
}
