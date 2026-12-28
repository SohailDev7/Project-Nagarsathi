import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

/// Reads a Firebase ID token. Overridable so tests do not need Firebase.
typedef ModerationTokenReader = Future<String?> Function();

/// Thrown when a moderation action cannot be completed.
class ModerationException implements Exception {
  const ModerationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// One AI-suggested duplicate report for a primary report.
class DuplicateMatch {
  const DuplicateMatch({
    required this.reportId,
    required this.trackingCode,
    required this.confidence,
    required this.reason,
    this.description = '',
    this.category = '',
    this.ward,
    this.createdAt,
    this.upvoteCount = 0,
    this.likeCount = 0,
  });

  final String reportId;
  final String trackingCode;

  /// 0..1 confidence from the AI provider.
  final double confidence;

  /// Short explanation of why the provider thinks it is the same issue.
  final String reason;

  final String description;
  final String category;
  final int? ward;
  final DateTime? createdAt;
  final int upvoteCount;
  final int likeCount;

  int get confidencePercent => (confidence * 100).round();

  static DuplicateMatch? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final reportId = (raw['reportId'] ?? '').toString().trim();
    if (reportId.isEmpty) return null;
    final confidence = raw['confidence'] is num
        ? (raw['confidence'] as num).toDouble()
        : 0.0;
    return DuplicateMatch(
      reportId: reportId,
      trackingCode: (raw['trackingCode'] ?? '').toString().trim(),
      confidence: confidence.clamp(0.0, 1.0).toDouble(),
      reason: (raw['reason'] ?? '').toString().trim(),
      description: (raw['description'] ?? '').toString().trim(),
      category: (raw['category'] ?? '').toString().trim(),
      ward: raw['ward'] is num ? (raw['ward'] as num).toInt() : null,
      createdAt: DateTime.tryParse((raw['createdAt'] ?? '').toString()),
      upvoteCount: raw['upvoteCount'] is num
          ? (raw['upvoteCount'] as num).toInt()
          : 0,
      likeCount: raw['likeCount'] is num
          ? (raw['likeCount'] as num).toInt()
          : 0,
    );
  }
}

/// Result of merging one duplicate report into a primary master report.
class MergeResult {
  const MergeResult({
    required this.primaryReportId,
    required this.primaryTrackingCode,
    required this.duplicateReportId,
    required this.duplicateTrackingCode,
    required this.upvoteCount,
    required this.subscriberCount,
    required this.commentsMerged,
  });

  final String primaryReportId;
  final String primaryTrackingCode;
  final String duplicateReportId;
  final String duplicateTrackingCode;
  final int upvoteCount;
  final int subscriberCount;
  final int commentsMerged;
}

/// Result of a one-click flag action.
class FlagResult {
  const FlagResult({
    required this.trackingCode,
    required this.reason,
    required this.inAppNotice,
    required this.emailStatus,
    this.alreadyFlagged = false,
    this.holdUntil,
    this.holdDays = 7,
  });

  final String trackingCode;
  final String reason;

  /// True when a warning row was added to the author's in-app bell.
  final bool inAppNotice;

  /// `sent`, `failed` or `skipped`.
  final String emailStatus;

  final bool alreadyFlagged;

  /// End of the 7-day hold. The report is deleted after this time.
  final DateTime? holdUntil;

  final int holdDays;

  bool get emailed => emailStatus == 'sent';
}

/// One side of a duplicate pair found by the batch scan.
class DuplicatePairSide {
  const DuplicatePairSide({
    required this.reportId,
    required this.trackingCode,
    this.description = '',
    this.ward,
    this.createdAt,
  });

  final String reportId;
  final String trackingCode;
  final String description;
  final int? ward;
  final DateTime? createdAt;

  String get code => trackingCode.trim().isEmpty ? reportId : trackingCode.trim();

  static DuplicatePairSide? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final reportId = (raw['reportId'] ?? '').toString().trim();
    if (reportId.isEmpty) return null;
    return DuplicatePairSide(
      reportId: reportId,
      trackingCode: (raw['trackingCode'] ?? '').toString().trim(),
      description: (raw['description'] ?? '').toString().trim(),
      ward: raw['ward'] is num ? (raw['ward'] as num).toInt() : null,
      createdAt: DateTime.tryParse((raw['createdAt'] ?? '').toString()),
    );
  }
}

/// A possible duplicate pair found by the batch scan.
class DuplicatePair {
  const DuplicatePair({
    required this.pairId,
    required this.confidence,
    required this.reason,
    required this.reportA,
    required this.reportB,
    this.category = '',
  });

  final String pairId;
  final double confidence;
  final String reason;
  final String category;

  /// Older report by default (the suggested master).
  final DuplicatePairSide reportA;
  final DuplicatePairSide reportB;

  int get confidencePercent => (confidence * 100).round();

  static DuplicatePair? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final pairId = (raw['pairId'] ?? '').toString().trim();
    final a = DuplicatePairSide.tryFromJson(raw['reportA']);
    final b = DuplicatePairSide.tryFromJson(raw['reportB']);
    if (pairId.isEmpty || a == null || b == null) return null;
    final confidence = raw['confidence'] is num
        ? (raw['confidence'] as num).toDouble()
        : 0.0;
    return DuplicatePair(
      pairId: pairId,
      confidence: confidence.clamp(0.0, 1.0).toDouble(),
      reason: (raw['reason'] ?? '').toString().trim(),
      category: (raw['category'] ?? '').toString().trim(),
      reportA: a,
      reportB: b,
    );
  }
}

/// Progress of the batch duplicate scan.
class DuplicateScanState {
  const DuplicateScanState({
    required this.status,
    required this.scanned,
    required this.pairsFound,
    this.aiChecks = 0,
    this.provider,
    this.error,
  });

  /// `running`, `done` or `error`.
  final String status;
  final int scanned;
  final int pairsFound;
  final int aiChecks;
  final String? provider;
  final String? error;

  bool get isRunning => status == 'running';
  bool get isDone => status == 'done';
  bool get hasError => status == 'error' || (error ?? '').trim().isNotEmpty;

  static DuplicateScanState? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    int readInt(Object? value) => value is num ? value.toInt() : 0;
    final status = (raw['status'] ?? '').toString().trim();
    if (status.isEmpty) return null;
    return DuplicateScanState(
      status: status,
      scanned: readInt(raw['scanned']),
      pairsFound: readInt(raw['pairsFound']),
      aiChecks: readInt(raw['aiChecks']),
      provider: raw['provider']?.toString(),
      error: raw['error']?.toString(),
    );
  }
}

/// Current scan progress plus the open duplicate pairs to review.
class DuplicateScanSnapshot {
  const DuplicateScanSnapshot({
    this.scan,
    this.pairs = const [],
    this.openCount = 0,
  });

  final DuplicateScanState? scan;
  final List<DuplicatePair> pairs;
  final int openCount;

  static DuplicateScanSnapshot fromJson(Map<String, dynamic> payload) {
    final rawPairs = payload['pairs'];
    return DuplicateScanSnapshot(
      scan: DuplicateScanState.tryFromJson(payload['scan']),
      pairs: rawPairs is List
          ? [for (final entry in rawPairs) ?DuplicatePair.tryFromJson(entry)]
          : const [],
      openCount: payload['openCount'] is num
          ? (payload['openCount'] as num).toInt()
          : 0,
    );
  }
}

/// One duplicate that could not be merged during a group merge.
class GroupMergeFailure {
  const GroupMergeFailure({required this.reportId, required this.error});

  final String reportId;
  final String error;
}

/// Result of merging many duplicates into one master report.
class GroupMergeResult {
  const GroupMergeResult({
    required this.primaryReportId,
    required this.primaryTrackingCode,
    required this.upvoteCount,
    required this.subscriberCount,
    required this.commentsMerged,
    required this.mergedReportIds,
    required this.failed,
  });

  final String primaryReportId;
  final String primaryTrackingCode;
  final int upvoteCount;
  final int subscriberCount;
  final int commentsMerged;
  final List<String> mergedReportIds;
  final List<GroupMergeFailure> failed;

  int get mergedCount => mergedReportIds.length;
}

/// One row of the moderation history log.
class ModerationLogEntry {
  const ModerationLogEntry({
    required this.id,
    required this.action,
    this.adminEmail = '',
    this.adminId = '',
    this.reportId = '',
    this.trackingCode = '',
    this.reason = '',
    this.note = '',
    this.decision = '',
    this.createdAt,
  });

  final String id;
  final String action;
  final String adminEmail;
  final String adminId;
  final String reportId;
  final String trackingCode;
  final String reason;
  final String note;
  final String decision;
  final DateTime? createdAt;

  bool get isRestoreDecision => action == 'resolve_dispute' && decision == 'restore';

  static ModerationLogEntry? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    String text(String key) => (raw[key] ?? '').toString().trim();
    final action = text('action');
    if (action.isEmpty) return null;
    return ModerationLogEntry(
      id: text('id'),
      action: action,
      adminEmail: text('adminEmail'),
      adminId: text('adminId'),
      reportId: text('reportId'),
      trackingCode: text('trackingCode'),
      reason: text('reason'),
      note: text('note'),
      decision: text('decision'),
      createdAt: DateTime.tryParse(text('createdAt')),
    );
  }
}

/// Client for the report moderation endpoints on the central worker
/// (`workers/central-worker`).
///
/// The central worker already holds the Firebase service account and Gmail
/// secrets, so moderation needs no extra secrets there. AI duplicate suggestions
/// are handed to the moderation worker, which holds only GEMINI_API_KEY / GROQ_API_KEY.
class ModerationService {
  ModerationService({
    this.client,
    String? backendUrl,
    this.idTokenReader,
    this.timeout = const Duration(seconds: 60),
  }) : _backendUrl = (backendUrl ?? defaultBackendUrl).trim();

  static const String defaultBackendUrl =
      'https://nagarsathi-central.sohailk2064.workers.dev';

  static final ModerationService instance = ModerationService();

  final http.Client? client;
  final ModerationTokenReader? idTokenReader;
  final Duration timeout;
  final String _backendUrl;

  /// AI-assisted duplicate suggestions for one report.
  Future<List<DuplicateMatch>> findDuplicates(String reportId) async {
    final payload = await _post('/moderation/duplicate-candidates', {
      'reportId': reportId,
    });
    final rawMatches = payload['matches'];
    if (rawMatches is! List) return const [];
    return [
      for (final entry in rawMatches) ?DuplicateMatch.tryFromJson(entry),
    ];
  }

  /// Starts (or restarts) a batch duplicate scan of every report.
  Future<DuplicateScanState?> startDuplicateScan() async {
    final payload = await _post('/moderation/duplicate-scan/start', const {});
    return DuplicateScanState.tryFromJson(payload['scan']);
  }

  /// Runs one small batch of the scan and returns the new progress.
  Future<DuplicateScanState?> stepDuplicateScan() async {
    final payload = await _post(
      '/moderation/duplicate-scan/step',
      const {},
      timeout: const Duration(seconds: 120),
    );
    return DuplicateScanState.tryFromJson(payload['scan']);
  }

  /// Reads the scan progress and the open duplicate pairs.
  Future<DuplicateScanSnapshot> duplicateScanStatus() async {
    final payload = await _post('/moderation/duplicate-scan/status', const {});
    return DuplicateScanSnapshot.fromJson(payload);
  }

  /// Marks a scanned pair as `merged` or `dismissed` (not a duplicate).
  Future<void> resolveDuplicatePair({
    required String pairId,
    required String outcome,
  }) async {
    await _post('/moderation/duplicate-pair/resolve', {
      'pairId': pairId,
      'outcome': outcome,
    });
  }

  /// Links [duplicateReportId] to [primaryReportId] as its master report.
  Future<MergeResult> merge({
    required String primaryReportId,
    required String duplicateReportId,
    String? primaryTrackingCode,
    String? duplicateTrackingCode,
  }) async {
    final payload = await _post('/moderation/merge-duplicate', {
      'primaryReportId': primaryReportId,
      'duplicateReportId': duplicateReportId,
    });
    final primary = payload['primary'] is Map
        ? Map<String, dynamic>.from(payload['primary'] as Map)
        : const <String, dynamic>{};
    final duplicate = payload['duplicate'] is Map
        ? Map<String, dynamic>.from(payload['duplicate'] as Map)
        : const <String, dynamic>{};
    int readInt(Object? value) => value is num ? value.toInt() : 0;
    return MergeResult(
      primaryReportId: (primary['reportId'] ?? primaryReportId).toString(),
      primaryTrackingCode:
          (primary['trackingCode'] ?? primaryTrackingCode ?? '').toString(),
      duplicateReportId: (duplicate['reportId'] ?? duplicateReportId).toString(),
      duplicateTrackingCode:
          (duplicate['trackingCode'] ?? duplicateTrackingCode ?? '').toString(),
      upvoteCount: readInt(primary['upvoteCount']),
      subscriberCount: readInt(primary['subscriberCount']),
      commentsMerged: readInt(primary['commentsMerged']),
    );
  }

  /// One-click flag. `reason` is `spam`, `false` or `abusive`.
  Future<FlagResult> flag({
    required String reportId,
    String reason = 'spam',
    String? note,
    String? trackingCode,
  }) async {
    final cleanNote = note?.trim();
    final payload = await _post('/moderation/flag-spam', {
      'reportId': reportId,
      'reason': reason,
      if (cleanNote != null && cleanNote.isNotEmpty) 'note': cleanNote,
    });
    final warning = payload['warning'] is Map
        ? Map<String, dynamic>.from(payload['warning'] as Map)
        : const <String, dynamic>{};
    return FlagResult(
      trackingCode: (payload['trackingCode'] ?? trackingCode ?? '').toString(),
      reason: (payload['reason'] ?? reason).toString(),
      inAppNotice: warning['inApp'] == true,
      emailStatus: (warning['email'] ?? 'skipped').toString(),
      alreadyFlagged: payload['alreadyFlagged'] == true,
      holdUntil: DateTime.tryParse((payload['holdUntil'] ?? '').toString()),
      holdDays: payload['holdDays'] is num
          ? (payload['holdDays'] as num).toInt()
          : 7,
    );
  }

  /// Result of merging many duplicates into one master report.
  Future<GroupMergeResult> mergeGroup({
    required String primaryReportId,
    required List<String> duplicateReportIds,
  }) async {
    final payload = await _post('/moderation/merge-group', {
      'primaryReportId': primaryReportId,
      'duplicateReportIds': duplicateReportIds,
    });
    final rawMerged = payload['mergedReportIds'];
    final rawFailed = payload['failed'];
    final primary = payload['primary'] is Map
        ? Map<String, dynamic>.from(payload['primary'] as Map)
        : const <String, dynamic>{};
    return GroupMergeResult(
      primaryReportId: (primary['reportId'] ?? primaryReportId).toString(),
      primaryTrackingCode: (primary['trackingCode'] ?? '').toString(),
      upvoteCount: primary['upvoteCount'] is num
          ? (primary['upvoteCount'] as num).toInt()
          : 0,
      subscriberCount: primary['subscriberCount'] is num
          ? (primary['subscriberCount'] as num).toInt()
          : 0,
      commentsMerged: primary['commentsMerged'] is num
          ? (primary['commentsMerged'] as num).toInt()
          : 0,
      mergedReportIds: rawMerged is List
          ? [for (final entry in rawMerged) entry.toString()]
          : const [],
      failed: rawFailed is List
          ? [
              for (final entry in rawFailed)
                if (entry is Map)
                  GroupMergeFailure(
                    reportId: (entry['reportId'] ?? '').toString(),
                    error: (entry['error'] ?? '').toString(),
                  ),
            ]
          : const [],
    );
  }

  /// Moderation history log, newest first.
  Future<List<ModerationLogEntry>> history() async {
    final payload = await _post('/moderation/history', const {});
    final raw = payload['entries'];
    if (raw is! List) return const [];
    return [
      for (final entry in raw) ?ModerationLogEntry.tryFromJson(entry),
    ];
  }

  /// Puts a restored report back on a 7-day hold.
  Future<void> undoRestore({required String reportId, String? note}) async {
    final cleanNote = note?.trim();
    await _post('/moderation/undo-restore', {
      'reportId': reportId,
      if (cleanNote != null && cleanNote.isNotEmpty) 'note': cleanNote,
    });
  }

  /// Lets the report author dispute a flag from the warning notice.
  Future<void> dispute({
    required String reportId,
    String reason = 'other',
    String? message,
  }) async {
    final cleanMessage = message?.trim();
    await _post('/moderation/dispute-flag', {
      'reportId': reportId,
      'reason': reason,
      if (cleanMessage != null && cleanMessage.isNotEmpty) 'message': cleanMessage,
    });
  }

  /// Admin decision on a disputed flag: `restore` or `uphold`.
  Future<void> resolveDispute({
    required String reportId,
    required String decision,
    String? reason,
    String? note,
  }) async {
    final cleanNote = note?.trim();
    await _post('/moderation/resolve-dispute', {
      'reportId': reportId,
      'decision': decision,
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      if (cleanNote != null && cleanNote.isNotEmpty) 'note': cleanNote,
    });
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, Object?> body, {
    Duration? timeout,
  }) async {
    final token = await _readToken();
    if (token == null || token.isEmpty) {
      throw const ModerationException('Sign in to continue.');
    }
    final httpClient = client ?? http.Client();
    final http.Response response;
    try {
      response = await httpClient
          .post(
            Uri.parse('$_backendUrl$path'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode(body),
          )
          .timeout(timeout ?? this.timeout);
    } on TimeoutException {
      throw const ModerationException(
        'The moderation service timed out. Check your connection and try again.',
      );
    } catch (_) {
      throw const ModerationException(
        'Could not reach the moderation service. Check your connection and try again.',
      );
    } finally {
      if (client == null) httpClient.close();
    }

    var payload = const <String, dynamic>{};
    if (response.body.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) payload = Map<String, dynamic>.from(decoded);
      } catch (_) {
        // Leave the payload empty; the status code still reports the failure.
      }
    }

    if (response.statusCode != 200) {
      if (response.statusCode == 401) {
        throw const ModerationException(
          'Sign in again to use moderation tools.',
        );
      }
      final message = payload['error'];
      throw ModerationException(
        message is String && message.trim().isNotEmpty
            ? message.trim()
            : 'The moderation service could not complete that request.',
      );
    }
    return payload;
  }

  Future<String?> _readToken() async {
    final reader = idTokenReader;
    if (reader != null) return reader();
    try {
      return await FirebaseAuth.instance.currentUser?.getIdToken();
    } catch (_) {
      return null;
    }
  }
}
