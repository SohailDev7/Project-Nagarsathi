import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;

import '../model/civic_report.dart';
import '../model/field_worker.dart';
import 'cloudinary_service.dart';
import 'firebase_bootstrap.dart';

/// Reads field worker accounts and the reports assigned to them.
class FieldWorkerService {
  const FieldWorkerService();

  static const String collection = 'field_workers';

  /// Most proof photos a worker may attach when marking a job resolved.
  static const int maxResolutionPhotos = 5;

  /// Finds an active worker account by worker ID, or null when none matches.
  Future<FieldWorker?> findActiveByWorkerId(String workerId) async {
    final clean = FieldWorker.normalizeId(workerId);
    if (clean.isEmpty || !FieldWorker.isValidId(clean)) return null;
    if (!FirebaseBootstrap.isReady) {
      throw StateError('Firebase is not initialized.');
    }
    // Any ward can assign a worker, so the lookup is not limited by ward.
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

  /// The assigned worker starts the job: status moves from Assigned to In
  /// Progress. Firestore rules allow only the assigned worker to do this.
  Future<void> startWork(String reportId) async {
    if (!FirebaseBootstrap.isReady) {
      throw StateError('Firebase is not initialized.');
    }
    await FirebaseFirestore.instance.collection('reports').doc(reportId).update({
      'status': SubmittedReport.statusInProgress,
      'inProgressAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// The assigned worker marks the job resolved with proof photos. The report
  /// closes right away; no ward approval step.
  Future<void> submitResolution({
    required String reportId,
    required String workerId,
    required List<Uint8List> photos,
    String? note,
    CloudinaryService? cloudinary,
  }) async {
    if (!FirebaseBootstrap.isReady) {
      throw StateError('Firebase is not initialized.');
    }
    if (photos.isEmpty) {
      throw ArgumentError.value(
        photos,
        'photos',
        'Add at least one photo of the finished work.',
      );
    }
    if (photos.length > maxResolutionPhotos) {
      throw ArgumentError.value(
        photos,
        'photos',
        'Add at most $maxResolutionPhotos photos.',
      );
    }
    final service = cloudinary ?? CloudinaryService.instance;
    final urls = <String>[];
    for (final bytes in photos) {
      final uploaded = await service.uploadReportPhoto(
        bytes,
        reportId: reportId,
      );
      urls.add(uploaded.url);
    }
    final text = (note ?? '').trim();
    await FirebaseFirestore.instance.collection('reports').doc(reportId).update({
      'status': SubmittedReport.statusResolved,
      'resolutionPhotos': urls,
      if (text.isNotEmpty) 'resolutionNote': text,
      'resolvedByWorkerId': workerId,
      'resolvedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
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
