import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/civic_report.dart';
import '../models/issue_category.dart';
import '../models/report_media.dart';
import 'cloudinary_service.dart';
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

/// Thrown when the ward already accepted a report, so the author may no longer
/// edit or withdraw it.
class ReportLockedException implements Exception {
  const ReportLockedException();

  @override
  String toString() => 'ReportLockedException';
}

/// Thrown when the server refused a submission outright, so keeping it in the
/// retry queue would promise a delivery that can never happen.
class ReportRejectedException implements Exception {
  const ReportRejectedException(this.code);

  final String code;

  @override
  String toString() => 'ReportRejectedException($code)';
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
    );

    final uid = _currentUid();
    if (uid != null) {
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
          }
        }

        report = report.copyWith(
          photoUrls: photoUrls,
          photoThumbnails: thumbnails,
          videoUrl: videoUrl,
        );
        await _ensureAuthorProfileLoaded();
        await _firestore()
            .collection('reports')
            .doc(id)
            .set(_reportDocument(report, uid));
        await clearDraft();
        return ReportOutcome(report: report, queued: false);
      } on FirebaseException catch (error) {
        // A refused write (rules, bad data) fails again on every retry, so the
        // citizen is told instead of being promised an automatic send.
        if (!_isRetryable(error)) {
          debugPrint(
            'Report ${report.id} was refused by the server: '
            '${error.code} — ${error.message}',
          );
          throw ReportRejectedException(error.code);
        }
        // A transient failure falls through to the on-device queue.
      } catch (_) {
        // Fall through to the on-device queue.
      }
    }

    report = report.copyWith(status: SubmittedReport.statusPending);
    await _enqueue(report, draft);
    await clearDraft();
    return ReportOutcome(report: report, queued: true);
  }

  /// UID of the currently signed-in user, or null outside Firebase auth.
  String? get currentUserId => _currentUid();

  static final Map<String, _AuthorCard> _authorCache = {};

  /// Community feed across all citizens, newest first.
  Future<List<SubmittedReport>> allReports({int limit = 60}) async {
    final snapshot = await _firestore()
        .collection('reports')
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .get();
    final reports = <SubmittedReport>[];
    for (final doc in snapshot.docs) {
      final report = _fromDocument(doc.id, doc.data());
      if (report != null && !report.isCancelled) reports.add(report);
    }
    reports.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return _enrichAuthors(reports);
  }

  Future<List<SubmittedReport>> _enrichAuthors(
    List<SubmittedReport> reports,
  ) async {
    final missingUids = <String>{};
    for (final report in reports) {
      final uid = report.reporterId;
      if (uid == null || uid.isEmpty) continue;
      if (_needsAuthorLookup(report) && !_authorCache.containsKey(uid)) {
        missingUids.add(uid);
      }
    }

    if (missingUids.isNotEmpty) {
      await Future.wait([
        for (final uid in missingUids) _fetchPublicAuthor(uid),
      ]);
    }

    return [
      for (final report in reports) _applyCachedAuthor(report),
    ];
  }

  static bool _needsAuthorLookup(SubmittedReport report) =>
      report.authorUsername == null ||
      report.authorName == null ||
      (report.authorPhotoUrl == null && report.authorAvatarColor == null);

  Future<void> _fetchPublicAuthor(String uid) async {
    try {
      final doc = await _firestore()
          .collection('public_profiles')
          .doc(uid)
          .get();
      final data = doc.data();
      if (!doc.exists || data == null) return;
      _authorCache[uid] = _AuthorCard(
        name: _cleanString(data['name']),
        username: _cleanString(data['username']),
        photoUrl: _cleanString(data['photoUrl']),
        avatarColor: _cleanString(data['avatarColor']),
      );
    } catch (_) {
      // Rules not deployed or offline: skip without failing the feed.
    }
  }

  static SubmittedReport _applyCachedAuthor(SubmittedReport report) {
    final uid = report.reporterId;
    if (uid == null) return report;
    final cached = _authorCache[uid];
    if (cached == null) return report;
    return report.copyWith(
      authorName: report.authorName ?? cached.name,
      authorUsername: report.authorUsername ?? cached.username,
      authorPhotoUrl: report.authorPhotoUrl ?? cached.photoUrl,
      authorAvatarColor: report.authorAvatarColor ?? cached.avatarColor,
    );
  }

  /// The signed-in citizen's own reports, newest first.
  ///
  /// Reads from `reports` where this citizen is the reporter, which is what the
  /// Firestore rules allow them to read. Sorted here because an equality filter
  /// with an `orderBy` would need a composite index.
  Future<List<SubmittedReport>> myReports({int limit = 20}) async {
    final uid = _currentUid();
    if (uid == null) return const [];

    try {
      final snapshot = await _firestore()
          .collection('reports')
          .where('reporterId', isEqualTo: uid)
          .limit(limit)
          .get();
      final reports = <SubmittedReport>[];
      for (final doc in snapshot.docs) {
        final report = _fromDocument(doc.id, doc.data());
        if (report != null) reports.add(report);
      }
      reports.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return reports;
    } catch (_) {
      return const [];
    }
  }

  /// How many reports the citizen has filed, for the profile stat.
  Future<int> countMyReports() async {
    final uid = _currentUid();
    if (uid == null) return 0;

    try {
      final count = await _firestore()
          .collection('reports')
          .where('reporterId', isEqualTo: uid)
          .count()
          .get();
      return count.count ?? 0;
    } catch (_) {
      return 0;
    }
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
  static SubmittedReport? _fromDocument(
    String id,
    Map<String, dynamic> data,
  ) {
    final category = IssueCategory.fromStoredKey(data['category']);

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
    final reporterRaw =
        data['reporterId'] ?? data['userId'] ?? data['authorId'];

    // Reports written before multi-photo support carry one `photoUrl`.
    final photoUrls = _stringList(data['photoUrls']);
    if (photoUrls.isEmpty && data['photoUrl'] is String) {
      photoUrls.add(data['photoUrl'] as String);
    }
    final thumbnails = _stringList(data['photoThumbnails']);
    if (thumbnails.isEmpty && data['thumbnailUrl'] is String) {
      thumbnails.add(data['thumbnailUrl'] as String);
    }

    return SubmittedReport(
      id: id,
      category: category,
      description: data['description'] is String
          ? data['description'] as String
          : '',
      createdAt: createdAt ?? DateTime.now(),
      photoUrls: photoUrls,
      photoThumbnails: thumbnails,
      videoUrl:
          data['videoUrl'] is String && (data['videoUrl'] as String).isNotEmpty
          ? data['videoUrl'] as String
          : null,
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
      status: SubmittedReport.statusFrom(data['status']),
      updatedAt: updatedAt,
      revision: revision is num ? revision.toInt() : 0,
      cancellationReason: data['cancellationReason'] is String
          ? data['cancellationReason'] as String
          : null,
      reporterId: reporterRaw is String && reporterRaw.isNotEmpty
          ? reporterRaw
          : null,
      authorName: _cleanString(data['authorName']),
      authorUsername: _cleanString(data['authorUsername']),
      authorPhotoUrl: _cleanString(data['authorPhotoUrl']),
      authorAvatarColor: _cleanString(data['authorAvatarColor']),
    );
  }

  static List<String> _stringList(Object? raw) => [
    if (raw is List)
      for (final value in raw)
        if (value is String && value.isNotEmpty) value,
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

        final ready = report.copyWith(
          photoUrls: photoUrls,
          photoThumbnails: thumbnails,
          videoUrl: videoUrl,
          status: SubmittedReport.statusReported,
        );
        await _ensureAuthorProfileLoaded();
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

  /// Revises a report the ward has not accepted yet.
  ///
  /// Uploads a replacement photo when one was picked, bumps the revision and
  /// keeps the routed desk in step with the chosen category.
  Future<void> editReport({
    required String id,
    required IssueCategory category,
    required String description,
    Uint8List? newPhotoBytes,
  }) async {
    final doc = _firestore().collection('reports').doc(id);
    final snapshot = await doc.get();
    final data = snapshot.data();
    if (!snapshot.exists || data == null) {
      throw const ReportRejectedException('missing-report');
    }
    if (data['status'] != SubmittedReport.statusReported) {
      throw const ReportLockedException();
    }

    final photoUrls = _stringList(data['photoUrls']);
    if (photoUrls.isEmpty && data['photoUrl'] is String) {
      photoUrls.add(data['photoUrl'] as String);
    }
    final thumbnails = _stringList(data['photoThumbnails']);
    if (thumbnails.isEmpty && data['thumbnailUrl'] is String) {
      thumbnails.add(data['thumbnailUrl'] as String);
    }

    if (newPhotoBytes != null && newPhotoBytes.isNotEmpty) {
      final uploaded = await _cloudinary.uploadReportPhoto(
        newPhotoBytes,
        reportId: id,
      );
      photoUrls
        ..clear()
        ..add(uploaded.url);
      thumbnails
        ..clear()
        ..add(uploaded.thumbnailUrl);
    }

    final now = Timestamp.now();
    await doc.update({
      'category': category.key,
      'desk': category.desk,
      'description': description.trim(),
      'photoUrl': photoUrls.isEmpty ? null : photoUrls.first,
      'thumbnailUrl': thumbnails.isEmpty ? null : thumbnails.first,
      'photoUrls': photoUrls,
      'photoThumbnails': thumbnails,
      'photoCount': photoUrls.length,
      'revision': FieldValue.increment(1),
      'editedAt': now,
      'updatedAt': now,
    });
  }

  /// Withdraws (deletes) a report the ward has not accepted yet.
  Future<void> withdrawReport(String id, {String? reason = ''}) async {
    final doc = _firestore().collection('reports').doc(id);
    final snapshot = await doc.get();
    final data = snapshot.data();
    if (!snapshot.exists || data == null) {
      throw const ReportRejectedException('missing-report');
    }
    final status = data['status'];
    if (status != SubmittedReport.statusReported &&
        status != SubmittedReport.statusCancelled) {
      throw const ReportLockedException();
    }

    await doc.delete();
  }

  Future<void> _ensureAuthorProfileLoaded() async {
    final current = ProfileService.instance.notifier.value;
    if (current != null &&
        current.displayName.trim().isNotEmpty &&
        current.username != null) {
      return;
    }
    try {
      await ProfileService.instance.loadProfile();
    } catch (_) {}
  }

  static String? _cleanString(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  String? _currentAuthorName(SubmittedReport report) {
    final explicit = _cleanString(report.authorName);
    if (explicit != null) return explicit;
    final profileName = _cleanString(
      ProfileService.instance.notifier.value?.displayName,
    );
    if (profileName != null) return profileName;
    try {
      return _cleanString(FirebaseAuth.instance.currentUser?.displayName);
    } catch (_) {
      return null;
    }
  }

  Map<String, Object?> _reportDocument(SubmittedReport report, String uid) {
    final profile = ProfileService.instance.notifier.value;
    final authorName = _currentAuthorName(report);
    final authorUsername =
        _cleanString(report.authorUsername) ?? _cleanString(profile?.username);
    final authorPhotoUrl =
        _cleanString(report.authorPhotoUrl) ?? _cleanString(profile?.photoUrl);
    final authorAvatarColor =
        _cleanString(report.authorAvatarColor) ??
        _cleanString(profile?.avatarColor);
    return {
      'reporterId': uid,
      'userId': uid,
      'authorId': uid,
      if (authorName != null) 'authorName': authorName,
      if (authorUsername != null) 'authorUsername': authorUsername,
      if (authorPhotoUrl != null) 'authorPhotoUrl': authorPhotoUrl,
      if (authorAvatarColor != null) 'authorAvatarColor': authorAvatarColor,
      'category': report.category.key,
      'desk': report.category.desk,
      'description': report.description,
      'photoUrl': report.photoUrl,
      'thumbnailUrl': report.thumbnailUrl,
      'photoUrls': report.photoUrls,
      'photoThumbnails': report.photoThumbnails,
      'photoCount': report.photoCount,
      'videoUrl': report.videoUrl,
      'hasVideo': report.hasVideo,
      'ward': report.ward,
      'municipality': report.municipality,
      'latitude': report.latitude,
      'longitude': report.longitude,
      'locationLabel': report.locationLabel,
      'locationSource': report.locationSource,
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
    entries.add({
      ...report.copyWith(status: SubmittedReport.statusPending).toJson(),
      if (photos.isNotEmpty) 'photos': photos,
      if (videoPath != null && videoPath.isNotEmpty) 'videoPath': videoPath,
    });
    await _writeQueue(entries);
  }

  Future<Uint8List?> _readVideo(ReportMedia video) async {
    final path = video.path;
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

  FirebaseFirestore _firestore() => FirebaseFirestore.instance;

  static String _newReportId() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final salt = now % 9973;
    return 'rep_${now}_$salt';
  }
}

class _AuthorCard {
  const _AuthorCard({
    this.name,
    this.username,
    this.photoUrl,
    this.avatarColor,
  });

  final String? name;
  final String? username;
  final String? photoUrl;
  final String? avatarColor;
}
