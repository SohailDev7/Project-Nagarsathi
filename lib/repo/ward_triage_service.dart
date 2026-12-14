import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;

import '../model/civic_report.dart';
import '../model/ward_triage_decision.dart';
import 'firebase_bootstrap.dart';
import 'notification_sender.dart';

/// Reads live report snapshots for a ward and writes the ward office's triage
/// decisions; presentation state belongs to the staff feature's ViewModel.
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
    await FirebaseFirestore.instance.collection('reports').doc(reportId).update(
      {'status': status, 'updatedAt': FieldValue.serverTimestamp()},
    );
    unawaited(_notifyCitizen(reportId, status: status));
  }

  /// The ward takes the report in.
  Future<void> acceptReport({required String reportId}) async {
    final ward = await _wardOf(reportId);
    await _apply(reportId, {
      'status': SubmittedReport.statusAccepted,
      'acceptedAt': FieldValue.serverTimestamp(),
    });
    unawaited(
      _notifyCitizen(
        reportId,
        event: 'report_accepted',
        title: 'Ward accepted your report',
        body: '${_wardLabel(ward)} is now working on your report.',
      ),
    );
  }

  /// The ward refuses the report and tells the citizen the official reason.
  Future<void> rejectReport({
    required String reportId,
    required TriageRejectionReason reason,
    String? note,
  }) async {
    final ward = await _wardOf(reportId);
    final text = (note ?? '').trim();
    await _apply(reportId, {
      'status': SubmittedReport.statusRejected,
      'rejectionReason': reason.wire,
      'rejectionNote': text.isEmpty ? FieldValue.delete() : text,
      'rejectedAt': FieldValue.serverTimestamp(),
      'rejectedBy': fb.FirebaseAuth.instance.currentUser?.uid ?? '',
    });
    unawaited(
      _notifyCitizen(
        reportId,
        event: 'report_rejected',
        title: 'Report not accepted',
        body:
            '${_wardLabel(ward)} rejected your report. '
            'Reason: ${reason.label}. ${reason.citizenMessage}'
            '${text.isEmpty ? '' : ' Note: $text'}',
      ),
    );
  }

  /// Hands the report to another ward. The report leaves this ward's queue.
  Future<void> reassignReport({
    required String reportId,
    required int fromWard,
    required int toWard,
    required String note,
  }) async {
    final text = note.trim();
    if (text.length < kMinTransferNoteLength) {
      throw ArgumentError.value(
        note,
        'note',
        'The transfer note needs at least $kMinTransferNoteLength characters.',
      );
    }
    if (toWard == fromWard) {
      throw ArgumentError.value(toWard, 'toWard', 'Pick a different ward.');
    }
    await _apply(reportId, {
      'status': SubmittedReport.statusReported,
      'ward': toWard,
      'reassignedFromWard': fromWard,
      'transferNote': text,
      'reassignedAt': FieldValue.serverTimestamp(),
    });
    unawaited(
      _notifyCitizen(
        reportId,
        event: 'report_update',
        title: 'Report moved to another ward',
        body:
            'Ward $fromWard sent your report to Ward $toWard. '
            'Transfer note: $text',
      ),
    );
  }

  /// Puts a rejected report back in the ward queue.
  Future<void> reopenReport({required String reportId}) async {
    final ward = await _wardOf(reportId);
    await _apply(reportId, {
      'status': SubmittedReport.statusReported,
      'rejectionReason': FieldValue.delete(),
      'rejectionNote': FieldValue.delete(),
      'rejectedAt': FieldValue.delete(),
      'reopenedAt': FieldValue.serverTimestamp(),
    });
    unawaited(
      _notifyCitizen(
        reportId,
        event: 'report_update',
        title: 'Your report is open again',
        body:
            '${_wardLabel(ward)} reopened your report and will review it again.',
      ),
    );
  }

  Future<void> _apply(String reportId, Map<String, Object?> fields) async {
    if (!FirebaseBootstrap.isReady) {
      throw StateError('Firebase is not initialized.');
    }
    await FirebaseFirestore.instance.collection('reports').doc(reportId).update(
      {...fields, 'updatedAt': FieldValue.serverTimestamp()},
    );
  }

  Future<int?> _wardOf(String reportId) async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('reports')
          .doc(reportId)
          .get();
      final ward = doc.data()?['ward'];
      return ward is num ? ward.toInt() : null;
    } catch (_) {
      return null;
    }
  }

  static String _wardLabel(int? ward) =>
      ward == null ? 'Your ward office' : 'Ward $ward';

  /// Tells the reporter that the ward moved their case forward.
  Future<void> _notifyCitizen(
    String reportId, {
    String status = '',
    String? event,
    String? title,
    String? body,
  }) async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('reports')
          .doc(reportId)
          .get();
      final reporterId = (doc.data()?['reporterId'] as String?)?.trim() ?? '';
      if (reporterId.isEmpty) return;

      final resolvedEvent =
          event ??
          switch (status) {
            SubmittedReport.statusUnderReview ||
            SubmittedReport.statusAccepted ||
            SubmittedReport.statusAssigned => 'report_accepted',
            SubmittedReport.statusResolved => 'report_resolved',
            _ => 'report_update',
          };
      await const NotificationSender().send(
        event: resolvedEvent,
        toUid: reporterId,
        reportId: reportId,
        title: title,
        body: body,
      );
    } catch (_) {
      // The status write already succeeded; a missed notice is not fatal.
    }
  }
}
