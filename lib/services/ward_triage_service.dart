import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/civic_report.dart';
import 'firebase_bootstrap.dart';
import 'notification_sender.dart';

/// Reads live report snapshots for a ward; presentation state belongs to the
/// staff feature's ViewModel.
class WardTriageService {
  const WardTriageService();

  Stream<List<SubmittedReport>>? watchWardReports(int? wardNumber) {
    if (!FirebaseBootstrap.isReady || wardNumber == null) return null;

    return FirebaseFirestore.instance
        .collection('reports')
        .where('ward', isEqualTo: wardNumber)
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
            if (report != null) reports.add(report);
          }
          return reports;
        });
  }

  /// Advances a citizen report's triage status in Firestore (US-21).
  Future<void> updateReportStatus({
    required String reportId,
    required String status,
  }) async {
    if (!FirebaseBootstrap.isReady) {
      throw StateError('Firebase is not initialized.');
    }
    const allowed = <String>{
      SubmittedReport.statusUnderReview,
      SubmittedReport.statusAssigned,
      SubmittedReport.statusResolved,
    };
    if (!allowed.contains(status)) {
      throw ArgumentError.value(status, 'status', 'Unsupported triage status.');
    }
    await FirebaseFirestore.instance.collection('reports').doc(reportId).update({
      'status': status,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    unawaited(_notifyCitizen(reportId, status));
  }

  /// Tells the reporter that the ward moved their case forward.
  Future<void> _notifyCitizen(String reportId, String status) async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('reports')
          .doc(reportId)
          .get();
      final reporterId = (doc.data()?['reporterId'] as String?)?.trim() ?? '';
      if (reporterId.isEmpty) return;

      final event = switch (status) {
        SubmittedReport.statusUnderReview ||
        SubmittedReport.statusAssigned => 'report_accepted',
        SubmittedReport.statusResolved => 'report_resolved',
        _ => 'report_update',
      };
      await const NotificationSender().send(
        event: event,
        toUid: reporterId,
        reportId: reportId,
      );
    } catch (_) {
      // The status write already succeeded; a missed notice is not fatal.
    }
  }
}
