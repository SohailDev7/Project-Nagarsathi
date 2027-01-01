import 'package:flutter/foundation.dart';

import '../model/civic_report.dart';
import '../repo/report_service.dart';

/// Which slice of the citizen's reports the screen shows.
enum MyReportsFilter { all, active, resolved, closed }

/// The order the citizen's reports are shown in.
enum MyReportsSort { newest, oldest, recentlyUpdated }

/// Outcome of an edit-style action taken from the My Reports list.
enum MyReportsResult { done, locked, failed }

/// Owns the citizen's report history for the "My Reports" screen: the loaded
/// reports, the active filter and the busy row while an action runs.
class MyReportsViewModel extends ChangeNotifier {
  MyReportsViewModel({ReportService? service})
    : _service = service ?? ReportService.instance;

  final ReportService _service;

  /// How many reports one page holds.
  static const int pageSize = 20;

  List<SubmittedReport> _reports = const [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  int _limit = pageSize;
  int _generation = 0;
  MyReportsFilter _filter = MyReportsFilter.active;
  MyReportsSort _sort = MyReportsSort.newest;
  String? _busyReportId;
  bool _disposed = false;

  List<SubmittedReport> get reports => _reports;
  bool get loading => _loading;
  bool get loadingMore => _loadingMore;
  MyReportsFilter get filter => _filter;
  MyReportsSort get sort => _sort;
  String? get busyReportId => _busyReportId;

  /// Reports still open with a ward.
  int get activeCount => _reports.where(isActive).length;

  /// Reports a ward has resolved.
  int get resolvedCount => _reports
      .where((report) => report.status == SubmittedReport.statusResolved)
      .length;

  /// Reports matching the selected filter, in the selected sort order.
  List<SubmittedReport> get visibleReports {
    final list = _reports.where(matches).toList();
    switch (_sort) {
      case MyReportsSort.newest:
        list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      case MyReportsSort.oldest:
        list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      case MyReportsSort.recentlyUpdated:
        list.sort(
          (a, b) => (b.updatedAt ?? b.createdAt).compareTo(
            a.updatedAt ?? a.createdAt,
          ),
        );
    }
    return List<SubmittedReport>.unmodifiable(list);
  }

  /// Whether the report belongs to the selected filter.
  bool matches(SubmittedReport report) => switch (_filter) {
    MyReportsFilter.all => true,
    MyReportsFilter.active => isActive(report),
    MyReportsFilter.resolved => report.status == SubmittedReport.statusResolved,
    MyReportsFilter.closed => report.status == SubmittedReport.statusCancelled,
  };

  /// Submitted or In Progress. Resolved and withdrawn reports are not active.
  static bool isActive(SubmittedReport report) =>
      report.status != SubmittedReport.statusResolved &&
      report.status != SubmittedReport.statusCancelled;

  void setFilter(MyReportsFilter filter) {
    if (_filter == filter) return;
    _filter = filter;
    notifyListeners();
  }

  void setSort(MyReportsSort sort) {
    if (_sort == sort) return;
    _sort = sort;
    notifyListeners();
  }

  /// Reloads the latest status of the loaded pages from the server. On a
  /// failed load the list stays as it is.
  Future<void> load() async {
    final generation = ++_generation;
    final limit = _limit;
    try {
      final reports = await _service.myReports(limit: limit);
      if (_disposed || generation != _generation) return;
      _reports = reports;
      _hasMore = reports.length >= limit;
    } catch (_) {
      if (_disposed || generation != _generation) return;
    } finally {
      if (!_disposed && generation == _generation) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  /// Pull-to-refresh: goes back to the first page.
  Future<void> refresh() {
    _limit = pageSize;
    return load();
  }

  /// Fetches the next page and appends it to the list.
  Future<void> loadMore() async {
    if (_disposed || _loadingMore || !_hasMore || _loading) return;
    _loadingMore = true;
    notifyListeners();
    final generation = _generation;
    final nextLimit = _limit + pageSize;
    try {
      final reports = await _service.myReports(limit: nextLimit);
      // Drop the page if a refresh or another load started meanwhile.
      if (_disposed || generation != _generation) return;
      _limit = nextLimit;
      _reports = reports;
      _hasMore = reports.length >= nextLimit;
    } catch (_) {
      // Keep the loaded pages; the next scroll can try again.
    } finally {
      _loadingMore = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<MyReportsResult> withdraw(SubmittedReport report) =>
      _run(report, () => _service.withdrawReport(report.id));

  Future<MyReportsResult> restore(SubmittedReport report) =>
      _run(report, () => _service.restoreReport(report.id));

  Future<MyReportsResult> delete(SubmittedReport report) =>
      _run(report, () => _service.deleteReport(report.id));

  Future<MyReportsResult> _run(
    SubmittedReport report,
    Future<void> Function() action,
  ) async {
    _busyReportId = report.id;
    notifyListeners();
    try {
      await action();
      await load();
      return MyReportsResult.done;
    } on ReportLockedException {
      await load();
      return MyReportsResult.locked;
    } catch (_) {
      return MyReportsResult.failed;
    } finally {
      // load() keeps the pages already on screen.
      _busyReportId = null;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
