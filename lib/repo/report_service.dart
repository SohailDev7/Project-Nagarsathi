import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../model/civic_report.dart';
import '../model/duplicate_report.dart';
import '../model/issue_category.dart';
import '../model/issue_suggestion.dart';
import '../model/report_progress.dart';
import 'emergency_dispatch_sender.dart';
import 'notification_sender.dart';
import '../model/report_media.dart';
import 'anonymous_identity_service.dart';
import 'cloudinary_service.dart';
import 'firebase_bootstrap.dart';
import 'profile_service.dart';

/// Result of one filing: the stored report and whether it is still waiting on
/// the device for a connection.
class ReportOutcome {
  const ReportOutcome({required this.report, required this.queued});

  final SubmittedReport report;

  /// True when the report was kept in the on-device queue instead of being
  /// written to Firestore.
  final bool queued;
}

/// Thrown when the server refused a submission outright, so keeping it in the
/// retry queue would promise a delivery that can never happen.
class ReportRejectedException implements Exception {
  const ReportRejectedException(this.code);

  final String code;

  @override
  String toString() => 'ReportRejectedException($code)';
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
  const ReportLockedException([
    super.message = 'The report is no longer editable.',
  ]);
}

/// One report waiting in the on-device queue, with its photo when it has one.
class QueuedReport {
  const QueuedReport({required this.report, this.photo});

  final SubmittedReport report;

  /// The photo as it was picked, or null when the filing had none.
  final Uint8List? photo;
}

/// Files citizen reports and keeps an unfinished draft on the device.
///
/// Filing never loses work: the wizard writes its draft after every change, and
/// a submission that cannot reach Cloudinary or Firestore is moved to a local
/// queue that [flushPending] sends once a connection and an account exist.
class ReportService {
  ReportService({
    CloudinaryService? cloudinary,
    AnonymousIdentityService? identity,
    NotificationSender? notificationSender,
    EmergencyDispatchSender? emergencyDispatcher,
  }) : _cloudinary = cloudinary ?? CloudinaryService.instance,
       _identity = identity ?? AnonymousIdentityService.instance,
       _notificationSender = notificationSender ?? const NotificationSender(),
       _emergencyDispatcher =
           emergencyDispatcher ?? const EmergencyDispatchSender();

  static final ReportService instance = ReportService();

  /// SharedPreferences key holding the in-progress wizard draft.
  static const draftKey = 'report_draft_v1';

  /// SharedPreferences key holding submissions that still need a connection.
  static const queueKey = 'pending_reports_v1';

  /// US-41: length limits for the citizen's reason to re-open a report.
  static const int minReopenExplanationLength = 10;
  static const int maxReopenExplanationLength = 500;

  /// Trusted backend for the author's edit and withdrawal.
  ///
  /// The Firebase project is on the Spark plan, so Cloud Functions cannot be
  /// deployed; the Cloudflare worker holds the service account and performs
  /// these writes after verifying the citizen's ID token.
  /// Bumped whenever a report is filed, edited or withdrawn, so any list that
  /// is already on screen can refresh itself instead of showing a stale card.
  static final ValueNotifier<int> reportsChanged = ValueNotifier<int>(0);

  static const backendUrl = String.fromEnvironment(
    'CENTRAL_WORKER_URL',
    defaultValue: 'https://nagarsathi-central.sohailk2064.workers.dev',
  );

  /// AI duplicate check worker (`workers/moderation-worker`) that holds the
  /// Gemini and Groq API keys. Overridable with
  /// `--dart-define=MODERATION_WORKER_URL=...`.
  static const moderationWorkerUrl = String.fromEnvironment(
    'MODERATION_WORKER_URL',
    defaultValue: 'https://nagarsathi-moderation.sohailk2064.workers.dev',
  );

  final CloudinaryService _cloudinary;
  final AnonymousIdentityService _identity;
  final NotificationSender _notificationSender;
  final EmergencyDispatchSender _emergencyDispatcher;

  /// Sends the confirmation notification and, for an emergency report, asks
  /// the central worker to alert responder devices. Called after the report
  /// document is written, both on direct submit and when an offline queued
  /// report is flushed later.
  static const String _pendingEmergencyDispatchesKey =
      'pending_emergency_dispatches_v1';

  @visibleForTesting
  Future<void> afterReportCreated(SubmittedReport report) async {
    final results = await Future.wait(<Future<bool>>[
      _notificationSender.send(
        event: report.isEmergency ? 'emergency_hazard' : 'report_submitted',
        reportId: report.id,
        dedupeKey: 'report_submitted_${report.id}',
        title: report.isEmergency
            ? 'EMERGENCY HAZARD: ${report.category.labelFor(language: 'en')}'
            : null,
        body: report.isEmergency ? report.description : null,
      ),
      if (report.isEmergency)
        _emergencyDispatcher.dispatch(reportId: report.id)
      else
        Future.value(true),
    ]);
    if (report.isEmergency &&
        results.length > 1 &&
        results[1] == false) {
      await _queuePendingEmergencyDispatch(report.id);
    }
  }

  Future<void> _queuePendingEmergencyDispatch(String reportId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final pending = prefs.getStringList(_pendingEmergencyDispatchesKey) ??
          <String>[];
      if (!pending.contains(reportId)) pending.add(reportId);
      await prefs.setStringList(_pendingEmergencyDispatchesKey, pending);
    } catch (_) {
      // Best effort: the next submission retry or app start may recover.
    }
  }

  /// Retries any emergency dispatch that failed earlier. Safe to call often:
  /// the central worker is idempotent per report and responder.
  Future<int> flushPendingEmergencyDispatches() async {
    int sent = 0;
    try {
      final prefs = await SharedPreferences.getInstance();
      final pending =
          prefs.getStringList(_pendingEmergencyDispatchesKey) ?? <String>[];
      if (pending.isEmpty) return 0;
      final remaining = <String>[];
      for (final reportId in pending) {
        final ok = await _emergencyDispatcher.dispatch(reportId: reportId);
        if (ok) {
          sent++;
        } else {
          remaining.add(reportId);
        }
      }
      await prefs.setStringList(_pendingEmergencyDispatchesKey, remaining);
    } catch (_) {
      // Never break a flush over a storage failure.
    }
    return sent;
  }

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
  /// Every attached photo is uploaded, followed by the optional clip, before
  /// the report document is written. When the device is offline, signed out, or
  /// a service rejects the write, the report is queued on the device and
  /// returned with `queued: true` instead of failing the filing.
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
      locationLabel: draft.locationLabel,
      locationSource: draft.locationSource,
      priority: draft.priority,
      quickTags: draft.quickTags,
      aiSuggestion: draft.aiSuggestion,
      isAnonymous: draft.isAnonymous,
      isEmergency: draft.isEmergency,
    );

    final uid = _currentUid();
    // Assets uploaded for this attempt, so a failed save can remove them
    // instead of leaving them orphaned on the CDN.
    final uploadedUrls = <String>[];
    if (uid != null) {
      await _ensureAuthorProfile();
      try {
        final photoUrls = <String>[];
        final thumbnails = <String>[];
        for (final photo in draft.photos) {
          final bytes = photo.bytes;
          if (bytes == null || bytes.isEmpty) continue;
          final uploaded = await _cloudinary.uploadReportPhoto(
            bytes,
            reportId: id,
          );
          photoUrls.add(uploaded.url);
          thumbnails.add(uploaded.thumbnailUrl);
          uploadedUrls.add(uploaded.url);
        }

        String? videoUrl;
        final video = draft.firstVideo;
        if (video != null) {
          final bytes = await _readVideo(video);
          // A restored draft can outlive the picker's temp file; the report
          // still goes out, just without the clip.
          if (bytes != null) {
            final uploaded = await _cloudinary.uploadReportVideo(
              bytes,
              reportId: id,
            );
            videoUrl = uploaded.url;
            uploadedUrls.add(uploaded.url);
          }
        }

        String? voiceNoteUrl;
        int? voiceNoteDurationMs;
        final voice = draft.voiceNote;
        if (voice != null) {
          final bytes = await _readVoiceNote(voice);
          // A restored draft can outlive its temp file; the report still goes
          // out, just without the audio.
          if (bytes != null) {
            final uploaded = await _cloudinary.uploadReportVoiceNote(
              bytes,
              reportId: id,
            );
            voiceNoteUrl = uploaded.url;
            voiceNoteDurationMs =
                (voice.durationSeconds ?? 0) * Duration.millisecondsPerSecond;
            uploadedUrls.add(uploaded.url);
          }
        }

        report = report.copyWith(
          photoUrls: photoUrls,
          photoThumbnails: thumbnails,
          videoUrl: videoUrl,
          voiceNoteUrl: voiceNoteUrl,
          voiceNoteDurationMs: voiceNoteDurationMs,
        );
        final anonymousIdentity = draft.isAnonymous
            ? await _identity.issue(kind: 'report', id: id)
            : null;
        await _firestore()
            .collection('reports')
            .doc(id)
            .set(
              _reportDocument(
                report,
                uid,
                anonymousIdentity: anonymousIdentity,
              ),
            );
        // Confirmation for the bell; emergency submissions also trigger an
        // instant rapid-response alert bypassing the standard queue (US-37/38).
        unawaited(afterReportCreated(report));
        await clearDraft();
        reportsChanged.value++;
        return ReportOutcome(report: report, queued: false);
      } on FirebaseException catch (error) {
        // A refused write (rules, bad data) fails again on every retry, so the
        // citizen is told instead of being promised an automatic send.
        if (!_isRetryable(error)) {
          debugPrint(
            'Report ${report.id} was refused by the server: '
            '${error.code} — ${error.message}',
          );
          await deleteUploadedMedia(uploadedUrls);
          // A deleted account keeps a working ID token for up to an hour; the
          // refused write is the first sign of it. End that session instead of
          // letting the person keep trying with an account that is gone.
          final accountRemoved =
              error.code == 'permission-denied' && await _accountRemoved();
          throw ReportRejectedException(
            accountRemoved ? 'account-deleted' : error.code,
          );
        }
        // A transient failure falls through to the on-device queue.
      } catch (_) {
        // Fall through to the on-device queue.
      }
    }

    // The queued copy re-uploads from the stored bytes, so anything already
    // sent to Cloudinary for this attempt would only be an orphan.
    await deleteUploadedMedia(uploadedUrls);

    report = report.copyWith(status: SubmittedReport.statusPending);
    await _enqueue(report, draft);
    await clearDraft();
    return ReportOutcome(report: report, queued: true);
  }

  /// The signed-in citizen's own reports, newest first.
  ///
  /// Reads from `reports` where this citizen is the reporter, which is what the
  /// Firestore rules allow them to read. Sorted here because an equality filter
  /// with an `orderBy` would need a composite index.
  Future<List<SubmittedReport>> myReports({int limit = 20}) async {
    final uid = _currentUid();
    if (uid == null) return const [];

    final byId = <String, SubmittedReport>{};
    Future<void> collect(Query<Map<String, dynamic>> query) async {
      try {
        final snapshot = await query.limit(limit).get();
        for (final doc in snapshot.docs) {
          final report = _fromDocument(doc.id, doc.data());
          // A report whose restore window has already closed is as good as
          // gone: the backend purges it, so it must not sit in My reports.
          if (report == null || report.isRestoreExpired) continue;
          byId[report.id] = report;
        }
      } catch (_) {
        // One query failing must not hide the other list.
      }
    }

    await collect(
      _firestore().collection('reports').where('reporterId', isEqualTo: uid),
    );
    // US-35: an anonymous report has no reporter UID, only the citizen's keyed
    // identity tag, so My reports finds those with a second query.
    final ownerTag = await _identity.ensureOwnerTag();
    if (ownerTag != null && ownerTag.isNotEmpty) {
      await collect(
        _firestore()
            .collection('reports')
            .where('identityTag', isEqualTo: ownerTag),
      );
    }
    final reports = byId.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return reports;
  }

  /// Firebase UID of the citizen using the app, when signed in.
  String? get currentUserId => _currentUid();

  /// The community feed: every report this citizen may read, newest first.
  ///
  /// Signed-in citizens may read the whole collection (see `firestore.rules`),
  /// which is what makes the feed a community feed rather than a personal
  /// history. Withdrawn reports stay out of the feed; their author still sees
  /// them under My reports until the 10-day restore window closes.
  ///
  /// Returns up to [limit] visible posts, reading past withdrawn documents, so
  /// a batch that happens to contain them still fills the page.
  Future<List<SubmittedReport>> allReports({int limit = 50}) async {
    try {
      // _readFeedPage keeps reading past withdrawn, merged and moderation-hidden
      // documents until it has [limit] visible posts or the collection ends.
      // A single limited query would return a short page when hidden documents
      // sit among the newest ones, and the feed would stop before the older
      // posts behind them.
      final page = await _readFeedPage(limit);
      return await _withAuthorProfiles(page.reports);
    } catch (_) {
      return const [];
    }
  }

  /// Existing open reports near a pin with the same category (US-33).
  ///
  /// Reads the same community reports the feed shows, keeps the ones within
  /// [radiusMeters] of the pin, then asks the moderation worker's AI check
  /// (Gemini with Groq fallback) which of them describe the same issue. When
  /// the AI check cannot run (signed out, offline or no key) the proximity
  /// matches are returned as they are. Closest matches come first.
  Future<List<NearbyReportMatch>> nearbyReports({
    required double latitude,
    required double longitude,
    required IssueCategory category,
    String description = '',
    int? ward,
    String? place,
    double radiusMeters = DuplicateReport.radiusMeters,
  }) async {
    final reports = await allReports(limit: 100);
    final nearby = findNearbyDuplicateReports(
      reports: reports,
      latitude: latitude,
      longitude: longitude,
      category: category,
      radiusMeters: radiusMeters,
    );
    if (nearby.isEmpty) return nearby;

    final matchedIds = await _confirmedDuplicateIds(
      latitude: latitude,
      longitude: longitude,
      category: category,
      description: description,
      ward: ward,
      place: place,
      radiusMeters: radiusMeters,
      nearby: nearby,
    );
    if (matchedIds == null) return nearby;
    return keepConfirmedDuplicates(nearby, matchedIds);
  }

  /// Asks the moderation worker which of the [nearby] reports are the same
  /// issue as the draft. Returns the confirmed report ids, or null when the
  /// worker could not be checked (no session, offline or an error), so the
  /// caller keeps the proximity matches.
  Future<Set<String>?> _confirmedDuplicateIds({
    required double latitude,
    required double longitude,
    required IssueCategory category,
    required String description,
    required int? ward,
    required String? place,
    required double radiusMeters,
    required List<NearbyReportMatch> nearby,
  }) async {
    String? token;
    try {
      token = await FirebaseAuth.instance.currentUser?.getIdToken();
    } catch (_) {
      token = null;
    }
    if (token == null || token.isEmpty) return null;

    final body = <String, Object?>{
      'radiusMeters': radiusMeters,
      'target': <String, Object?>{
        // The draft has no report id yet; the worker accepts this placeholder.
        'id': 'draft',
        'category': category.key,
        'ward': ward,
        'place': place ?? '',
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'description': description.trim(),
        'latitude': latitude,
        'longitude': longitude,
      },
      'candidates': [
        for (final match in nearby)
          <String, Object?>{
            'id': match.report.id,
            'category': match.report.category.key,
            'ward': match.report.ward,
            'place': match.report.locationLabel ?? '',
            'createdAt': match.report.createdAt.toUtc().toIso8601String(),
            'description': match.report.description,
            'latitude': match.report.latitude,
            'longitude': match.report.longitude,
          },
      ],
    };

    try {
      final response = await http
          .post(
            Uri.parse('$moderationWorkerUrl/duplicate-candidates'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return null;
      final rawMatches = decoded['matches'];
      if (rawMatches is! List) return null;
      final ids = <String>{};
      for (final entry in rawMatches) {
        if (entry is! Map) continue;
        final id = entry['id'];
        if (id is String && id.trim().isNotEmpty) ids.add(id.trim());
      }
      return ids;
    } catch (_) {
      return null;
    }
  }

  /// Every report for the admin moderation tool, including hidden, flagged and
  /// merged reports, newest first.
  Future<List<SubmittedReport>> moderationReports({int limit = 200}) async {
    try {
      final snapshot = await _firestore()
          .collection('reports')
          .orderBy('createdAt', descending: true)
          .limit(limit)
          .get();
      final reports = <SubmittedReport>[];
      for (final doc in snapshot.docs) {
        final report = _fromDocument(doc.id, doc.data());
        if (report == null) continue;
        reports.add(report);
      }
      return await _withAuthorProfiles(reports);
    } catch (_) {
      return const [];
    }
  }

  /// Re-reads one report from Firestore.
  ///
  /// A ward acceptance can land after a list was loaded, which takes the
  /// author's edit and withdrawal away. The screens re-read through this before
  /// offering those actions, so a stale copy never shows a button whose write
  /// the backend would refuse. Returns null when the document cannot be read;
  /// the caller then keeps the copy it already has.
  Future<SubmittedReport?> fetchReport(String id) async {
    await _warmOwnerTag();
    try {
      final snapshot = await _firestore().collection('reports').doc(id).get();
      final data = snapshot.data();
      if (!snapshot.exists || data == null) return null;
      return _fromDocument(snapshot.id, data);
    } catch (_) {
      return null;
    }
  }

  /// Fills in author names for reports whose document predates the stored
  /// `authorName`, or was written before the profile finished loading.
  ///
  /// `public_profiles` mirrors only the display name, handle, photo and avatar
  /// colour, and any signed-in citizen may read it, so the whole page costs one
  /// chunked query instead of one read per report.
  Future<List<SubmittedReport>> _withAuthorProfiles(
    List<SubmittedReport> reports,
  ) async {
    final missing = <String>{};
    for (final report in reports) {
      // An anonymous report must never be filled in from the public profile.
      if (report.isAnonymous) continue;
      final hasName = (report.authorName ?? '').trim().isNotEmpty;
      final hasHandle = (report.authorUsername ?? '').trim().isNotEmpty;
      final uid = report.reporterId;
      if (!hasName && !hasHandle && uid != null && uid.isNotEmpty) {
        missing.add(uid);
      }
    }
    if (missing.isEmpty) return reports;

    final profiles = <String, Map<String, dynamic>>{};
    final ids = missing.toList();
    for (var start = 0; start < ids.length; start += 10) {
      final end = start + 10 < ids.length ? start + 10 : ids.length;
      try {
        final snapshot = await _firestore()
            .collection('public_profiles')
            .where(FieldPath.documentId, whereIn: ids.sublist(start, end))
            .get();
        for (final doc in snapshot.docs) {
          profiles[doc.id] = doc.data();
        }
      } catch (_) {
        // Offline or rules refuse the lookup: keep what the report stored.
      }
    }
    if (profiles.isEmpty) return reports;

    return [
      for (final report in reports)
        _applyAuthorProfile(report, profiles[report.reporterId]),
    ];
  }

  SubmittedReport _applyAuthorProfile(
    SubmittedReport report,
    Map<String, dynamic>? data,
  ) {
    if (data == null || report.isAnonymous) return report;
    final name = (data['name'] as String?)?.trim() ?? '';
    final username = (data['username'] as String?)?.trim() ?? '';
    final photoUrl = (data['photoUrl'] as String?)?.trim() ?? '';
    final avatarColor = (data['avatarColor'] as String?)?.trim() ?? '';
    if (name.isEmpty && username.isEmpty) return report;
    return report.copyWith(
      authorName: name.isEmpty ? null : name,
      authorUsername: username.isEmpty ? null : username,
      authorPhotoUrl: photoUrl.isEmpty ? null : photoUrl,
      authorAvatarColor: avatarColor.isEmpty ? null : avatarColor,
    );
  }

  /// Sets or clears this citizen's upvote on a report through the trusted
  /// vote endpoint (US-34). Kept as a wrapper for old callers and tests.
  ///
  /// [liked] is the state the citizen is leaving: true removes their upvote.
  Future<void> setLiked(String reportId, {required bool liked}) {
    return setVote(reportId, vote: liked ? null : ReportVote.upvote);
  }

  /// Sets, switches or clears this citizen's vote on a report through the
  /// trusted `/reports/vote` endpoint (US-34). Null removes the active vote.
  Future<void> setVote(String reportId, {required ReportVote? vote}) async {
    final uid = _currentUid();
    if (uid == null) {
      throw const ReportActionException('Sign in to upvote a report.');
    }
    final headers = <String, String>{'Content-Type': 'application/json'};
    String? token;
    try {
      token = await FirebaseAuth.instance.currentUser?.getIdToken();
    } catch (_) {
      token = null;
    }
    if (token == null || token.isEmpty) {
      throw const ReportActionException('Sign in to upvote a report.');
    }
    headers['Authorization'] = 'Bearer $token';

    final http.Response response;
    try {
      response = await http
          .post(
            Uri.parse('$backendUrl/reports/vote'),
            headers: headers,
            body: jsonEncode({
              'reportId': reportId,
              'vote': vote?.wire ?? 'none',
            }),
          )
          .timeout(const Duration(seconds: 30));
    } catch (_) {
      throw const ReportActionException(
        'Could not reach NagarSathi. Check your connection and try again.',
      );
    }

    if (response.statusCode == 200) return;
    var message = 'The vote could not be updated.';
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map && decoded['error'] is String) {
        final value = (decoded['error'] as String).trim();
        if (value.isNotEmpty) message = value;
      }
    } catch (_) {}
    throw ReportActionException(message);
  }

  /// Live feed snapshots for real-time upvote counts and status changes.
  ///
  /// Returns null before Firebase starts (and in unit tests), so callers keep
  /// their one-shot load and need no Firestore connection to work.
  Stream<List<SubmittedReport>>? watchReports({int limit = 50}) {
    if (!FirebaseBootstrap.isReady) return null;
    return _firestore()
        .collection('reports')
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .asyncMap((snapshot) async {
          final reports = <SubmittedReport>[];
          for (final doc in snapshot.docs) {
            final report = _fromDocument(doc.id, doc.data());
            // A withdrawn, merged or moderation-hidden report (for example one
            // flagged as spam) must never enter the feed through the live
            // stream either.
            if (report == null ||
                report.isCancelled ||
                report.isHiddenFromPublic) {
              continue;
            }
            reports.add(report);
          }
          return _withAuthorProfiles(reports);
        });
  }

  /// A page of the community feed.
  ///
  /// [startAfter] is the last document of the previous page; pass null for the
  /// first page. Returns the reports plus the cursor for the next page.
  Future<
    ({
      List<SubmittedReport> reports,
      DocumentSnapshot<Map<String, dynamic>>? lastDocument,
      bool hasMore,
    })
  >
  allReportsPage({
    int limit = 20,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) async {
    try {
      return await _readFeedPage(limit, startAfter: startAfter);
    } catch (_) {
      return (
        reports: const <SubmittedReport>[],
        lastDocument: null,
        hasMore: false,
      );
    }
  }

  /// Reads up to [limit] feed-visible reports, newest first.
  ///
  /// Withdrawn reports are filtered out after the query, so a batch of stored
  /// documents can hold fewer posts than it asked for. Returning that short
  /// batch would look like the end of the collection — the feed would stop
  /// loading early and the older posts behind the withdrawn ones would never
  /// appear. This keeps reading from the last document it saw until it has
  /// [limit] visible posts or the collection runs out. Every round advances the
  /// cursor over at least one document, so the loop ends with the collection.
  Future<
    ({
      List<SubmittedReport> reports,
      DocumentSnapshot<Map<String, dynamic>>? lastDocument,
      bool hasMore,
    })
  >
  _readFeedPage(
    int limit, {
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) async {
    await _warmOwnerTag();
    final reports = <SubmittedReport>[];
    var cursor = startAfter;
    var hasMore = false;

    while (reports.length < limit) {
      final remaining = limit - reports.length;
      var query = _firestore()
          .collection('reports')
          .orderBy('createdAt', descending: true)
          // One extra document tells us whether anything follows this batch.
          .limit(remaining + 1);
      if (cursor != null) {
        query = query.startAfterDocument(cursor);
      }
      final snapshot = await query.get();
      final docs = snapshot.docs;
      if (docs.isEmpty) {
        hasMore = false;
        break;
      }
      hasMore = docs.length > remaining;
      final batch = hasMore ? docs.take(remaining).toList() : docs;
      for (final doc in batch) {
        final report = _fromDocument(doc.id, doc.data());
        if (report != null &&
            !report.isCancelled &&
            !report.isHiddenFromPublic) {
          reports.add(report);
        }
      }
      cursor = batch.last;
      if (!hasMore) break;
    }

    // Firestore leaves out documents that have no `createdAt` field from the
    // ordered query above, so older or seeded reports could never reach the
    // feed. Once the ordered pass has reached the end, scan the collection
    // without an order and add the visible documents the first pass missed.
    if (!hasMore) {
      final seen = reports.map((r) => r.id).toSet();
      final extra = <SubmittedReport>[];
      DocumentSnapshot<Map<String, dynamic>>? scanCursor;
      const scanPage = 200;
      while (true) {
        Query<Map<String, dynamic>> scan = _firestore()
            .collection('reports')
            .limit(scanPage);
        if (scanCursor != null) {
          scan = scan.startAfterDocument(scanCursor);
        }
        final snapshot = await scan.get();
        final docs = snapshot.docs;
        if (docs.isEmpty) break;
        for (final doc in docs) {
          if (seen.contains(doc.id)) continue;
          final report = _fromDocument(doc.id, doc.data());
          if (report == null ||
              report.isCancelled ||
              report.isHiddenFromPublic) {
            continue;
          }
          extra.add(report);
        }
        scanCursor = docs.last;
        if (docs.length < scanPage) break;
      }
      if (extra.isNotEmpty) {
        extra.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        reports.addAll(extra);
      }
    }

    return (reports: reports, lastDocument: cursor, hasMore: hasMore);
  }

  /// How many reports the citizen has filed, for the profile stat.
  Future<int> countMyReports() async {
    final uid = _currentUid();
    if (uid == null) return 0;

    var total = 0;
    try {
      final count = await _firestore()
          .collection('reports')
          .where('reporterId', isEqualTo: uid)
          .count()
          .get();
      total += count.count ?? 0;
    } catch (_) {
      // Keep the other count.
    }
    final ownerTag = await _identity.ensureOwnerTag();
    if (ownerTag != null && ownerTag.isNotEmpty) {
      try {
        final count = await _firestore()
            .collection('reports')
            .where('identityTag', isEqualTo: ownerTag)
            .count()
            .get();
        total += count.count ?? 0;
      } catch (_) {
        // Keep the other count.
      }
    }
    return total;
  }

  /// The reports still waiting on this phone, newest first.
  Future<List<QueuedReport>> pendingReports() async {
    final entries = await _readQueue();
    final items = <QueuedReport>[];
    for (final entry in entries) {
      final report = SubmittedReport.tryFromJson(entry);
      if (report == null) continue;
      items.add(
        QueuedReport(
          report: report.copyWith(status: SubmittedReport.statusPending),
          photo: ReportDraft.decodePhoto(entry['photo']),
        ),
      );
    }
    items.sort((a, b) => b.report.createdAt.compareTo(a.report.createdAt));
    return items;
  }

  /// How many reports are waiting on this phone.
  Future<int> pendingCount() async {
    final entries = await _readQueue();
    var count = 0;
    for (final entry in entries) {
      if (SubmittedReport.tryFromJson(entry) != null) count++;
    }
    return count;
  }

  /// Drops one queued report so it is never sent.
  Future<void> removePending(String id) async {
    final entries = await _readQueue();
    await _writeQueue([
      for (final entry in entries)
        if (entry['id'] != id) entry,
    ]);
  }

  /// Rebuilds a stored report from its Firestore document.
  static SubmittedReport? _fromDocument(String id, Map<String, dynamic> data) {
    // Newer reports name their subcategory in its own field. Older ones kept
    // the subcategory (or the pre-split category) in `category`.
    final storedSubcategory = data['subcategory'];
    final category = IssueCategory.fromStoredKey(
      storedSubcategory is String && storedSubcategory.trim().isNotEmpty
          ? storedSubcategory
          : data['category'],
    );

    final createdAt = switch (data['createdAt']) {
      final Timestamp value => value.toDate(),
      final String value => DateTime.tryParse(value),
      _ => null,
    };
    final updatedAt = switch (data['updatedAt']) {
      final Timestamp value => value.toDate(),
      final String value => DateTime.tryParse(value),
      _ => null,
    };
    final latitude = data['latitude'];
    final longitude = data['longitude'];
    final revision = data['revision'];

    final photoUrls = _stringList(data['photoUrls']);
    if (photoUrls.isEmpty && data['photoUrl'] is String) {
      photoUrls.add(data['photoUrl'] as String);
    }
    final thumbnails = _stringList(data['photoThumbnails']);
    if (thumbnails.isEmpty && data['thumbnailUrl'] is String) {
      thumbnails.add(data['thumbnailUrl'] as String);
    }
    final videoUrl = data['videoUrl'];

    return SubmittedReport(
      id: id,
      category: category,
      description: data['description'] is String
          ? data['description'] as String
          : '',
      // Older documents may have no `createdAt`. Fall back to `updatedAt` so
      // the feed can still sort them instead of stamping them with "now".
      createdAt: createdAt ?? updatedAt ?? DateTime.now(),
      photoUrls: photoUrls,
      photoThumbnails: thumbnails,
      videoUrl: videoUrl is String && videoUrl.isNotEmpty ? videoUrl : null,
      voiceNoteUrl: switch (data['voiceNoteUrl']) {
        final String value when value.trim().isNotEmpty => value,
        _ => null,
      },
      voiceNoteDurationMs: data['voiceNoteDurationMs'] is num
          ? (data['voiceNoteDurationMs'] as num).toInt()
          : null,
      voiceNoteWaveform: _doubleList(data['voiceNoteWaveform']),
      ward: data['ward'] is num ? (data['ward'] as num).toInt() : null,
      municipality: data['municipality'] is String
          ? data['municipality'] as String
          : null,
      latitude: latitude is num ? latitude.toDouble() : null,
      longitude: longitude is num ? longitude.toDouble() : null,
      locationLabel: data['locationLabel'] is String
          ? data['locationLabel'] as String
          : null,
      locationSource: data['locationSource'] is String
          ? data['locationSource'] as String
          : null,
      // Older and seeded documents only carry one of these three names for
      // the author; without a fallback the feed could not tell whose report it
      // was and showed the anonymous "Citizen" label.
      reporterId: data['reporterId'] is String
          ? data['reporterId'] as String
          : (data['authorId'] is String
                ? data['authorId'] as String
                : (data['userId'] is String ? data['userId'] as String : null)),
      authorName: data['authorName'] is String
          ? data['authorName'] as String
          : null,
      authorUsername: data['authorUsername'] is String
          ? data['authorUsername'] as String
          : null,
      authorPhotoUrl: data['authorPhotoUrl'] is String
          ? data['authorPhotoUrl'] as String
          : null,
      authorAvatarColor: data['authorAvatarColor'] is String
          ? data['authorAvatarColor'] as String
          : null,
      contactPhone: _nonEmpty(data['contactPhone'] ?? data['phone']),
      contactEmail: _nonEmpty(data['contactEmail'] ?? data['email']),
      isAnonymous: data['isAnonymous'] == true || data['anonymous'] == true,
      identityTag: _nonEmpty(data['identityTag']),
      likedBy: _uniqueStringList(data['likedBy']),
      priority: ReportPriority.fromValue(data['priority'] ?? data['severity']),
      quickTags: _stringList(data['quickTags']),
      aiSuggestion: AiSuggestion.tryFromJson(data['aiSuggestion']),
      isEmergency: data['isEmergency'] == true,
      upvoteCount: data['upvoteCount'] is num
          ? (data['upvoteCount'] as num).toInt()
          : data['upvotes'] is num
          ? (data['upvotes'] as num).toInt()
          : _uniqueStringList(data['likedBy']).length,
      upvoteTimes: _intList(data['upvoteTimes']),
      downvotedBy: _uniqueStringList(data['downvotedBy']),
      downvoteCount: data['downvoteCount'] is num
          ? (data['downvoteCount'] as num).toInt()
          : _uniqueStringList(data['downvotedBy']).length,
      status: SubmittedReport.statusFrom(data['status']),
      updatedAt: updatedAt,
      revision: revision is num ? revision.toInt() : 0,
      cancellationReason: data['cancellationReason'] is String
          ? data['cancellationReason'] as String
          : null,
      cancelledAt: _parseDate(data['cancelledAt']),
      rejectionReason: _nonEmpty(data['rejectionReason']),
      rejectionNote: _nonEmpty(data['rejectionNote']),
      rejectedAt: _parseDate(data['rejectedAt']),
      reassignedFromWard: data['reassignedFromWard'] is num
          ? (data['reassignedFromWard'] as num).toInt()
          : null,
      transferNote: _nonEmpty(data['transferNote']),
      assignedTeam: _nonEmpty(data['assignedTeam']),
      resolutionPhotos: _stringList(data['resolutionPhotos']),
      resolutionNote: _nonEmpty(data['resolutionNote']),
      resolvedPendingAt: _parseDate(data['resolvedPendingAt']),
      resolvedAt: _parseDate(data['resolvedAt']),
      reopenedAt: _parseDate(data['reopenedAt']),
      reopenPhotos: _stringList(data['reopenPhotos']),
      reopenExplanation: _nonEmpty(data['reopenExplanation']),
      reopenCount: data['reopenCount'] is num
          ? (data['reopenCount'] as num).toInt()
          : 0,
      officerResponse: _nonEmpty(data['officerResponse']),
      officerResponsePhotos: _stringList(data['officerResponsePhotos']),
      officerRespondedAt: _parseDate(data['officerRespondedAt']),
      reinspectionDate: _nonEmpty(data['reinspectionDate']),
      reinspectionTime: _nonEmpty(data['reinspectionTime']),
      reinspectionNote: _nonEmpty(data['reinspectionNote']),
      reinspectionScheduledAt: _parseDate(data['reinspectionScheduledAt']),
      escalationReason: _nonEmpty(data['escalationReason']),
      escalationNote: _nonEmpty(data['escalationNote']),
      escalatedAt: _parseDate(data['escalatedAt']),
      progressNotes: ReportProgressNote.listFrom(data['progressNotes']),
      slaHours: data['slaHours'] is num && (data['slaHours'] as num).toInt() > 0
          ? (data['slaHours'] as num).toInt()
          : 48,
      slaExtendedUntil: _parseDate(data['slaExtendedUntil']),
      slaExtensionReason: _nonEmpty(data['slaExtensionReason']),
      hidden: data['hidden'] == true,
      moderationStatus: _nonEmpty(data['moderationStatus']),
      moderationReason: _nonEmpty(data['moderationReason']),
      moderationNote: _nonEmpty(data['moderationNote']),
      mergedInto: _nonEmpty(data['mergedInto']),
      mergedIntoCode: _nonEmpty(data['mergedIntoCode']),
      mergedAt: _parseDate(data['mergedAt']),
      disputeStatus: _nonEmpty(data['disputeStatus']),
      disputeMessage: _nonEmpty(data['disputeMessage']),
      disputedAt: _parseDate(data['disputedAt']),
      disputeReason: _nonEmpty(data['disputeReason']),
      disputeRound: data['disputeRound'] is num
          ? (data['disputeRound'] as num).toInt()
          : 0,
      disputeDecisionReason: _nonEmpty(data['disputeDecisionReason']),
      appealAvailable: data['appealAvailable'] == true,
      holdUntil: _parseDate(data['holdUntil']),
    );
  }

  /// Watches a single report document for live status, public notice, and SLA updates.
  Stream<SubmittedReport?> watchReport(String reportId) {
    final id = reportId.trim();
    if (id.isEmpty) return Stream<SubmittedReport?>.value(null);
    return FirebaseFirestore.instance
        .collection('reports')
        .doc(id)
        .snapshots()
        .map((doc) {
          final data = doc.data();
          if (!doc.exists || data == null) return null;
          return _fromDocument(doc.id, data);
        });
  }

  static String? _nonEmpty(Object? raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static DateTime? _parseDate(Object? raw) => switch (raw) {
    final Timestamp value => value.toDate(),
    final DateTime value => value,
    final String value => DateTime.tryParse(value),
    _ => null,
  };

  static List<String> _stringList(Object? raw) => [
    if (raw is List)
      for (final value in raw)
        if (value is String && value.isNotEmpty) value,
  ];

  static List<String> _uniqueStringList(Object? raw) {
    final seen = <String>{};
    return [
      if (raw is List)
        for (final value in raw)
          if (value is String && value.isNotEmpty && seen.add(value)) value,
    ];
  }

  static List<int> _intList(Object? raw) => [
    if (raw is List)
      for (final value in raw)
        if (value is num && value.isFinite) value.toInt(),
  ];

  static List<double> _doubleList(Object? raw) => [
    if (raw is List)
      for (final value in raw)
        if (value is num) value.toDouble().clamp(0.0, 1.0),
  ];

  /// Sends reports that were queued while offline.
  ///
  /// Best-effort: entries that still fail stay in the queue. Returns how many
  /// reports were sent.
  Future<int> flushPending() async {
    final uid = _currentUid();
    if (uid == null) return 0;

    final entries = await _readQueue();
    if (entries.isEmpty) return 0;

    await _ensureAuthorProfile();
    final remaining = <Map<String, Object?>>[];
    var sent = 0;
    for (final entry in entries) {
      final report = SubmittedReport.tryFromJson(entry);
      if (report == null) continue;
      try {
        final photoUrls = <String>[];
        final thumbnails = <String>[];

        final payloads = entry['photos'];
        if (payloads is List && payloads.isNotEmpty) {
          for (final payload in payloads) {
            final bytes = ReportMedia.decodeBase64(payload);
            if (bytes == null) continue;
            final uploaded = await _cloudinary.uploadReportPhoto(
              bytes,
              reportId: report.id,
            );
            photoUrls.add(uploaded.url);
            thumbnails.add(uploaded.thumbnailUrl);
          }
        } else {
          // Queue entries written before reports held several attachments.
          final bytes = ReportDraft.decodePhoto(entry['photo']);
          if (bytes != null) {
            final uploaded = await _cloudinary.uploadReportPhoto(
              bytes,
              reportId: report.id,
            );
            photoUrls.add(uploaded.url);
            thumbnails.add(uploaded.thumbnailUrl);
          }
        }

        String? videoUrl;
        final videoPath = entry['videoPath'];
        if (videoPath is String && videoPath.isNotEmpty) {
          final bytes = await _readFile(videoPath);
          if (bytes != null) {
            final uploaded = await _cloudinary.uploadReportVideo(
              bytes,
              reportId: report.id,
            );
            videoUrl = uploaded.url;
          }
        }

        String? voiceNoteUrl;
        var voiceNoteDurationMs = report.voiceNoteDurationMs;
        final voicePath = entry['voiceNotePath'];
        if (voicePath is String && voicePath.isNotEmpty) {
          final bytes = await _readFile(voicePath);
          if (bytes != null) {
            final uploaded = await _cloudinary.uploadReportVoiceNote(
              bytes,
              reportId: report.id,
            );
            voiceNoteUrl = uploaded.url;
            voiceNoteDurationMs ??=
                report.voiceNoteDurationMs ??
                report.voiceNoteDuration.inMilliseconds;
          }
        }

        final ready = report.copyWith(
          photoUrls: photoUrls,
          photoThumbnails: thumbnails,
          videoUrl: videoUrl,
          voiceNoteUrl: voiceNoteUrl,
          voiceNoteDurationMs: voiceNoteDurationMs,
          status: SubmittedReport.statusReported,
        );
        final anonymousIdentity = ready.isAnonymous
            ? await _identity.issue(kind: 'report', id: ready.id)
            : null;
        await _firestore()
            .collection('reports')
            .doc(report.id)
            .set(
              _reportDocument(ready, uid, anonymousIdentity: anonymousIdentity),
            );
        // US-38: a queued emergency report must still alert responders once
        // it reaches Firestore, the same as a direct submission.
        unawaited(afterReportCreated(ready));
        sent++;
      } catch (_) {
        remaining.add(entry);
      }
    }
    await _writeQueue(remaining);
    unawaited(flushPendingEmergencyDispatches());
    return sent;
  }

  /// Saves the author's changes while the ward has not accepted the report.
  ///
  /// Only the category, description and photos can change. The trusted backend
  /// ([backendUrl]) verifies the session, ownership and the status again, bumps
  /// the revision and stamps both edit times, so a modified app cannot revise a
  /// report a ward has already picked up.
  Future<SubmittedReport> editReport({
    required String id,
    required IssueCategory category,
    required String description,
    Uint8List? newPhotoBytes,
  }) async {
    final trimmed = description.trim();
    if (trimmed.length < ReportDraft.minDescriptionLength) {
      throw const ReportActionException('The description is too short.');
    }
    if (trimmed.length > ReportDraft.maxDescriptionLength) {
      throw const ReportActionException('The description is too long.');
    }
    final uid = _currentUid();
    if (uid == null) {
      throw const ReportActionException('Sign in to change a report.');
    }

    final current = await _editableReport(
      _firestore().collection('reports').doc(id),
      uid,
    );

    var photoUrls = current.photoUrls;
    var thumbnails = current.photoThumbnails;
    final replacedPhotoUrl = photoUrls.isEmpty ? null : photoUrls.first;
    if (newPhotoBytes != null && newPhotoBytes.isNotEmpty) {
      final uploaded = await _cloudinary.uploadReportPhoto(
        newPhotoBytes,
        reportId: id,
      );
      // The new picture replaces the first one; the other attachments stay.
      photoUrls = [uploaded.url, ...photoUrls.skip(1)];
      thumbnails = [uploaded.thumbnailUrl, ...thumbnails.skip(1)];
    }

    final result = await _postAuthorAction('/reports/edit', {
      'reportId': id,
      'category': category.desk,
      'subcategory': category.key,
      'description': trimmed,
      'photos': [
        for (var index = 0; index < photoUrls.length; index++)
          {
            'url': photoUrls[index],
            'thumbnailUrl': index < thumbnails.length
                ? thumbnails[index]
                : photoUrls[index],
          },
      ],
    });

    reportsChanged.value++;

    // The picture this edit replaced is no longer referenced anywhere.
    if (replacedPhotoUrl != null) {
      await deleteUploadedMedia([replacedPhotoUrl]);
    }

    return current.copyWith(
      category: category,
      description: trimmed,
      photoUrls: photoUrls,
      photoThumbnails: thumbnails,
      status: SubmittedReport.statusReported,
      revision: result.revision,
      updatedAt: result.updatedAt,
    );
  }

  /// Withdraws a report the ward has not accepted yet, optionally recording
  /// the author's reason.
  ///
  /// The report leaves the community feed immediately but stays in the author's
  /// own list, restorable for [SubmittedReport.restoreWindow].
  Future<SubmittedReport> withdrawReport(String id, {String? reason}) async {
    final uid = _currentUid();
    if (uid == null) {
      throw const ReportActionException('Sign in to withdraw a report.');
    }

    final current = await _editableReport(
      _firestore().collection('reports').doc(id),
      uid,
    );
    final cleanReason = reason?.trim();
    final hasReason = cleanReason != null && cleanReason.isNotEmpty;

    final result = await _postAuthorAction('/reports/withdraw', {
      'reportId': id,
      if (hasReason) 'reason': cleanReason,
    });
    reportsChanged.value++;

    return current.copyWith(
      status: result.status,
      revision: result.revision,
      updatedAt: result.updatedAt,
      cancellationReason: result.cancellationReason,
      clearCancellationReason: result.cancellationReason == null,
      cancelledAt: result.cancelledAt ?? DateTime.now(),
    );
  }

  /// Puts a withdrawn report back on the feed while its restore window is open.
  ///
  /// The window is enforced again by the trusted backend, so a modified app
  /// cannot revive a report the author gave up on weeks ago.
  Future<SubmittedReport> restoreReport(String id) async {
    final uid = _currentUid();
    if (uid == null) {
      throw const ReportActionException('Sign in to restore a report.');
    }

    final current = await _restorableReport(
      _firestore().collection('reports').doc(id),
      uid,
    );

    final result = await _postAuthorAction('/reports/restore', {
      'reportId': id,
    });

    return current.copyWith(
      status: result.status == SubmittedReport.statusCancelled
          ? SubmittedReport.statusReported
          : result.status,
      revision: result.revision,
      updatedAt: result.updatedAt,
      clearCancellationReason: true,
      clearCancelledAt: true,
    );
  }

  /// Re-opens a resolved report within its re-open window (US-41).
  ///
  /// The citizen must attach a fresh photo and explain why the resolution is
  /// unsatisfactory. The trusted backend verifies ownership and the window
  /// against the stored `resolvedAt`, then moves the report to `disputed`, so
  /// it returns to the ward officer's priority queue with the new evidence.
  Future<SubmittedReport> reopenReport({
    required String id,
    required String explanation,
    required Uint8List photoBytes,
  }) async {
    final trimmed = explanation.trim();
    if (trimmed.length < minReopenExplanationLength) {
      throw const ReportActionException(
        'Please explain why the resolution is unsatisfactory.',
      );
    }
    if (trimmed.length > maxReopenExplanationLength) {
      throw const ReportActionException('The explanation is too long.');
    }
    if (photoBytes.isEmpty) {
      throw const ReportActionException(
        'Add a fresh photo that shows the problem remains.',
      );
    }
    final uid = _currentUid();
    if (uid == null) {
      throw const ReportActionException('Sign in to re-open a report.');
    }

    final snapshot = await _firestore().collection('reports').doc(id).get();
    final data = snapshot.data();
    final current = snapshot.exists ? _fromDocument(snapshot.id, data!) : null;
    if (current == null || data == null) {
      throw const ReportActionException('This report is not yours.');
    }
    if (!(await _ownsReportData(data, uid))) {
      throw const ReportActionException('This report is not yours.');
    }
    if (!current.isResolved) {
      throw const ReportActionException(
        'Only a resolved report can be re-opened.',
      );
    }
    if (current.wasReopened) {
      throw const ReportActionException(
        'This report was already re-opened once. It cannot be re-opened again.',
      );
    }
    if (!current.canReopen) {
      throw const ReportActionException(
        'The re-open window for this report has ended.',
      );
    }

    final uploaded = await _cloudinary.uploadReportPhoto(
      photoBytes,
      reportId: id,
    );

    try {
      final result = await _postAuthorAction('/reports/reopen', {
        'reportId': id,
        'explanation': trimmed,
        'photo': {'url': uploaded.url, 'thumbnailUrl': uploaded.thumbnailUrl},
      });
      reportsChanged.value++;
      return current.copyWith(
        status: result.status,
        revision: result.revision,
        updatedAt: result.updatedAt,
        reopenPhotos: [uploaded.url],
        reopenExplanation: trimmed,
        reopenedAt: DateTime.now().toUtc(),
        reopenCount: current.reopenCount + 1,
      );
    } catch (_) {
      // The report was not re-opened, so the fresh photo is now unreferenced.
      await deleteUploadedMedia([uploaded.url]);
      rethrow;
    }
  }

  /// Permanently deletes one of the citizen's own reports.
  ///
  /// The trusted backend verifies the session and ownership, removes the
  /// Firestore document and destroys every Cloudinary asset the report
  /// referenced, so the report is gone from the feed, My reports and the
  /// CDN. Allowed while the ward has not accepted the report, or while a
  /// withdrawn report is still inside its restore window.
  Future<void> deleteReport(String id) async {
    final uid = _currentUid();
    if (uid == null) {
      throw const ReportActionException('Sign in to delete a report.');
    }

    final current = await fetchReport(id);
    if (current == null) {
      // Already gone: deleting again succeeds from the citizen's point of
      // view, so the report disappears from every list either way.
      reportsChanged.value++;
      return;
    }
    final mine =
        current.reporterId == uid ||
        (current.isAnonymous &&
            current.identityTag != null &&
            current.identityTag == await _identity.ensureOwnerTag());
    if (!mine) {
      throw const ReportActionException('This report is not yours.');
    }
    if (!current.canEditOrWithdraw && !current.isCancelled) {
      throw const ReportLockedException();
    }
    if (current.isCancelled && !current.canRestore) {
      throw const ReportActionException(
        'The 10-day restore window for this report has ended.',
      );
    }

    await _postAuthorAction('/reports/delete', {
      'reportId': id,
    }, notFoundIsSuccess: true);
    reportsChanged.value++;
  }

  /// Asks the trusted backend to delete media no report points at any more.
  ///
  /// Destroying a Cloudinary asset needs the API secret, which never ships in
  /// the app, so the worker signs the request. Best effort: a failure only
  /// leaves the asset on the CDN, and nothing the citizen sees depends on it.
  Future<void> deleteUploadedMedia(List<String> urls) async {
    final targets = <String>{
      for (final url in urls)
        if (url.trim().isNotEmpty) url.trim(),
    }.toList();
    if (targets.isEmpty) return;

    try {
      await _postAuthorAction('/reports/delete-media', {'urls': targets});
    } catch (_) {
      // The report itself is already saved either way.
    }
  }

  /// Calls the trusted backend for an author action and returns what it
  /// committed.
  ///
  /// The lock is enforced there, not here: this re-reads the report for a quick
  /// local check, but the worker re-verifies the Firebase session, ownership
  /// and the ward's acceptance before writing.
  Future<
    ({
      int revision,
      DateTime updatedAt,
      String status,
      String? cancellationReason,
      DateTime? cancelledAt,
    })
  >
  _postAuthorAction(
    String path,
    Map<String, Object?> body, {
    bool notFoundIsSuccess = false,
  }) async {
    final headers = <String, String>{'Content-Type': 'application/json'};
    String? token;
    try {
      token = await FirebaseAuth.instance.currentUser?.getIdToken();
    } catch (_) {
      token = null;
    }
    if (token == null || token.isEmpty) {
      throw const ReportActionException('Sign in to change a report.');
    }
    headers['Authorization'] = 'Bearer $token';

    final http.Response response;
    try {
      response = await http
          .post(
            Uri.parse('$backendUrl$path'),
            headers: headers,
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 30));
    } catch (_) {
      throw const ReportActionException(
        'Could not reach NagarSathi. Check your connection and try again.',
      );
    }

    var payload = const <String, dynamic>{};
    if (response.body.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) payload = Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }

    if (response.statusCode == 409) {
      final reason = payload['error'];
      throw ReportLockedException(
        reason is String && reason.trim().isNotEmpty
            ? reason.trim()
            : 'The report is no longer editable.',
      );
    }
    if (response.statusCode == 404 && notFoundIsSuccess) {
      return (
        revision: 0,
        updatedAt: DateTime.now(),
        status: 'deleted',
        cancellationReason: null,
        cancelledAt: null,
      );
    }
    if (response.statusCode != 200) {
      if (response.statusCode == 401) {
        throw const ReportActionException('Sign in again to change a report.');
      }
      final message = payload['error'];
      throw ReportActionException(
        message is String && message.trim().isNotEmpty
            ? message.trim()
            : 'The report could not be updated.',
      );
    }

    final report = payload['report'];
    if (report is! Map) {
      throw const ReportActionException('The report could not be updated.');
    }
    final revision = report['revision'];
    final status = report['status'];
    final reason = report['cancellationReason'];
    final cancelledAt = report['cancelledAt'];
    return (
      revision: revision is num ? revision.toInt() : 0,
      updatedAt: DateTime.tryParse('${report['updatedAt']}') ?? DateTime.now(),
      status: status is String ? status : SubmittedReport.statusReported,
      cancellationReason: reason is String && reason.isNotEmpty ? reason : null,
      cancelledAt: cancelledAt is String
          ? DateTime.tryParse(cancelledAt)
          : null,
    );
  }

  /// Re-reads the report and refuses the change if it is not the caller's or
  /// the ward has already moved it forward.
  Future<SubmittedReport> _editableReport(
    DocumentReference<Map<String, dynamic>> ref,
    String uid,
  ) async {
    final snapshot = await ref.get();
    final data = snapshot.data();
    final report = snapshot.exists ? _fromDocument(snapshot.id, data!) : null;
    if (report == null || data == null) {
      throw const ReportActionException('This report is not yours.');
    }
    if (!(await _ownsReportData(data, uid))) {
      throw const ReportActionException('This report is not yours.');
    }
    if (!report.canEditOrWithdraw) throw const ReportLockedException();
    return report;
  }

  /// The report stores the author's name so the feed can show it without a
  /// per-report lookup. The profile is normally loaded already; if it is not
  /// (first launch, offline queue), load it before writing instead of storing
  /// an empty name that the feed renders as "Citizen".
  Future<void> _ensureAuthorProfile() async {
    final profile = ProfileService.instance.notifier.value;
    if (profile != null && profile.displayName.trim().isNotEmpty) return;
    try {
      await ProfileService.instance.loadProfile();
    } catch (_) {
      // The report still goes out; the feed resolves the name later.
    }
  }

  String _authorName(SubmittedReport report) {
    final profileName =
        ProfileService.instance.notifier.value?.displayName.trim() ?? '';
    if (profileName.isNotEmpty) return profileName;
    final authName =
        FirebaseAuth.instance.currentUser?.displayName?.trim() ?? '';
    if (authName.isNotEmpty) return authName;
    return report.authorName?.trim() ?? '';
  }

  /// Callback email the ward office can use for this report.
  ///
  /// The wizard never asks for contact details: the citizen files from a signed
  /// in account, so the account's email is the one the ward should call on.
  /// Without it the case screen had nothing to show but "Not provided".
  String? _contactEmail(SubmittedReport report) {
    final stored = report.contactEmail?.trim() ?? '';
    if (stored.isNotEmpty) return stored;
    try {
      final email = FirebaseAuth.instance.currentUser?.email?.trim() ?? '';
      return email.isEmpty ? null : email;
    } catch (_) {
      return null;
    }
  }

  String? _contactPhone(SubmittedReport report) {
    final stored = report.contactPhone?.trim() ?? '';
    if (stored.isNotEmpty) return stored;
    try {
      final phone =
          FirebaseAuth.instance.currentUser?.phoneNumber?.trim() ?? '';
      return phone.isEmpty ? null : phone;
    } catch (_) {
      return null;
    }
  }

  /// Re-reads a withdrawn report and refuses the restore when it is not the
  /// caller's or its restore window has closed.
  Future<SubmittedReport> _restorableReport(
    DocumentReference<Map<String, dynamic>> ref,
    String uid,
  ) async {
    final snapshot = await ref.get();
    final data = snapshot.data();
    final report = snapshot.exists ? _fromDocument(snapshot.id, data!) : null;
    if (report == null || data == null) {
      throw const ReportActionException('This report is not yours.');
    }
    if (!(await _ownsReportData(data, uid))) {
      throw const ReportActionException('This report is not yours.');
    }
    if (!report.isCancelled) {
      throw const ReportActionException(
        'Only a withdrawn report can be restored.',
      );
    }
    if (!report.canRestore) {
      throw const ReportActionException(
        'The 10-day restore window for this report has ended.',
      );
    }
    return report;
  }

  /// Loads the citizen's own keyed tag so feed cards know their anonymous
  /// posts. A failure never blocks the feed.
  Future<void> _warmOwnerTag() async {
    try {
      await _identity.ensureOwnerTag();
    } catch (_) {}
  }

  /// Whether the stored document belongs to [uid]. An anonymous report has no
  /// plain UID, so the citizen's own keyed identity tag decides.
  Future<bool> _ownsReportData(Map<String, dynamic> data, String uid) async {
    if (data['reporterId'] == uid ||
        data['userId'] == uid ||
        data['authorId'] == uid) {
      return true;
    }
    if (data['isAnonymous'] != true) return false;
    final tag = data['identityTag'];
    if (tag is! String || tag.isEmpty) return false;
    final ownTag = await _identity.ensureOwnerTag();
    return ownTag != null && ownTag == tag;
  }

  Map<String, Object?> _reportDocument(
    SubmittedReport report,
    String uid, {
    AnonymousIdentity? anonymousIdentity,
  }) {
    final profile = ProfileService.instance.notifier.value;
    final anonymous = report.isAnonymous;
    if (anonymous && anonymousIdentity == null) {
      throw StateError('An anonymous report needs an encrypted identity.');
    }
    return {
      // US-35: an anonymous report stores no name, phone, email or UID. Only
      // the backend can decrypt the sealed identity, and the keyed tag lets
      // the backend and the author manage the report.
      if (anonymous) ...{
        'identityCipher': anonymousIdentity!.cipher,
        'identityTag': anonymousIdentity.tag,
      } else ...{
        'reporterId': uid,
        'userId': uid,
        'authorId': uid,
        'authorName': _authorName(report),
        'authorUsername': profile?.username,
        'authorPhotoUrl': profile?.photoUrl ?? report.authorPhotoUrl,
        'authorAvatarColor': profile?.avatarColor ?? report.authorAvatarColor,
        'contactPhone': _contactPhone(report),
        'contactEmail': _contactEmail(report),
      },
      'isAnonymous': anonymous,
      'category': report.category.desk,
      'subcategory': report.category.key,
      'desk': report.category.desk,
      'trackingCode': report.trackingCode,
      'description': report.description,
      'photoUrl': report.photoUrl,
      'thumbnailUrl': report.thumbnailUrl,
      'photoUrls': report.photoUrls,
      'photoThumbnails': report.photoThumbnails,
      'photoCount': report.photoCount,
      'videoUrl': report.videoUrl,
      'hasVideo': report.hasVideo,
      'voiceNoteUrl': report.voiceNoteUrl,
      'voiceNoteDurationMs': report.voiceNoteDurationMs,
      'voiceNoteWaveform': report.voiceNoteWaveform,
      'hasVoiceNote': report.hasVoiceNote,
      'ward': report.ward,
      'municipality': report.municipality,
      'latitude': report.latitude,
      'longitude': report.longitude,
      'locationLabel': report.locationLabel,
      'locationSource': report.locationSource,
      // The severity the citizen accepted (or the AI read) is what ward triage
      // sorts by, so it belongs on the document, not only on the device.
      'priority': report.priority.key,
      'quickTags': report.quickTags,
      if (report.isEmergency) 'isEmergency': true,
      if (report.isEmergency) 'rapidResponse': true,
      if (report.aiSuggestion != null)
        'aiSuggestion': report.aiSuggestion!.toJson(),
      'status': SubmittedReport.statusReported,
      'createdAt': Timestamp.fromDate(report.createdAt),
      'clientCreatedAt': report.createdAt.toUtc().toIso8601String(),
    };
  }

  /// Keeps the queued photos as bytes but points at the clip on disk: a 20 MB
  /// video has no business being base64-encoded into preferences.
  Future<void> _enqueue(SubmittedReport report, ReportDraft draft) async {
    final entries = await _readQueue();
    final photos = [
      for (final photo in draft.photos)
        if (photo.bytes != null) base64Encode(photo.bytes!),
    ];
    final videoPath = draft.firstVideo?.path;
    final voicePath = draft.voiceNote?.path;
    entries.add({
      ...report.copyWith(status: SubmittedReport.statusPending).toJson(),
      if (photos.isNotEmpty) 'photos': photos,
      if (videoPath != null && videoPath.isNotEmpty) 'videoPath': videoPath,
      if (voicePath != null && voicePath.isNotEmpty) 'voiceNotePath': voicePath,
    });
    await _writeQueue(entries);
  }

  Future<Uint8List?> _readVideo(ReportMedia video) async {
    final path = video.path;
    if (path == null || path.isEmpty) return null;
    return _readFile(path);
  }

  Future<Uint8List?> _readVoiceNote(ReportMedia voice) async {
    final path = voice.path;
    if (path == null || path.isEmpty) return null;
    return _readFile(path);
  }

  Future<Uint8List?> _readFile(String path) async {
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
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

  /// Whether a Firestore failure is worth retrying. Only connection and
  /// server-side trouble is; anything the rules reject is permanent.
  static bool _isRetryable(FirebaseException error) {
    return switch (error.code) {
      'unavailable' ||
      'deadline-exceeded' ||
      'resource-exhausted' ||
      'aborted' ||
      'internal' ||
      'cancelled' ||
      'network-request-failed' => true,
      _ => false,
    };
  }

  String? _currentUid() {
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      // Firebase is not initialised (offline demo or widget tests).
      return null;
    }
  }

  /// Whether this phone is still signed in to an account that exists.
  ///
  /// Reloading a deleted or disabled account fails with `user-not-found` or
  /// `user-disabled`; the session is cleared so the person is sent back to
  /// sign-in instead of retrying with an account that is gone.
  Future<bool> _accountRemoved() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return true;
      await user.reload();
      return false;
    } on FirebaseAuthException catch (error) {
      if (error.code == 'user-not-found' || error.code == 'user-disabled') {
        try {
          await FirebaseAuth.instance.signOut();
        } catch (_) {
          // Already signed out.
        }
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  FirebaseFirestore _firestore() => FirebaseFirestore.instance;

  static String _newReportId() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final salt = now % 9973;
    return 'rep_${now}_$salt';
  }
}
