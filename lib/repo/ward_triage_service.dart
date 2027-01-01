import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:http/http.dart' as http;

import '../model/civic_report.dart';
import '../model/municipality.dart';
import '../model/official_comment.dart';
import '../model/report_progress.dart';
import '../model/ward_triage_decision.dart';
import 'cloudinary_service.dart';
import 'firebase_bootstrap.dart';
import 'notification_sender.dart';

/// A status change that the trusted backend refused or could not complete.
class WardTriageException implements Exception {
  const WardTriageException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}

/// Reads live report snapshots for a ward and writes the ward office's triage
/// decisions; presentation state belongs to the staff feature's ViewModel.
class WardTriageService {
  const WardTriageService({this.client, this.idToken, this.baseUrl});

  /// Injectable for tests; production uses the default client.
  final http.Client? client;

  /// Injectable for tests; production reads the signed-in staff ID token.
  final Future<String?> Function()? idToken;

  /// Injectable for tests; production uses [backendUrl].
  final String? baseUrl;

  /// Trusted backend for report status changes.
  static const backendUrl = String.fromEnvironment(
    'CENTRAL_WORKER_URL',
    defaultValue: 'https://nagarsathi-central.sohailk2064.workers.dev',
  );

  static const reportsCollection = 'reports';
  static const officialCommentsCollection = 'official_comments';
  static const commentMaxLength = 1000;
  static const maxDisputePhotos = 5;
  static const maxDisputeResponseLength = 1000;
  static const maxReinspectionNoteLength = 300;
  static const maxEscalationReasonLength = 120;
  static const maxEscalationNoteLength = 500;
  static const maxResolutionNoteLength = 1000;
  static const maxResolutionPhotos = 5;

  Stream<List<SubmittedReport>>? watchWardReports(int? wardNumber) {
    if (!FirebaseBootstrap.isReady || wardNumber == null) return null;

    return FirebaseFirestore.instance
        .collection('reports')
        .where('ward', isEqualTo: wardNumber)
        .snapshots()
        .map(_reportsFromSnapshot);
  }

  /// Live report snapshots for every ward in one municipality. Used by the
  /// municipality dashboard.
  Stream<List<SubmittedReport>>? watchMunicipalityReports(
    Municipality municipality,
  ) {
    if (!FirebaseBootstrap.isReady) return null;

    return FirebaseFirestore.instance
        .collection('reports')
        .where(
          'municipality',
          whereIn: [municipality.code, municipality.name],
        )
        .snapshots()
        .map(_reportsFromSnapshot);
  }

  List<SubmittedReport> _reportsFromSnapshot(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) {
    final reports = <SubmittedReport>[];
    for (final doc in snapshot.docs) {
      final raw = Map<String, dynamic>.from(doc.data())..['id'] = doc.id;
      for (final field in [
        'createdAt',
        'updatedAt',
        'slaExtendedUntil',
        'rejectedAt',
        'assignedAt',
        'resolvedPendingAt',
        'resolvedAt',
        'reopenedAt',
        'officerRespondedAt',
        'reinspectionScheduledAt',
        'escalatedAt',
      ]) {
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
  }

  /// Advances a citizen report's triage status through the OTP worker (US-27).
  ///
  /// The worker re-checks the officer's ward and the report's current status,
  /// writes the timeline and the notification outbox, and notifies the citizen
  /// and supporters. There is no direct-write fallback, because a direct write
  /// sends no notification.
  Future<void> updateReportStatus({
    required String reportId,
    required String status,
  }) async {
    final id = reportId.trim();
    if (id.isEmpty) {
      throw ArgumentError.value(reportId, 'reportId', 'A report id is required.');
    }
    const allowed = <String>{
      SubmittedReport.statusUnderReview,
      SubmittedReport.statusAccepted,
      SubmittedReport.statusAssigned,
      SubmittedReport.statusInProgress,
    };
    if (!allowed.contains(status)) {
      throw ArgumentError.value(status, 'status', 'Unsupported triage status.');
    }

    await _postJson(
      path: '/reports/status',
      body: {'reportId': id, 'status': status},
      signInMessage: 'Sign in again to change a report.',
      timeoutMessage:
          'The status change timed out. Check your connection and try again.',
      networkMessage:
          'Could not reach NagarSathi. Check your connection and try again.',
      defaultFailure: 'Could not update report status.',
    );
  }

  /// The ward takes the report in through the OTP worker.
  Future<void> acceptReport({required String reportId}) async {
    final id = reportId.trim();
    if (id.isEmpty) {
      throw ArgumentError.value(reportId, 'reportId', 'A report id is required.');
    }
    await _postJson(
      path: '/reports/status',
      body: {'reportId': id, 'status': SubmittedReport.statusAccepted},
      signInMessage: 'Sign in again to change a report.',
      timeoutMessage:
          'The status change timed out. Check your connection and try again.',
      networkMessage:
          'Could not reach NagarSathi. Check your connection and try again.',
      defaultFailure: 'Could not update report status.',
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

  /// The ward closes the report as resolved. It needs a resolution note and
  /// 1-5 proof photos of the finished work; the photos are uploaded first and
  /// the central worker stores the resulting URLs with the new status.
  ///
  /// Returns the uploaded photo URLs.
  Future<List<String>> resolveReport({
    required String reportId,
    required String note,
    required List<Uint8List> photos,
    CloudinaryService? cloudinary,
  }) async {
    final id = reportId.trim();
    if (id.isEmpty) {
      throw ArgumentError.value(
        reportId,
        'reportId',
        'A report id is required.',
      );
    }
    final text = note.trim();
    if (text.length < kMinProgressNoteLength) {
      throw ArgumentError.value(
        note,
        'note',
        'The resolution note needs at least $kMinProgressNoteLength characters.',
      );
    }
    if (text.length > maxResolutionNoteLength) {
      throw ArgumentError.value(
        note,
        'note',
        'The resolution note must stay under $maxResolutionNoteLength characters.',
      );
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
      try {
        final uploaded = await service.uploadReportPhoto(bytes, reportId: id);
        urls.add(uploaded.url);
      } on CloudinaryException {
        throw const WardTriageException(
          'Could not upload the proof photos. Check your connection and try again.',
        );
      }
    }
    await _postJson(
      path: '/reports/status',
      body: {
        'reportId': id,
        'status': SubmittedReport.statusResolved,
        'resolutionNote': text,
        'resolutionPhotos': urls,
      },
      signInMessage: 'Sign in again to change a report.',
      timeoutMessage:
          'The status change timed out. Check your connection and try again.',
      networkMessage:
          'Could not reach NagarSathi. Check your connection and try again.',
      defaultFailure: 'Could not update report status.',
    );
    return urls;
  }

  /// Answers the citizen's dispute with a written reply and 1-5 evidence
  /// photos. The report stays `disputed`; the worker stores the answer and
  /// notifies the citizen. Returns the uploaded photo URLs.
  Future<List<String>> respondToDispute({
    required String reportId,
    required String response,
    required List<Uint8List> photos,
    CloudinaryService? cloudinary,
  }) async {
    final id = reportId.trim();
    if (id.isEmpty) {
      throw ArgumentError.value(
        reportId,
        'reportId',
        'A report id is required.',
      );
    }
    final text = response.trim();
    if (text.length < kMinProgressNoteLength) {
      throw ArgumentError.value(
        response,
        'response',
        'Write a reply of at least $kMinProgressNoteLength characters.',
      );
    }
    if (text.length > maxDisputeResponseLength) {
      throw ArgumentError.value(
        response,
        'response',
        'The reply must stay under $maxDisputeResponseLength characters.',
      );
    }
    if (photos.isEmpty) {
      throw ArgumentError.value(
        photos,
        'photos',
        'Add at least one photo for the citizen.',
      );
    }
    if (photos.length > maxDisputePhotos) {
      throw ArgumentError.value(
        photos,
        'photos',
        'Add at most $maxDisputePhotos photos.',
      );
    }
    final service = cloudinary ?? CloudinaryService.instance;
    final urls = <String>[];
    for (final bytes in photos) {
      try {
        final uploaded = await service.uploadReportPhoto(bytes, reportId: id);
        urls.add(uploaded.url);
      } on CloudinaryException {
        throw const WardTriageException(
          'Could not upload the response photos. Check your connection and try again.',
        );
      }
    }
    await _postJson(
      path: '/reports/status',
      body: {
        'reportId': id,
        'status': SubmittedReport.statusDisputed,
        'officerResponse': text,
        'officerResponsePhotos': urls,
      },
      signInMessage: 'Sign in again to answer a dispute.',
      timeoutMessage:
          'The reply timed out. Check your connection and try again.',
      networkMessage:
          'Could not reach NagarSathi. Check your connection and try again.',
      defaultFailure: 'Could not send the reply.',
    );
    return urls;
  }

  /// Schedules a field re-inspection for a disputed report.
  Future<void> scheduleReinspection({
    required String reportId,
    required String date,
    required String time,
    required String note,
  }) async {
    final id = reportId.trim();
    if (id.isEmpty) {
      throw ArgumentError.value(
        reportId,
        'reportId',
        'A report id is required.',
      );
    }
    final day = date.trim();
    final clock = time.trim();
    final text = note.trim();
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(day)) {
      throw ArgumentError.value(date, 'date', 'Choose a re-inspection date.');
    }
    if (!RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(clock)) {
      throw ArgumentError.value(time, 'time', 'Choose a re-inspection time.');
    }
    if (text.length < kMinProgressNoteLength) {
      throw ArgumentError.value(
        note,
        'note',
        'The re-inspection note needs at least $kMinProgressNoteLength characters.',
      );
    }
    if (text.length > maxReinspectionNoteLength) {
      throw ArgumentError.value(
        note,
        'note',
        'The re-inspection note must stay under $maxReinspectionNoteLength characters.',
      );
    }
    await _postJson(
      path: '/reports/status',
      body: {
        'reportId': id,
        'status': SubmittedReport.statusReinspectionScheduled,
        'reinspectionDate': day,
        'reinspectionTime': clock,
        'reinspectionNote': text,
      },
      signInMessage: 'Sign in again to schedule a re-inspection.',
      timeoutMessage:
          'The re-inspection timed out. Check your connection and try again.',
      networkMessage:
          'Could not reach NagarSathi. Check your connection and try again.',
      defaultFailure: 'Could not schedule the re-inspection.',
    );
  }

  /// Closes an escalated report from the municipality dashboard. The worker
  /// accepts the reason as the resolution note and tells the citizen.
  Future<void> closeEscalatedByMunicipality({
    required String reportId,
    required String reason,
  }) async {
    final id = reportId.trim();
    if (id.isEmpty) {
      throw ArgumentError.value(
        reportId,
        'reportId',
        'A report id is required.',
      );
    }
    final text = reason.trim();
    if (text.length < kMinProgressNoteLength) {
      throw ArgumentError.value(
        reason,
        'reason',
        'Write a reason of at least $kMinProgressNoteLength characters.',
      );
    }
    if (text.length > maxResolutionNoteLength) {
      throw ArgumentError.value(
        reason,
        'reason',
        'The reason must stay under $maxResolutionNoteLength characters.',
      );
    }
    await _postJson(
      path: '/reports/status',
      body: {
        'reportId': id,
        'status': SubmittedReport.statusResolved,
        'resolutionNote': text,
      },
      signInMessage: 'Sign in again to close a report.',
      timeoutMessage:
          'Closing the report timed out. Check your connection and try again.',
      networkMessage:
          'Could not reach NagarSathi. Check your connection and try again.',
      defaultFailure: 'Could not close the report.',
    );
  }

  /// Adds a municipality note or instruction for the ward to the report's
  /// public updates.
  Future<void> addMunicipalityNote({
    required String reportId,
    required String note,
  }) async {
    final id = reportId.trim();
    final text = note.trim();
    if (text.length < kMinProgressNoteLength) {
      throw ArgumentError.value(
        note,
        'note',
        'Write a note of at least $kMinProgressNoteLength characters.',
      );
    }
    await _postJson(
      path: '/reports/municipality-action',
      body: {'reportId': id, 'action': 'note', 'note': text},
      signInMessage: 'Sign in again to add a note.',
      timeoutMessage:
          'Sending the note timed out. Check your connection and try again.',
      networkMessage:
          'Could not reach NagarSathi. Check your connection and try again.',
      defaultFailure: 'Could not send the note.',
    );
  }

  /// Moves an escalated report to another ward from the municipality
  /// dashboard.
  Future<void> reassignFromMunicipality({
    required String reportId,
    required int toWard,
    required String note,
  }) async {
    final id = reportId.trim();
    final text = note.trim();
    if (text.length < kMinProgressNoteLength) {
      throw ArgumentError.value(
        note,
        'note',
        'Write a note of at least $kMinProgressNoteLength characters.',
      );
    }
    await _postJson(
      path: '/reports/municipality-action',
      body: {
        'reportId': id,
        'action': 'reassign',
        'toWard': toWard,
        'note': text,
      },
      signInMessage: 'Sign in again to move a report.',
      timeoutMessage:
          'Moving the report timed out. Check your connection and try again.',
      networkMessage:
          'Could not reach NagarSathi. Check your connection and try again.',
      defaultFailure: 'Could not move the report.',
    );
  }

  /// Escalates a disputed report to the municipality dashboard.
  Future<void> escalateDispute({
    required String reportId,
    required String reason,
    required String note,
  }) async {
    final id = reportId.trim();
    if (id.isEmpty) {
      throw ArgumentError.value(
        reportId,
        'reportId',
        'A report id is required.',
      );
    }
    final reasonText = reason.trim();
    final text = note.trim();
    if (reasonText.length < 3 || reasonText.length > maxEscalationReasonLength) {
      throw ArgumentError.value(
        reason,
        'reason',
        'Choose an escalation reason up to $maxEscalationReasonLength characters.',
      );
    }
    if (text.length < kMinProgressNoteLength) {
      throw ArgumentError.value(
        note,
        'note',
        'The escalation note needs at least $kMinProgressNoteLength characters.',
      );
    }
    if (text.length > maxEscalationNoteLength) {
      throw ArgumentError.value(
        note,
        'note',
        'The escalation note must stay under $maxEscalationNoteLength characters.',
      );
    }
    await _postJson(
      path: '/reports/status',
      body: {
        'reportId': id,
        'status': SubmittedReport.statusEscalated,
        'escalationReason': reasonText,
        'escalationNote': text,
      },
      signInMessage: 'Sign in again to escalate a dispute.',
      timeoutMessage:
          'The escalation timed out. Check your connection and try again.',
      networkMessage:
          'Could not reach NagarSathi. Check your connection and try again.',
      defaultFailure: 'Could not escalate the dispute.',
    );
  }

  /// Posts one public progress note. Every reader of the report sees it.
  Future<void> postProgressNote({
    required String reportId,
    required String body,
  }) async {
    final text = body.trim();
    _checkNote(text);
    await _apply(reportId, {
      'progressNotes': FieldValue.arrayUnion([_noteMap(text)]),
    });
    unawaited(
      _notifyCitizen(
        reportId,
        event: 'report_update',
        title: 'New update on your report',
        body: text,
      ),
    );
  }

  /// Issues a formal SLA extension notice for a report (US-29).
  Future<void> extendSla({
    required String reportId,
    required DateTime extendedUntil,
    required String reason,
  }) async {
    final text = reason.trim();
    _checkNote(text);
    final ward = await _wardOf(reportId);
    await _apply(reportId, {
      'slaExtendedUntil': Timestamp.fromDate(extendedUntil.toUtc()),
      'slaExtensionReason': text,
      'slaExtendedAt': FieldValue.serverTimestamp(),
      'slaExtendedBy': _staffAuthor(),
    });
    unawaited(
      _notifyCitizen(
        reportId,
        event: 'report_update',
        title: 'SLA Extended',
        body: '${_wardLabel(ward)} extended the response window: $text',
      ),
    );
  }

  /// Posts one internal note. It stays in the staff-only subcollection and the
  /// citizen never receives a notice for it.
  Future<void> postInternalNote({
    required String reportId,
    required String body,
  }) async {
    final text = body.trim();
    _checkNote(text);
    if (!FirebaseBootstrap.isReady) {
      throw StateError('Firebase is not initialized.');
    }
    await FirebaseFirestore.instance
        .collection('reports')
        .doc(reportId)
        .collection(internalNotesCollection)
        .add({
          'body': text,
          'author': _staffAuthor(),
          'createdAt': FieldValue.serverTimestamp(),
        });
  }

  /// Reads the internal notes of a report, newest first.
  Future<List<ReportProgressNote>> loadInternalNotes(String reportId) async {
    if (!FirebaseBootstrap.isReady) return const [];
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('reports')
          .doc(reportId)
          .collection(internalNotesCollection)
          .orderBy('createdAt', descending: true)
          .limit(50)
          .get();
      return [
        for (final doc in snapshot.docs)
          ?ReportProgressNote.tryFromMap(doc.data(), fallbackId: doc.id),
      ];
    } on FirebaseException catch (error) {
      if (error.code == 'permission-denied') return const [];
      rethrow;
    }
  }

  /// Adds an official ward comment to a report (US-27 Phase 3) through the
  /// worker, which checks the officer's ward and notifies the report owner.
  ///
  /// [commentId] is an idempotency key: the same id twice returns the first
  /// saved comment and sends no second push. A fresh id is made per call when
  /// the caller does not pass one.
  Future<OfficialCommentResult> addOfficialComment({
    required String reportId,
    required String text,
    String? commentId,
  }) async {
    final id = reportId.trim();
    if (id.isEmpty) {
      throw ArgumentError.value(
        reportId,
        'reportId',
        'A report id is required.',
      );
    }
    final commentText = text.trim();
    if (commentText.isEmpty) {
      throw ArgumentError.value(text, 'text', 'Write a comment first.');
    }
    if (commentText.length > commentMaxLength) {
      throw ArgumentError.value(
        text,
        'text',
        'Comments can be up to $commentMaxLength characters.',
      );
    }

    final key = (commentId ?? newCommentId()).trim();
    if (!_commentIdPattern.hasMatch(key)) {
      throw ArgumentError.value(
        commentId,
        'commentId',
        'A valid comment id is required.',
      );
    }

    final payload = await _postJson(
      path: '/reports/comments',
      body: {'reportId': id, 'commentId': key, 'text': commentText},
      signInMessage: 'Sign in again to add an official comment.',
      timeoutMessage:
          'The comment timed out. Check your connection and try again.',
      networkMessage:
          'Could not reach NagarSathi. Check your connection and try again.',
      defaultFailure: 'Could not add the comment.',
    );

    final comment = payload['comment'];
    final notification = payload['notification'];
    return OfficialCommentResult(
      id: comment is Map ? (comment['id']?.toString() ?? key) : key,
      reportId: id,
      notificationState: notification is Map
          ? (notification['state']?.toString() ?? '')
          : '',
    );
  }

  /// Loads the stored official comments of one report, oldest first.
  Future<List<OfficialComment>> loadOfficialComments(String reportId) async {
    final id = reportId.trim();
    if (id.isEmpty || !FirebaseBootstrap.isReady) return const [];
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection(reportsCollection)
          .doc(id)
          .collection(officialCommentsCollection)
          .orderBy('createdAt')
          .get();
      final comments = <OfficialComment>[];
      for (final doc in snapshot.docs) {
        final comment = OfficialComment.tryFromMap(doc.id, doc.data());
        if (comment != null) comments.add(comment);
      }
      return comments;
    } catch (_) {
      return const [];
    }
  }

  static final RegExp _commentIdPattern = RegExp(r'^[A-Za-z0-9_-]{8,64}$');
  static final Random _random = Random.secure();

  /// A random, URL-safe id for one comment request, at least 24 characters.
  static String newCommentId() {
    final buffer = StringBuffer('c');
    for (var index = 0; index < 12; index++) {
      buffer.write(_random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  /// Posts a JSON body to the worker with the staff bearer token, and returns
  /// the decoded 200 payload or throws a [WardTriageException].
  Future<Map<String, dynamic>> _postJson({
    required String path,
    required Map<String, Object?> body,
    required String signInMessage,
    required String timeoutMessage,
    required String networkMessage,
    required String defaultFailure,
  }) async {
    final injected = client;
    if (injected == null && !FirebaseBootstrap.isReady) {
      throw StateError('Firebase is not initialized.');
    }

    String? token;
    try {
      token = idToken != null
          ? await idToken!()
          : await fb.FirebaseAuth.instance.currentUser?.getIdToken();
    } catch (_) {
      token = null;
    }
    if (token == null || token.trim().isEmpty) {
      throw WardTriageException(signInMessage);
    }

    final uri = Uri.parse('${baseUrl ?? backendUrl}$path');
    final httpClient = injected ?? http.Client();
    final http.Response response;
    try {
      final request = http.Request('POST', uri)
        ..headers['Content-Type'] = 'application/json'
        ..headers['Authorization'] = 'Bearer $token'
        ..body = jsonEncode(body);
      final streamed = await httpClient
          .send(request)
          .timeout(const Duration(seconds: 30));
      response = await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw WardTriageException(timeoutMessage);
    } catch (_) {
      throw WardTriageException(networkMessage);
    } finally {
      if (injected == null) httpClient.close();
    }

    var payload = const <String, dynamic>{};
    if (response.body.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) payload = Map<String, dynamic>.from(decoded);
      } catch (_) {
        // The status code still tells us what happened.
      }
    }

    if (response.statusCode == 200) return payload;

    final message = payload['error'];
    final readable = message is String && message.trim().isNotEmpty
        ? message.trim()
        : defaultFailure;

    switch (response.statusCode) {
      case 401:
        throw WardTriageException(signInMessage);
      case 403:
        throw WardTriageException(readable);
      case 409:
        throw WardTriageException(
          readable,
          code: payload['code'] is String ? payload['code'] as String : null,
        );
      default:
        throw WardTriageException(readable);
    }
  }

  /// Staff-only notes live beside the report, never on the public document.
  static const internalNotesCollection = 'internal_notes';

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

  static String _staffAuthor() {
    final user = fb.FirebaseAuth.instance.currentUser;
    final name = user?.displayName?.trim() ?? '';
    if (name.isNotEmpty) return name;
    final email = user?.email?.trim() ?? '';
    return email.isEmpty ? 'Ward officer' : email;
  }

  static Map<String, Object?> _noteMap(String body) => ReportProgressNote(
    id: '${DateTime.now().toUtc().microsecondsSinceEpoch}',
    body: body,
    createdAt: DateTime.now().toUtc(),
    author: _staffAuthor(),
  ).toMap();

  static void _checkNote(String text) {
    if (text.length < kMinProgressNoteLength) {
      throw ArgumentError.value(
        text,
        'body',
        'The note needs at least $kMinProgressNoteLength characters.',
      );
    }
    if (text.length > kMaxProgressNoteLength) {
      throw ArgumentError.value(
        text,
        'body',
        'The note must stay under $kMaxProgressNoteLength characters.',
      );
    }
  }

  /// Most supporters one status change tells about directly.
  static const maxSupporterNotices = 20;

  /// Tells the reporter that the ward moved their case forward.
  Future<void> _notifyCitizen(
    String reportId, {
    String status = '',
    String? event,
    String? title,
    String? body,
    bool alsoSupporters = false,
  }) async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('reports')
          .doc(reportId)
          .get();
      final data = doc.data();
      final reporterId = (data?['reporterId'] as String?)?.trim() ?? '';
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
      // One stable key per report state, so a repeated request cannot send a
      // second email for the same update.
      final updatedAt = data?['updatedAt'];
      final stamp = updatedAt is Timestamp
          ? updatedAt.toDate().toUtc().millisecondsSinceEpoch.toString()
          : updatedAt?.toString() ?? '';
      final dedupeKey = stamp.isNotEmpty
          ? '${resolvedEvent}_${reportId}_$stamp'
          : '${resolvedEvent}_$reportId';
      final sender = const NotificationSender();
      await sender.send(
        event: resolvedEvent,
        toUid: reporterId,
        reportId: reportId,
        title: title,
        body: body,
        dedupeKey: dedupeKey,
      );
      if (!alsoSupporters) return;

      // Supporters are the citizens who liked the report. The worker sends one
      // message at a time, so the fan-out is capped to keep it quick.
      final likedBy = data?['likedBy'];
      if (likedBy is! List) return;
      var sent = 0;
      for (final uid in likedBy) {
        if (sent >= maxSupporterNotices) break;
        if (uid is! String || uid.trim().isEmpty || uid == reporterId) continue;
        sent++;
        await sender.send(
          event: resolvedEvent,
          toUid: uid,
          reportId: reportId,
          title: title,
          body: body,
          dedupeKey: dedupeKey,
        );
      }
    } catch (_) {
      // The status write already succeeded; a missed notice is not fatal.
    }
  }
}

/// What the worker saved for one official comment request.
class OfficialCommentResult {
  const OfficialCommentResult({
    required this.id,
    required this.reportId,
    required this.notificationState,
  });

  final String id;
  final String reportId;

  /// `done`, `pending` (the cron will retry), or `unchanged` for a repeat.
  final String notificationState;
}
