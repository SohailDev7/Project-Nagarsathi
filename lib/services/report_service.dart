import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/civic_report.dart';
import 'cloudinary_service.dart';

/// Result of one filing: the stored report and whether it is still waiting on
/// the device for a connection.
class ReportOutcome {
  const ReportOutcome({required this.report, required this.queued});

  final SubmittedReport report;

  /// True when the report was kept in the on-device queue instead of being
  /// written to Firestore.
  final bool queued;
}

/// Files citizen reports and keeps an unfinished draft on the device.
///
/// Filing never loses work: the wizard writes its draft after every change, and
/// a submission that cannot reach Cloudinary or Firestore is moved to a local
/// queue that [flushPending] sends once a connection and an account exist.
class ReportService {
  ReportService({CloudinaryService? cloudinary})
    : _cloudinary = cloudinary ?? CloudinaryService.instance;

  static final ReportService instance = ReportService();

  /// SharedPreferences key holding the in-progress wizard draft.
  static const draftKey = 'report_draft_v1';

  /// SharedPreferences key holding submissions that still need a connection.
  static const queueKey = 'pending_reports_v1';

  final CloudinaryService _cloudinary;

  Future<ReportDraft?> loadDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(draftKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      final draft = ReportDraft.tryFromJson(decoded);
      if (draft == null || draft.isEmpty) return null;
      return draft;
    } catch (_) {
      return null;
    }
  }

  /// Persists the draft; an empty draft clears the stored copy instead.
  Future<void> saveDraft(ReportDraft draft) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (draft.isEmpty) {
        await prefs.remove(draftKey);
        return;
      }
      await prefs.setString(draftKey, jsonEncode(draft.toJson()));
    } catch (_) {
      // A draft that cannot be written must not break the wizard.
    }
  }

  Future<void> clearDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(draftKey);
    } catch (_) {}
  }

  /// Submits a finished draft.
  ///
  /// When the device is offline, signed out, or a service rejects the write,
  /// the report is queued on the device and returned with `queued: true`
  /// instead of failing the filing.
  Future<ReportOutcome> submit(ReportDraft draft) async {
    final category = draft.category;
    if (category == null || !draft.canSubmit) {
      throw ArgumentError('The draft is not ready to submit.');
    }

    final id = _newReportId();
    var report = SubmittedReport(
      id: id,
      category: category,
      description: draft.description.trim(),
      createdAt: DateTime.now(),
      ward: draft.ward,
      municipality: draft.municipality,
      latitude: draft.latitude,
      longitude: draft.longitude,
    );

    final uid = _currentUid();
    if (uid != null) {
      try {
        if (draft.photoBytes != null) {
          final photo = await _cloudinary.uploadReportPhoto(
            draft.photoBytes!,
            reportId: id,
          );
          report = report.copyWith(
            photoUrl: photo.url,
            thumbnailUrl: photo.thumbnailUrl,
          );
        }
        await _firestore().collection('reports').doc(id).set(
          _reportDocument(report, uid),
        );
        await clearDraft();
        return ReportOutcome(report: report, queued: false);
      } catch (_) {
        // Fall through to the on-device queue.
      }
    }

    report = report.copyWith(status: SubmittedReport.statusPending);
    await _enqueue(report, draft.photoBytes);
    await clearDraft();
    return ReportOutcome(report: report, queued: true);
  }

  /// Sends reports that were queued while offline.
  ///
  /// Best-effort: entries that still fail stay in the queue. Returns how many
  /// reports were sent.
  Future<int> flushPending() async {
    final uid = _currentUid();
    if (uid == null) return 0;

    final entries = await _readQueue();
    if (entries.isEmpty) return 0;

    final remaining = <Map<String, Object?>>[];
    var sent = 0;
    for (final entry in entries) {
      final report = SubmittedReport.tryFromJson(entry);
      if (report == null) continue;
      try {
        var ready = report;
        final bytes = ReportDraft.decodePhoto(entry['photo']);
        if (bytes != null) {
          final photo = await _cloudinary.uploadReportPhoto(
            bytes,
            reportId: report.id,
          );
          ready = ready.copyWith(
            photoUrl: photo.url,
            thumbnailUrl: photo.thumbnailUrl,
            status: SubmittedReport.statusReported,
          );
        } else {
          ready = ready.copyWith(status: SubmittedReport.statusReported);
        }
        await _firestore().collection('reports').doc(report.id).set(
          _reportDocument(ready, uid),
        );
        sent++;
      } catch (_) {
        remaining.add(entry);
      }
    }
    await _writeQueue(remaining);
    return sent;
  }

  Map<String, Object?> _reportDocument(SubmittedReport report, String uid) => {
    'reporterId': uid,
    'userId': uid,
    'authorId': uid,
    'category': report.category.key,
    'desk': report.category.desk,
    'description': report.description,
    'photoUrl': report.photoUrl,
    'thumbnailUrl': report.thumbnailUrl,
    'ward': report.ward,
    'municipality': report.municipality,
    'latitude': report.latitude,
    'longitude': report.longitude,
    'status': SubmittedReport.statusReported,
    'createdAt': Timestamp.fromDate(report.createdAt),
    'clientCreatedAt': report.createdAt.toUtc().toIso8601String(),
  };

  Future<void> _enqueue(SubmittedReport report, List<int>? photoBytes) async {
    final entries = await _readQueue();
    entries.add({
      ...report.copyWith(status: SubmittedReport.statusPending).toJson(),
      if (photoBytes != null && photoBytes.isNotEmpty)
        'photo': base64Encode(photoBytes),
    });
    await _writeQueue(entries);
  }

  Future<List<Map<String, Object?>>> _readQueue() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(queueKey);
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return [
        for (final entry in decoded)
          if (entry is Map) entry.cast<String, Object?>(),
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> _writeQueue(List<Map<String, Object?>> entries) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (entries.isEmpty) {
        await prefs.remove(queueKey);
        return;
      }
      await prefs.setString(queueKey, jsonEncode(entries));
    } catch (_) {}
  }

  String? _currentUid() {
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      // Firebase is not initialised (offline demo or widget tests).
      return null;
    }
  }

  FirebaseFirestore _firestore() => FirebaseFirestore.instance;

  static String _newReportId() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final salt = now % 9973;
    return 'rep_${now}_$salt';
  }
}
