import 'dart:async';

import 'package:flutter/foundation.dart';

import '../model/civic_report.dart';
import '../model/issue_category.dart';
import '../model/municipality.dart';
import '../repo/ward_triage_service.dart';

enum MunicipalityReportsSort { oldestWaiting, newest, priority, ward }

enum MunicipalityStatusFilter { all, escalated, reopened, open, resolved }

enum MunicipalityCategoryFilter {
  all,
  roads,
  sanitation,
  lighting,
  water;

  bool matches(IssueCategory category) => switch (this) {
    MunicipalityCategoryFilter.all => true,
    MunicipalityCategoryFilter.roads =>
      category.desk == 'roads' || category.key == 'pothole',
    MunicipalityCategoryFilter.sanitation =>
      category.desk == 'sanitation' || category.key == 'waste',
    MunicipalityCategoryFilter.lighting =>
      category.desk == 'electricity' || category.key == 'streetlight',
    MunicipalityCategoryFilter.water =>
      category.desk == 'water' ||
          category.desk == 'drainage' ||
          category.key == 'water' ||
          category.key == 'sewer',
  };
}

/// When a report started waiting for the next step: escalation time for an
/// escalated report, re-open time for a re-opened report.
DateTime municipalityWaitingSince(SubmittedReport report) {
  if (report.isEscalated) {
    return report.escalatedAt ?? report.updatedAt ?? report.createdAt;
  }
  if (report.isDisputed || report.isReinspectionScheduled) {
    return report.reopenedAt ?? report.updatedAt ?? report.createdAt;
  }
  return report.updatedAt ?? report.createdAt;
}

/// True when the report is past its SLA or past the 24-hour dispute window.
bool municipalityIsOverdueAt(SubmittedReport report, DateTime now) {
  if (report.isSlaCompleted) return false;
  if (report.isDisputeOverdueAt(now)) return true;
  return now.isAfter(report.effectiveSlaDeadline);
}

/// Short waiting age, e.g. `2d 4h`, `5h 12m` or `8m`.
String municipalityAgeLabel(DateTime since, DateTime now) {
  final diff = now.difference(since);
  if (diff.isNegative) return '0m';
  final days = diff.inDays;
  final hours = diff.inHours % 24;
  final minutes = diff.inMinutes % 60;
  if (days > 0) return '${days}d ${hours}h';
  if (diff.inHours > 0) return '${diff.inHours}h ${minutes}m';
  return '${minutes}m';
}

/// Owns the municipality dashboard: live reports for every ward, filters,
/// new escalation alerts, and the municipality actions.
class MunicipalityHomeViewModel extends ChangeNotifier {
  MunicipalityHomeViewModel({
    required this.municipality,
    WardTriageService? service,
  }) : _service = service ?? const WardTriageService();

  final Municipality municipality;
  final WardTriageService _service;

  StreamSubscription<List<SubmittedReport>>? _subscription;
  final List<SubmittedReport> _reports = [];
  final Set<String> _knownEscalatedIds = {};
  final Set<String> _unreadEscalatedIds = {};
  final Set<String> _busyIds = {};
  bool _initialLoaded = false;
  bool _loading = false;
  String? _error;
  String? _actionError;
  bool _disposed = false;

  String _searchQuery = '';
  MunicipalityStatusFilter _statusFilter = MunicipalityStatusFilter.all;
  int? _wardFilter;
  MunicipalityCategoryFilter _categoryFilter =
      MunicipalityCategoryFilter.all;
  ReportPriority? _priorityFilter;
  DateTime? _fromDate;
  DateTime? _toDate;
  MunicipalityReportsSort _sort = MunicipalityReportsSort.oldestWaiting;

  bool get isLoading => _loading;
  String? get error => _error;
  String? get actionError => _actionError;
  String get searchQuery => _searchQuery;
  MunicipalityStatusFilter get statusFilter => _statusFilter;
  int? get wardFilter => _wardFilter;
  MunicipalityCategoryFilter get categoryFilter => _categoryFilter;
  ReportPriority? get priorityFilter => _priorityFilter;
  DateTime? get fromDate => _fromDate;
  DateTime? get toDate => _toDate;
  MunicipalityReportsSort get sort => _sort;
  int get totalCount => _reports.length;
  int get escalatedCount => escalatedReports.length;
  int get reopenedCount => reopenedReports.length;
  int get resolvedCount =>
      _reports.where((r) => r.status == SubmittedReport.statusResolved).length;
  int get openCount => openReports.length;
  int get unreadEscalatedCount => _unreadEscalatedIds.length;
  bool get hasNewEscalations => _unreadEscalatedIds.isNotEmpty;

  bool isBusy(String reportId) => _busyIds.contains(reportId);

  bool get hasActiveFilters =>
      _searchQuery.trim().isNotEmpty ||
      _statusFilter != MunicipalityStatusFilter.all ||
      _wardFilter != null ||
      _categoryFilter != MunicipalityCategoryFilter.all ||
      _priorityFilter != null ||
      _fromDate != null ||
      _toDate != null;

  void start() {
    _subscription?.cancel();
    final stream = _service.watchMunicipalityReports(municipality);
    if (stream == null) {
      _loading = false;
      notifyListeners();
      return;
    }
    _loading = true;
    _error = null;
    notifyListeners();
    _subscription = stream.listen(
      (incoming) {
        if (_disposed) return;
        _ingest(incoming);
      },
      onError: (Object _) {
        if (_disposed) return;
        _loading = false;
        _error = 'Could not load municipality reports.';
        notifyListeners();
      },
    );
  }

  void retry() => start();

  void _ingest(List<SubmittedReport> incoming) {
    final matching = incoming
        .where(
          (report) =>
              !report.isCancelled &&
              Municipality.fromValue(report.municipality) == municipality,
        )
        .toList();
    final escalatedIds = matching
        .where((report) => report.isEscalated)
        .map((report) => report.id)
        .toSet();
    if (_initialLoaded) {
      for (final id in escalatedIds) {
        if (!_knownEscalatedIds.contains(id)) _unreadEscalatedIds.add(id);
      }
    }
    _unreadEscalatedIds.removeWhere((id) => !escalatedIds.contains(id));
    _knownEscalatedIds
      ..clear()
      ..addAll(escalatedIds);
    _reports
      ..clear()
      ..addAll(matching);
    _initialLoaded = true;
    _loading = false;
    _error = null;
    notifyListeners();
  }

  /// Reports the ward escalated after a citizen re-opened a resolved report.
  List<SubmittedReport> get escalatedReports =>
      _sorted(_reports.where((report) => report.isEscalated));

  /// Reports a citizen re-opened that the ward is still handling.
  List<SubmittedReport> get reopenedReports => _sorted(
    _reports.where(
      (report) =>
          report.isDisputed ||
          report.status == SubmittedReport.statusReinspectionScheduled,
    ),
  );

  /// Reports that are not resolved or rejected.
  List<SubmittedReport> get openReports => _reports
      .where(
        (report) =>
            !report.isRejected &&
            report.status != SubmittedReport.statusResolved,
      )
      .toList();

  List<SubmittedReport> get filteredReports {
    final query = _searchQuery.trim().toLowerCase();
    final items = _reports.where((report) {
      if (!_matchesStatus(report)) return false;
      if (_wardFilter != null && report.ward != _wardFilter) return false;
      if (!_categoryFilter.matches(report.category)) return false;
      if (_priorityFilter != null && report.priority != _priorityFilter) {
        return false;
      }
      if (_fromDate != null && report.createdAt.isBefore(_fromDate!)) {
        return false;
      }
      if (_toDate != null && report.createdAt.isAfter(_toDate!)) return false;
      if (query.isNotEmpty) {
        final haystack = [
          report.trackingCode,
          report.description,
          'ward ${report.ward ?? ''}',
          '${report.ward ?? ''}',
        ].join(' ').toLowerCase();
        if (!haystack.contains(query)) return false;
      }
      return true;
    });
    return _sorted(items);
  }

  bool _matchesStatus(SubmittedReport report) => switch (_statusFilter) {
    MunicipalityStatusFilter.all => true,
    MunicipalityStatusFilter.escalated => report.isEscalated,
    MunicipalityStatusFilter.reopened =>
      report.isDisputed || report.isReinspectionScheduled,
    MunicipalityStatusFilter.open =>
      !report.isRejected &&
          report.status != SubmittedReport.statusResolved,
    MunicipalityStatusFilter.resolved =>
      report.status == SubmittedReport.statusResolved,
  };

  List<SubmittedReport> _sorted(Iterable<SubmittedReport> source) {
    final items = source.toList();
    switch (_sort) {
      case MunicipalityReportsSort.oldestWaiting:
        items.sort(
          (a, b) => municipalityWaitingSince(
            a,
          ).compareTo(municipalityWaitingSince(b)),
        );
      case MunicipalityReportsSort.newest:
        items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      case MunicipalityReportsSort.priority:
        items.sort((a, b) {
          final byPriority = b.priority.rank.compareTo(a.priority.rank);
          if (byPriority != 0) return byPriority;
          return municipalityWaitingSince(
            a,
          ).compareTo(municipalityWaitingSince(b));
        });
      case MunicipalityReportsSort.ward:
        items.sort((a, b) {
          final byWard = (a.ward ?? 0).compareTo(b.ward ?? 0);
          if (byWard != 0) return byWard;
          return municipalityWaitingSince(
            a,
          ).compareTo(municipalityWaitingSince(b));
        });
    }
    return items;
  }

  /// Number of reports per ward, lowest ward first.
  Map<int, int> get wardCounts {
    final counts = <int, int>{};
    for (final report in _reports) {
      final ward = report.ward;
      if (ward == null) continue;
      counts[ward] = (counts[ward] ?? 0) + 1;
    }
    final wards = counts.keys.toList()..sort();
    return {for (final ward in wards) ward: counts[ward]!};
  }

  List<int> get availableWards => wardCounts.keys.toList();

  SubmittedReport? reportById(String id) {
    for (final report in _reports) {
      if (report.id == id) return report;
    }
    return null;
  }

  void setSearch(String value) {
    if (_searchQuery == value) return;
    _searchQuery = value;
    notifyListeners();
  }

  void setStatusFilter(MunicipalityStatusFilter value) {
    if (_statusFilter == value) return;
    _statusFilter = value;
    notifyListeners();
  }

  void setWardFilter(int? value) {
    if (_wardFilter == value) return;
    _wardFilter = value;
    notifyListeners();
  }

  void setCategoryFilter(MunicipalityCategoryFilter value) {
    if (_categoryFilter == value) return;
    _categoryFilter = value;
    notifyListeners();
  }

  void setPriorityFilter(ReportPriority? value) {
    if (_priorityFilter == value) return;
    _priorityFilter = value;
    notifyListeners();
  }

  void setDateRange(DateTime? from, DateTime? to) {
    _fromDate = from;
    _toDate = to;
    notifyListeners();
  }

  void setSort(MunicipalityReportsSort value) {
    if (_sort == value) return;
    _sort = value;
    notifyListeners();
  }

  void clearFilters() {
    _searchQuery = '';
    _statusFilter = MunicipalityStatusFilter.all;
    _wardFilter = null;
    _categoryFilter = MunicipalityCategoryFilter.all;
    _priorityFilter = null;
    _fromDate = null;
    _toDate = null;
    _sort = MunicipalityReportsSort.oldestWaiting;
    notifyListeners();
  }

  void markEscalationsRead() {
    if (_unreadEscalatedIds.isEmpty) return;
    _unreadEscalatedIds.clear();
    notifyListeners();
  }

  /// Adds a note or instruction for the ward.
  Future<bool> addNote(String reportId, String note) {
    final text = note.trim();
    if (text.length < 5) {
      _actionError = 'Write a note of at least 5 characters.';
      notifyListeners();
      return Future.value(false);
    }
    return _runAction(
      reportId,
      () => _service.addMunicipalityNote(reportId: reportId, note: text),
    );
  }

  /// Closes an escalated report with a reason.
  Future<bool> closeEscalated(String reportId, String reason) {
    final text = reason.trim();
    if (text.length < 5) {
      _actionError = 'Write a reason of at least 5 characters.';
      notifyListeners();
      return Future.value(false);
    }
    final now = DateTime.now().toUtc();
    return _runAction(
      reportId,
      () => _service.closeEscalatedByMunicipality(
        reportId: reportId,
        reason: text,
      ),
      patch: (report) => report.copyWith(
        status: SubmittedReport.statusResolved,
        resolutionNote: text,
        resolvedAt: now,
        updatedAt: now,
      ),
    );
  }

  /// Moves an escalated report to another ward.
  Future<bool> reassign(
    String reportId, {
    required int toWard,
    required String note,
  }) {
    final text = note.trim();
    if (text.length < 5) {
      _actionError = 'Write a note of at least 5 characters.';
      notifyListeners();
      return Future.value(false);
    }
    final now = DateTime.now().toUtc();
    return _runAction(
      reportId,
      () => _service.reassignFromMunicipality(
        reportId: reportId,
        toWard: toWard,
        note: text,
      ),
      patch: (report) => report.copyWith(
        status: SubmittedReport.statusReported,
        ward: toWard,
        reassignedFromWard: report.ward,
        transferNote: text,
        updatedAt: now,
      ),
    );
  }

  Future<bool> _runAction(
    String reportId,
    Future<void> Function() action, {
    SubmittedReport Function(SubmittedReport report)? patch,
  }) async {
    if (_busyIds.contains(reportId)) return false;
    _busyIds.add(reportId);
    _actionError = null;
    notifyListeners();
    try {
      await action();
      if (patch != null) {
        final index = _reports.indexWhere((r) => r.id == reportId);
        if (index != -1) _reports[index] = patch(_reports[index]);
      }
      return true;
    } on WardTriageException catch (error) {
      _actionError = error.message;
      return false;
    } on ArgumentError catch (error) {
      final message = error.message;
      _actionError = message is String && message.trim().isNotEmpty
          ? message.trim()
          : 'Could not save the change.';
      return false;
    } catch (_) {
      _actionError = 'Could not save the change.';
      return false;
    } finally {
      _busyIds.remove(reportId);
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _subscription?.cancel();
    super.dispose();
  }
}
