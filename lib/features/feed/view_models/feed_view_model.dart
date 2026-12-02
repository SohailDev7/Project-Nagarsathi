import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../l10n/app_strings.dart';
import '../../../models/civic_report.dart';
import '../../../models/municipality.dart';
import '../../../models/user_profile.dart';
import '../../../services/category_service.dart';
import '../../../services/comment_service.dart';
import '../../../services/profile_service.dart';
import '../../../services/report_service.dart';

/// Which slice of the community feed is shown.
enum FeedFilter { all, myWard, kmc, lmc }

/// Result of a like toggle so the view can tell the citizen what happened.
enum FeedActionStatus { success, signedOut, failed }

/// Result of withdrawing a report.
enum ReportWithdrawStatus { withdrew, locked, failed }

/// Owns the community feed: paging, filtering, optimistic likes, comment
/// previews and report withdrawal. The view only renders this state and
/// handles navigation, sheets and snackbars.
class FeedViewModel extends ChangeNotifier {
  FeedViewModel({ReportService? reportService, CommentService? commentService})
    : _service = reportService ?? ReportService.instance,
      _commentService = commentService ?? CommentService.instance;

  final ReportService _service;
  final CommentService _commentService;

  List<SubmittedReport> _reports = const [];
  bool _loading = true;
  bool _failed = false;
  FeedFilter _filter = FeedFilter.all;
  String? _busyReportId;
  int _currentLimit = 20;
  bool _hasMore = true;
  bool _loadingMore = false;
  bool _disposed = false;
  final Map<String, CommentPreview> _commentPreviews = {};

  List<SubmittedReport> get reports => _reports;
  bool get loading => _loading;
  bool get failed => _failed;
  FeedFilter get filter => _filter;
  String? get busyReportId => _busyReportId;
  int get currentLimit => _currentLimit;
  bool get hasMore => _hasMore;
  bool get loadingMore => _loadingMore;
  CommentService get commentService => _commentService;

  /// Report service, exposed so the view can resolve the current user id.
  ReportService get reportService => _service;
  String? get currentUserId => _service.currentUserId;

  CommentPreview previewFor(String reportId) =>
      _commentPreviews[reportId] ?? CommentPreview.empty;

  /// Whether more pages should be fetched while scrolling.
  bool get wantsMore =>
      !_loadingMore && _hasMore && !_loading && _filter == FeedFilter.all;

  /// Loads categories and the signed-in profile, then the first page.
  void start() {
    unawaited(
      CategoryService.instance.ensureLoaded().whenComplete(() {
        _notify();
      }),
    );
    if (ProfileService.instance.notifier.value == null) {
      unawaited(ProfileService.instance.loadProfile());
    }
    unawaited(load());
  }

  Future<void> load({bool showSpinner = false}) async {
    if (showSpinner) {
      _loading = true;
      _notify();
    }
    try {
      _currentLimit = 20;
      final reports = await _service.allReports(limit: _currentLimit);
      if (_disposed) return;
      _reports = reports;
      _hasMore = reports.length >= _currentLimit;
      _loading = false;
      _failed = false;
      notifyListeners();
      _loadPreviews(reports);
    } catch (_) {
      if (_disposed) return;
      _loading = false;
      _failed = true;
      notifyListeners();
    }
  }

  Future<void> loadMore() async {
    if (_loadingMore || !_hasMore) return;
    _loadingMore = true;
    notifyListeners();
    try {
      _currentLimit += 20;
      final reports = await _service.allReports(limit: _currentLimit);
      if (_disposed) return;
      final existingIds = _reports.map((r) => r.id).toSet();
      final newReports = reports
          .where((r) => !existingIds.contains(r.id))
          .toList();
      _reports = reports;
      _hasMore = reports.length >= _currentLimit && newReports.isNotEmpty;
      _loadingMore = false;
      notifyListeners();
      if (newReports.isNotEmpty) _loadPreviews(newReports);
    } catch (_) {
      if (_disposed) return;
      _loadingMore = false;
      notifyListeners();
    }
  }

  void _loadPreviews(List<SubmittedReport> reports) {
    for (final report in reports) {
      unawaited(
        _commentService.preview(report.id).then((preview) {
          if (_disposed) return;
          _commentPreviews[report.id] = preview;
          notifyListeners();
        }),
      );
    }
  }

  /// Re-reads a single comment preview after the comments sheet changed it.
  void refreshPreview(String reportId) {
    _commentService.invalidate(reportId);
    unawaited(
      _commentService.preview(reportId, refresh: true).then((preview) {
        if (_disposed) return;
        _commentPreviews[reportId] = preview;
        notifyListeners();
      }),
    );
  }

  void setFilter(FeedFilter next) {
    if (_filter == next) return;
    _filter = next;
    notifyListeners();
  }

  /// The feed keeps the "My ward" filter only while a home ward is saved.
  /// Called while the view builds, so it never notifies on its own.
  void reconcileFilter(UserProfile? profile) {
    if (profile?.homeWard == null && _filter == FeedFilter.myWard) {
      _filter = FeedFilter.all;
    }
  }

  List<SubmittedReport> filteredReports(UserProfile? profile) {
    return switch (_filter) {
      FeedFilter.all => _reports,
      FeedFilter.myWard => [
        for (final report in _reports)
          if (_matchesHomeWard(report, profile)) report,
      ],
      FeedFilter.kmc => [
        for (final report in _reports)
          if (report.municipality != null &&
              Municipality.fromValue(report.municipality) == Municipality.kmc)
            report,
      ],
      FeedFilter.lmc => [
        for (final report in _reports)
          if (report.municipality != null &&
              Municipality.fromValue(report.municipality) == Municipality.lmc)
            report,
      ],
    };
  }

  bool _matchesHomeWard(SubmittedReport report, UserProfile? profile) {
    final ward = profile?.homeWard;
    if (ward == null || report.ward != ward) return false;
    final homeMuni = profile?.homeMunicipality;
    if (homeMuni == null || report.municipality == null) return true;
    return Municipality.fromValue(report.municipality) ==
        Municipality.fromValue(homeMuni);
  }

  bool isMine(SubmittedReport report) {
    final uid = _service.currentUserId;
    return uid != null && report.reporterId == uid;
  }

  /// Shareable one-line summary of a report.
  String shareText(SubmittedReport report, AppStrings strings) {
    final ward = _wardBadge(report);
    final place = report.locationLabel ?? report.coordinates;
    return [
      report.category.label(strings),
      ?ward,
      if (place.isNotEmpty) place,
      report.description,
    ].join(' · ');
  }

  Future<FeedActionStatus> toggleLike(SubmittedReport report) async {
    final uid = _service.currentUserId;
    if (uid == null) return FeedActionStatus.signedOut;

    final currentlyLiked = report.isLikedBy(uid);
    // Optimistic update.
    _replaceReport(
      report.id,
      currentlyLiked
          ? report.copyWith(
              likedBy: report.likedBy.where((u) => u != uid).toList(),
            )
          : report.copyWith(likedBy: [...report.likedBy, uid]),
    );
    try {
      await _service.setLiked(report.id, liked: currentlyLiked);
      return FeedActionStatus.success;
    } catch (_) {
      // Roll back on failure.
      _replaceReport(report.id, report);
      return FeedActionStatus.failed;
    }
  }

  Future<ReportWithdrawStatus> withdraw(SubmittedReport report) async {
    _busyReportId = report.id;
    notifyListeners();
    try {
      await _service.withdrawReport(report.id);
      await load();
      return ReportWithdrawStatus.withdrew;
    } on ReportLockedException {
      await load();
      return ReportWithdrawStatus.locked;
    } catch (_) {
      return ReportWithdrawStatus.failed;
    } finally {
      _busyReportId = null;
      _notify();
    }
  }

  void _replaceReport(String reportId, SubmittedReport updated) {
    final index = _reports.indexWhere((r) => r.id == reportId);
    if (index < 0) return;
    _reports = [..._reports]..[index] = updated;
    _notify();
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

String? _wardBadge(SubmittedReport report) {
  final ward = report.ward;
  if (ward == null) return null;
  if (report.municipality != null) {
    return Municipality.fromValue(report.municipality).wardLabel(ward);
  }
  return 'Ward $ward';
}
