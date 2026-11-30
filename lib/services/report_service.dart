import 'dart:convert';
import 'dart:typed_data';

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

/// Raised when an edit or withdrawal cannot be applied.
class ReportActionException implements Exception {
  const ReportActionException(this.message);

  final String message;

  @override
  String toString() => 'ReportActionException: $message';
}

/// Raised when the ward has taken the report on, so the author can no longer
/// change or withdraw it.
class ReportLockedException extends ReportActionException {
  const ReportLockedException() : super('The report is no longer editable.');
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
        await _firestore()
            .collection('reports')
            .doc(id)
            .set(_reportDocument(report, uid));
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
        await _firestore()
            .collection('reports')
            .doc(report.id)
            .set(_reportDocument(ready, uid));
        sent++;
      } catch (_) {
        remaining.add(entry);
      }
    }
    await _writeQueue(remaining);
    return sent;
  }

  /// Loads the signed-in citizen's reports, newest first.
  ///
  /// Returns an empty list when the device is offline or signed out, so the
  /// caller can show the empty state instead of an error.
  Future<List<SubmittedReport>> myReports() async {
    final uid = _currentUid();
    if (uid == null) return const [];

    final snapshot = await _firestore()
        .collection('reports')
        .where('reporterId', isEqualTo: uid)
        .get();
    final reports = [for (final doc in snapshot.docs) ?_fromDocument(doc)];
    reports.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return reports;
  }

  /// Saves the author's changes while the ward has not accepted the report.
  ///
  /// Only the category, description and photo can change; the revision count
  /// and both edit timestamps are bumped so the ward can see it was revised.
  Future<SubmittedReport> editReport({
    required String id,
    required ReportCategory category,
    required String description,
    Uint8List? newPhotoBytes,
  }) async {
    final trimmed = description.trim();
    if (trimmed.length < ReportDraft.minDescriptionLength) {
      throw const ReportActionException('The description is too short.');
    }
    final uid = _currentUid();
    if (uid == null) {
      throw const ReportActionException('Sign in to change a report.');
    }

    final ref = _firestore().collection('reports').doc(id);
    final current = await _editableReport(ref, uid);
    final now = DateTime.now();

    var photoUrl = current.photoUrl;
    var thumbnailUrl = current.thumbnailUrl;
    if (newPhotoBytes != null && newPhotoBytes.isNotEmpty) {
      final photo = await _cloudinary.uploadReportPhoto(
        newPhotoBytes,
        reportId: id,
      );
      photoUrl = photo.url;
      thumbnailUrl = photo.thumbnailUrl;
    }

    await ref.update({
      'category': category.key,
      'desk': category.desk,
      'description': trimmed,
      'photoUrl': photoUrl,
      'thumbnailUrl': thumbnailUrl,
      'status': SubmittedReport.statusReported,
      'revision': current.revision + 1,
      'editedAt': Timestamp.fromDate(now),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    return SubmittedReport(
      id: current.id,
      category: category,
      description: trimmed,
      createdAt: current.createdAt,
      photoUrl: photoUrl,
      thumbnailUrl: thumbnailUrl,
      ward: current.ward,
      municipality: current.municipality,
      latitude: current.latitude,
      longitude: current.longitude,
      status: SubmittedReport.statusReported,
      updatedAt: now,
      revision: current.revision + 1,
      cancellationReason: current.cancellationReason,
    );
  }

  /// Withdraws a report the ward has not accepted yet, optionally recording
  /// the author's reason.
  Future<SubmittedReport> withdrawReport(String id, {String? reason}) async {
    final uid = _currentUid();
    if (uid == null) {
      throw const ReportActionException('Sign in to withdraw a report.');
    }

    final ref = _firestore().collection('reports').doc(id);
    final current = await _editableReport(ref, uid);
    final cleanReason = reason?.trim();
    final now = DateTime.now();

    await ref.update({
      'status': SubmittedReport.statusCancelled,
      'cancellationReason': cleanReason == null || cleanReason.isEmpty
          ? null
          : cleanReason,
      'cancelledAt': Timestamp.fromDate(now),
      'updatedAt': FieldValue.serverTimestamp(),
      'revision': current.revision + 1,
    });

    return current.copyWith(
      status: SubmittedReport.statusCancelled,
      revision: current.revision + 1,
      updatedAt: now,
      cancellationReason: cleanReason == null || cleanReason.isEmpty
          ? null
          : cleanReason,
    );
  }

  /// Re-reads the report and refuses the change if it is not the caller's or
  /// the ward has already moved it forward.
  Future<SubmittedReport> _editableReport(
    DocumentReference<Map<String, dynamic>> ref,
    String uid,
  ) async {
    final snapshot = await ref.get();
    final report = snapshot.exists ? _fromDocument(snapshot) : null;
    if (report == null || !_isAuthor(report, snapshot.data(), uid)) {
      throw const ReportActionException('This report is not yours.');
    }
    if (!report.canEditOrWithdraw) throw const ReportLockedException();
    return report;
  }

  bool _isAuthor(
    SubmittedReport report,
    Map<String, dynamic>? data,
    String uid,
  ) {
    return data?['reporterId'] == uid ||
        data?['userId'] == uid ||
        data?['authorId'] == uid;
  }

  SubmittedReport? _fromDocument(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    if (data == null) return null;
    return SubmittedReport.tryFromJson({
      ...data,
      'id': doc.id,
      'createdAt': _isoString(data['createdAt']),
      'updatedAt': _isoString(data['updatedAt'] ?? data['editedAt']),
    });
  }

  static String? _isoString(Object? value) {
    if (value is Timestamp) return value.toDate().toUtc().toIso8601String();
    if (value is String && value.isNotEmpty) return value;
    return null;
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
