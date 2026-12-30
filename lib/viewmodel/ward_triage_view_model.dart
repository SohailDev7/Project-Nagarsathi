import 'dart:async';
import 'dart:math' as math;

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../model/civic_report.dart';
import '../model/official_comment.dart';
import '../model/issue_category.dart';
import '../model/report_progress.dart';
import '../model/ward_triage_decision.dart';
import '../repo/ward_triage_service.dart';

enum WardTriageSort {
  mostRecent('Most recent'),
  priority('Priority'),
  upvotes('Upvotes');

  const WardTriageSort(this.label);

  final String label;
}

/// US-34 priority score: category urgency first, then the total upvotes, then
/// the rolling upvote velocity (max 50 weighted upvotes, double weight).
/// Velocity is computed from timestamps at [now], so it decays by itself.
double wardPriorityScore(SubmittedReport report, DateTime now) =>
    report.priority.rank * 100 +
    math.min(report.upvoteCount, 100) +
    math.min(report.upvoteVelocityAt(now), 50) * 2;

enum WardCategoryFilter {
  all('All'),
  roads('Roads'),
  sanitation('Sanitation'),
  lighting('Lighting'),
  water('Water');

  const WardCategoryFilter(this.label);

  final String label;

  bool matches(IssueCategory category) => switch (this) {
    WardCategoryFilter.all => true,
    WardCategoryFilter.roads =>
      category.desk == 'roads' || category.key == 'pothole',
    WardCategoryFilter.sanitation =>
      category.desk == 'sanitation' || category.key == 'waste',
    WardCategoryFilter.lighting =>
      category.desk == 'electricity' || category.key == 'streetlight',
    WardCategoryFilter.water =>
      category.desk == 'water' ||
          category.desk == 'drainage' ||
          category.key == 'water' ||
          category.key == 'sewer',
  };
}

class WardTriageViewModel extends ChangeNotifier {
  WardTriageViewModel({
    WardTriageService? service,
    VoidCallback? onNewReportChime,
    Stream<List<SubmittedReport>>? reportsStream,
  }) : _service = service ?? const WardTriageService(),
       _onNewReportChime = onNewReportChime ?? _defaultChime,
       _overrideStream = reportsStream;

  final WardTriageService _service;
  final VoidCallback _onNewReportChime;
  final Stream<List<SubmittedReport>>? _overrideStream;

  StreamSubscription<List<SubmittedReport>>? _subscription;
  int? _wardNumber;
  bool _hasBoundWard = false;
  bool _initialSnapshotLoaded = false;
  bool _loading = false;
  String? _error;

  WardTriageSort _sort = WardTriageSort.mostRecent;
  WardCategoryFilter _categoryFilter = WardCategoryFilter.all;
  ReportPriority? _priorityFilter;

  final List<SubmittedReport> _allWardReports = [];
  final Set<String> _knownReportIds = {};
  final Map<String, String> _knownStatuses = {};
  final Set<String> _unreadIds = {};
  final Set<String> _updatingReportIds = {};
  final Set<String> _commentingReportIds = {};
  String? _actionError;
  String? _commentError;

  int? get wardNumber => _wardNumber;
  bool get isLoading => _loading;
  String? get error => _error;
  String? get actionError => _actionError;
  String? get commentError => _commentError;
  WardTriageSort get sort => _sort;
  WardCategoryFilter get categoryFilter => _categoryFilter;
  ReportPriority? get priorityFilter => _priorityFilter;

  int get unreadCount => _unreadIds.length;
  int get totalWardReports => _allWardReports.length;

  bool isUnread(String reportId) => _unreadIds.contains(reportId);
  bool isUpdating(String reportId) => _updatingReportIds.contains(reportId);
  bool isCommenting(String reportId) =>
      _commentingReportIds.contains(reportId);

  /// Active emergency hazard submissions that bypass the standard ward queue
  /// and trigger instant rapid-response alerts (US-37).
  List<SubmittedReport> get emergencyReports {
    final items = _allWardReports.where((report) {
      if (_wardNumber != null && report.ward != _wardNumber) return false;
      if (!report.isEmergency) return false;
      if (report.isCancelled || report.isRejected) return false;
      if (report.status == SubmittedReport.statusResolved) return false;
      return true;
    }).toList();
    items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return items;
  }

  /// Active reports the citizen re-opened (US-41). The queue shows these in a
  /// prominent orange banner, most urgent (earliest deadline) first.
  List<SubmittedReport> get disputedReports {
    final items = _allWardReports.where((report) {
      if (_wardNumber != null && report.ward != _wardNumber) return false;
      if (report.isCancelled || report.isRejected) return false;
      return report.isDisputed;
    }).toList();
    items.sort((a, b) {
      final left = a.disputeDeadline ?? DateTime.now();
      final right = b.disputeDeadline ?? DateTime.now();
      return left.compareTo(right);
    });
    return items;
  }

  /// Active reports marked High or Critical (emergency hazards included).
  List<SubmittedReport> get highPriorityReports {
    final items = _allWardReports.where((report) {
      if (_wardNumber != null && report.ward != _wardNumber) return false;
      if (report.isCancelled || report.isRejected) return false;
      if (report.status == SubmittedReport.statusResolved) return false;
      return report.priority.rank >= ReportPriority.high.rank ||
          report.isEmergency;
    }).toList();
    final now = DateTime.now();
    items.sort(
      (a, b) =>
          wardPriorityScore(b, now).compareTo(wardPriorityScore(a, now)),
    );
    return items;
  }

  /// Everything on the Priority tab: re-opened reports first, then High and
  /// Critical priority reports, without duplicates.
  List<SubmittedReport> get priorityReports {
    final seen = <String>{};
    return [
      for (final report in disputedReports)
        if (seen.add(report.id)) report,
      for (final report in highPriorityReports)
        if (seen.add(report.id)) report,
    ];
  }

  List<SubmittedReport> get filteredReports {
    final items = _allWardReports.where((report) {
      if (_wardNumber != null && report.ward != _wardNumber) return false;
      if (report.isCancelled) return false;
      // Active emergency hazards bypass the standard queue into [emergencyReports].
      if (report.isEmergency &&
          !report.isRejected &&
          report.status != SubmittedReport.statusResolved) {
        return false;
      }
      if (!_categoryFilter.matches(report.category)) return false;
      if (_priorityFilter != null && report.priority != _priorityFilter) {
        return false;
      }
      return true;
    }).toList();

    final now = DateTime.now();
    items.sort((a, b) {
      switch (_sort) {
        case WardTriageSort.mostRecent:
          return b.createdAt.compareTo(a.createdAt);
        case WardTriageSort.priority:
          // US-41: a re-opened report goes to the top of the priority queue.
          final byDisputed =
              (b.isDisputed ? 1 : 0).compareTo(a.isDisputed ? 1 : 0);
          if (byDisputed != 0) return byDisputed;
          final byScore = wardPriorityScore(
            b,
            now,
          ).compareTo(wardPriorityScore(a, now));
          if (byScore != 0) return byScore;
          return b.createdAt.compareTo(a.createdAt);
        case WardTriageSort.upvotes:
          final byUpvotes = b.upvoteCount.compareTo(a.upvoteCount);
          if (byUpvotes != 0) return byUpvotes;
          final byVelocity = b
              .upvoteVelocityAt(now)
              .compareTo(a.upvoteVelocityAt(now));
          if (byVelocity != 0) return byVelocity;
          final byPriority = b.priority.rank.compareTo(a.priority.rank);
          if (byPriority != 0) return byPriority;
          return b.createdAt.compareTo(a.createdAt);
      }
    });

    return items;
  }

  void bindToWard(int? wardNumber) {
    if (_hasBoundWard && _wardNumber == wardNumber) return;

    _hasBoundWard = true;
    _wardNumber = wardNumber;
    _subscription?.cancel();
    _subscription = null;
    _initialSnapshotLoaded = false;
    _allWardReports.clear();
    _knownReportIds.clear();
    _knownStatuses.clear();
    _unreadIds.clear();
    _error = null;

    final stream = _overrideStream ?? _service.watchWardReports(wardNumber);
    if (stream == null) {
      _loading = false;
      notifyListeners();
      return;
    }

    _loading = true;
    notifyListeners();

    _subscription = stream.listen(
      _ingestSnapshot,
      onError: (Object error) {
        _loading = false;
        _error = 'Could not load ward reports.';
        notifyListeners();
      },
    );
  }

  @visibleForTesting
  void ingestReports(List<SubmittedReport> incoming) =>
      _ingestSnapshot(incoming);

  void _ingestSnapshot(List<SubmittedReport> incoming) {
    final strictlyWard = incoming.where((report) {
      if (report.isCancelled) return false;
      if (_wardNumber != null && report.ward != _wardNumber) return false;
      return true;
    }).toList();

    var hasNewReport = false;
    if (_initialSnapshotLoaded) {
      for (final report in strictlyWard) {
        if (!_knownReportIds.contains(report.id)) {
          _unreadIds.add(report.id);
          hasNewReport = true;
        } else if (report.isDisputed &&
            _knownStatuses[report.id] != SubmittedReport.statusDisputed) {
          // US-41: a citizen re-opened a resolved report, so it needs a fresh
          // look in the ward queue.
          _unreadIds.add(report.id);
          hasNewReport = true;
        }
      }
    }

    _knownReportIds
      ..clear()
      ..addAll(strictlyWard.map((report) => report.id));
    _knownStatuses
      ..clear()
      ..addEntries(
        strictlyWard.map((report) => MapEntry(report.id, report.status)),
      );
    _allWardReports
      ..clear()
      ..addAll(strictlyWard);
    _initialSnapshotLoaded = true;
    _loading = false;
    _error = null;

    if (hasNewReport) _onNewReportChime();

    notifyListeners();
  }

  void setSort(WardTriageSort value) {
    if (_sort == value) return;
    _sort = value;
    notifyListeners();
  }

  void setCategoryFilter(WardCategoryFilter value) {
    if (_categoryFilter == value) return;
    _categoryFilter = value;
    notifyListeners();
  }

  void setPriorityFilter(ReportPriority? value) {
    if (_priorityFilter == value) return;
    _priorityFilter = value;
    notifyListeners();
  }

  void markRead(String reportId) {
    if (_unreadIds.remove(reportId)) notifyListeners();
  }

  void markAllRead() {
    if (_unreadIds.isEmpty) return;
    _unreadIds.clear();
    notifyListeners();
  }

  /// Approves or advances a report's triage status (`under_review` or
  /// `in_progress`). Resolving goes through [resolveReport] so proof is saved.
  Future<bool> updateReportStatus(String reportId, String nextStatus) async {
    if (_updatingReportIds.contains(reportId)) return false;
    _updatingReportIds.add(reportId);
    _actionError = null;
    notifyListeners();

    try {
      await _service.updateReportStatus(reportId: reportId, status: nextStatus);
      final index = _allWardReports.indexWhere((r) => r.id == reportId);
      if (index != -1) {
        _allWardReports[index] = _allWardReports[index].copyWith(
          status: nextStatus,
          updatedAt: DateTime.now().toUtc(),
        );
      }
      _unreadIds.remove(reportId);
      return true;
    } on WardTriageException catch (error) {
      _actionError = error.message;
      return false;
    } on FirebaseException catch (error) {
      _actionError = error.code == 'permission-denied'
          ? 'Permission denied by Firestore rules. Deploy firestore.rules and ensure your staff record is active.'
          : (error.message ?? 'Could not update report status.');
      return false;
    } catch (_) {
      _actionError = 'Could not update report status.';
      return false;
    } finally {
      _updatingReportIds.remove(reportId);
      notifyListeners();
    }
  }

  /// Issues a formal SLA extension notice and updates the local report state immediately.
  Future<bool> extendSla({
    required String reportId,
    required DateTime extendedUntil,
    required String reason,
  }) {
    final text = reason.trim();
    return _runDecision(
      reportId,
      () => _service.extendSla(
        reportId: reportId,
        extendedUntil: extendedUntil,
        reason: text,
      ),
      (report) => report.copyWith(
        slaExtendedUntil: extendedUntil,
        slaExtensionReason: text,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  /// Adds an official ward comment to a report (US-27 Phase 3).
  Future<bool> addOfficialComment(String reportId, String text) async {
    if (_commentingReportIds.contains(reportId)) return false;
    _commentingReportIds.add(reportId);
    _commentError = null;
    notifyListeners();

    try {
      await _service.addOfficialComment(reportId: reportId, text: text);
      return true;
    } on WardTriageException catch (error) {
      _commentError = error.message;
      return false;
    } on ArgumentError catch (error) {
      final message = error.message;
      _commentError = message is String && message.trim().isNotEmpty
          ? message.trim()
          : 'Write a valid comment.';
      return false;
    } on FirebaseException catch (error) {
      _commentError = error.code == 'permission-denied'
          ? 'Permission denied by Firestore rules. Ensure your staff record is active.'
          : (error.message ?? 'Could not add the comment.');
      return false;
    } catch (_) {
      _commentError = 'Could not add the comment.';
      return false;
    } finally {
      _commentingReportIds.remove(reportId);
      notifyListeners();
    }
  }

  /// Loads this report's stored official comments, oldest first.
  Future<List<OfficialComment>> loadOfficialComments(String reportId) =>
      _service.loadOfficialComments(reportId);

  /// The ward takes the report in.
  Future<bool> acceptReport(String reportId) {
    return _runDecision(
      reportId,
      () => _service.acceptReport(reportId: reportId),
      (report) => report.copyWith(
        status: SubmittedReport.statusAccepted,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  /// The ward refuses the report and the citizen gets the official reason.
  Future<bool> rejectReport({
    required String reportId,
    required TriageRejectionReason reason,
    String? note,
  }) {
    final text = (note ?? '').trim();
    return _runDecision(
      reportId,
      () =>
          _service.rejectReport(reportId: reportId, reason: reason, note: text),
      (report) => report.copyWith(
        status: SubmittedReport.statusRejected,
        rejectionReason: reason.wire,
        rejectionNote: text.isEmpty ? '' : text,
        rejectedAt: DateTime.now().toUtc(),
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  /// The ward marks the report resolved with a note and proof photos.
  Future<bool> resolveReport({
    required String reportId,
    required List<Uint8List> photos,
    required String note,
  }) async {
    final text = note.trim();
    final now = DateTime.now().toUtc();
    var urls = const <String>[];
    return _runDecision(
      reportId,
      () async {
        urls = await _service.resolveReport(
          reportId: reportId,
          note: text,
          photos: photos,
        );
      },
      (report) => report.copyWith(
        status: SubmittedReport.statusResolved,
        resolutionNote: text,
        resolutionPhotos: urls,
        resolvedAt: now,
        updatedAt: now,
      ),
    );
  }

  /// Answers the citizen's dispute with a reply and evidence photos.
  Future<bool> respondToDispute({
    required String reportId,
    required String response,
    required List<Uint8List> photos,
  }) async {
    final text = response.trim();
    final now = DateTime.now().toUtc();
    var urls = const <String>[];
    return _runDecision(
      reportId,
      () async {
        urls = await _service.respondToDispute(
          reportId: reportId,
          response: text,
          photos: photos,
        );
      },
      (report) => report.copyWith(
        status: SubmittedReport.statusDisputed,
        officerResponse: text,
        officerResponsePhotos: urls,
        officerRespondedAt: now,
        updatedAt: now,
      ),
    );
  }

  /// Schedules a field re-inspection for a disputed report.
  Future<bool> scheduleReinspection({
    required String reportId,
    required String date,
    required String time,
    required String note,
  }) {
    final text = note.trim();
    final now = DateTime.now().toUtc();
    return _runDecision(
      reportId,
      () => _service.scheduleReinspection(
        reportId: reportId,
        date: date,
        time: time,
        note: text,
      ),
      (report) => report.copyWith(
        status: SubmittedReport.statusReinspectionScheduled,
        reinspectionDate: date,
        reinspectionTime: time,
        reinspectionNote: text,
        reinspectionScheduledAt: now,
        updatedAt: now,
      ),
    );
  }

  /// Escalates a disputed report to the municipality dashboard.
  Future<bool> escalateDispute({
    required String reportId,
    required String reason,
    required String note,
  }) {
    final reasonText = reason.trim();
    final text = note.trim();
    final now = DateTime.now().toUtc();
    return _runDecision(
      reportId,
      () => _service.escalateDispute(
        reportId: reportId,
        reason: reasonText,
        note: text,
      ),
      (report) => report.copyWith(
        status: SubmittedReport.statusEscalated,
        escalationReason: reasonText,
        escalationNote: text,
        escalatedAt: now,
        updatedAt: now,
      ),
    );
  }

  /// Posts a public progress note the citizen can read.
  Future<bool> postProgressNote(String reportId, String body) {
    final text = body.trim();
    return _runDecision(
      reportId,
      () => _service.postProgressNote(reportId: reportId, body: text),
      (report) => report.copyWith(
        progressNotes: [
          ReportProgressNote(
            id: '${DateTime.now().toUtc().microsecondsSinceEpoch}',
            body: text,
            createdAt: DateTime.now().toUtc(),
          ),
          ...report.progressNotes,
        ],
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  /// Posts a staff-only internal note. The citizen never sees it.
  Future<bool> postInternalNote(String reportId, String body) async {
    if (_updatingReportIds.contains(reportId)) return false;
    _updatingReportIds.add(reportId);
    _actionError = null;
    notifyListeners();
    try {
      await _service.postInternalNote(reportId: reportId, body: body.trim());
      return true;
    } on WardTriageException catch (error) {
      _actionError = error.message;
      return false;
    } on FirebaseException catch (error) {
      _actionError = error.code == 'permission-denied'
          ? 'Permission denied by Firestore rules. Deploy firestore.rules and ensure your staff record is active.'
          : (error.message ?? 'Could not post the internal note.');
      return false;
    } catch (_) {
      _actionError = 'Could not post the internal note.';
      return false;
    } finally {
      _updatingReportIds.remove(reportId);
      notifyListeners();
    }
  }

  /// Moves the report to another ward, so it leaves this officer's queue.
  Future<bool> reassignReport({
    required String reportId,
    required int fromWard,
    required int toWard,
    required String note,
  }) {
    final text = note.trim();
    return _runDecision(
      reportId,
      () => _service.reassignReport(
        reportId: reportId,
        fromWard: fromWard,
        toWard: toWard,
        note: text,
      ),
      (report) => report.copyWith(
        status: SubmittedReport.statusReported,
        ward: toWard,
        reassignedFromWard: fromWard,
        transferNote: text,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  /// Puts a rejected report back in the queue.
  Future<bool> reopenReport(String reportId) {
    return _runDecision(
      reportId,
      () => _service.reopenReport(reportId: reportId),
      (report) => report.copyWith(
        status: SubmittedReport.statusReported,
        clearRejection: true,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  /// Runs one triage write and keeps the row in step with it.
  Future<bool> _runDecision(
    String reportId,
    Future<void> Function() action,
    SubmittedReport Function(SubmittedReport report) patch,
  ) async {
    if (_updatingReportIds.contains(reportId)) return false;
    _updatingReportIds.add(reportId);
    _actionError = null;
    notifyListeners();

    try {
      await action();
      final index = _allWardReports.indexWhere((r) => r.id == reportId);
      if (index != -1) _allWardReports[index] = patch(_allWardReports[index]);
      _unreadIds.remove(reportId);
      return true;
    } on WardTriageException catch (error) {
      _actionError = error.message;
      return false;
    } on ArgumentError catch (error) {
      final message = error.message;
      _actionError = message is String && message.trim().isNotEmpty
          ? message.trim()
          : 'Could not update report status.';
      return false;
    } on FirebaseException catch (error) {
      _actionError = error.code == 'permission-denied'
          ? 'Permission denied by Firestore rules. Deploy firestore.rules and ensure your staff record is active.'
          : (error.message ?? 'Could not update report status.');
      return false;
    } catch (_) {
      _actionError = 'Could not update report status.';
      return false;
    } finally {
      _updatingReportIds.remove(reportId);
      notifyListeners();
    }
  }

  static void _defaultChime() {
    SystemSound.play(SystemSoundType.alert);
    HapticFeedback.mediumImpact();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
