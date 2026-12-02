import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/civic_report.dart';
import '../models/issue_category.dart';
import 'firebase_bootstrap.dart';

/// Sort orders available on the Ward Officer triage dashboard (US-21).
enum WardTriageSort {
  mostRecent('Most recent'),
  priority('Priority'),
  upvotes('Upvotes');

  const WardTriageSort(this.label);

  final String label;
}

/// Category filter chips required on the Ward Officer triage dashboard (US-21).
enum WardCategoryFilter {
  all('All'),
  roads('Roads'),
  sanitation('Sanitation'),
  lighting('Lighting'),
  water('Water');

  const WardCategoryFilter(this.label);

  final String label;

  bool matches(IssueCategory category) {
    return switch (this) {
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
}

/// Manages the Ward Officer's live ward-filtered triage queue, sorting,
/// category/urgency filters, unread badge count, and new-report chime.
class WardTriageController extends ChangeNotifier {
  WardTriageController({
    VoidCallback? onNewReportChime,
    Stream<List<SubmittedReport>>? reportsStream,
  }) : _onNewReportChime = onNewReportChime ?? _defaultChime,
       _overrideStream = reportsStream;

  final VoidCallback _onNewReportChime;
  final Stream<List<SubmittedReport>>? _overrideStream;

  StreamSubscription<List<SubmittedReport>>? _subscription;
  int? _wardNumber;
  bool _initialSnapshotLoaded = false;
  bool _loading = false;
  String? _error;

  WardTriageSort _sort = WardTriageSort.mostRecent;
  WardCategoryFilter _categoryFilter = WardCategoryFilter.all;
  ReportPriority? _priorityFilter;

  final List<SubmittedReport> _allWardReports = [];
  final Set<String> _knownReportIds = {};
  final Set<String> _unreadIds = {};

  int? get wardNumber => _wardNumber;
  bool get isLoading => _loading;
  String? get error => _error;
  WardTriageSort get sort => _sort;
  WardCategoryFilter get categoryFilter => _categoryFilter;
  ReportPriority? get priorityFilter => _priorityFilter;

  int get unreadCount => _unreadIds.length;
  int get totalWardReports => _allWardReports.length;

  bool isUnread(String reportId) => _unreadIds.contains(reportId);

  List<SubmittedReport> get filteredReports {
    final items = _allWardReports.where((report) {
      if (_wardNumber != null && report.ward != _wardNumber) return false;
      if (report.isCancelled) return false;
      if (!_categoryFilter.matches(report.category)) return false;
      if (_priorityFilter != null && report.priority != _priorityFilter) {
        return false;
      }
      return true;
    }).toList();

    items.sort((a, b) {
      switch (_sort) {
        case WardTriageSort.mostRecent:
          return b.createdAt.compareTo(a.createdAt);
        case WardTriageSort.priority:
          final byPriority = b.priority.rank.compareTo(a.priority.rank);
          if (byPriority != 0) return byPriority;
          final byUpvotes = b.upvoteCount.compareTo(a.upvoteCount);
          if (byUpvotes != 0) return byUpvotes;
          return b.createdAt.compareTo(a.createdAt);
        case WardTriageSort.upvotes:
          final byUpvotes = b.upvoteCount.compareTo(a.upvoteCount);
          if (byUpvotes != 0) return byUpvotes;
          final byPriority = b.priority.rank.compareTo(a.priority.rank);
          if (byPriority != 0) return byPriority;
          return b.createdAt.compareTo(a.createdAt);
      }
    });

    return items;
  }

  /// Starts streaming reports strictly for [wardNumber].
  void bindToWard(int? wardNumber) {
    if (_wardNumber == wardNumber && _subscription != null) return;
    _wardNumber = wardNumber;
    _subscription?.cancel();
    _subscription = null;
    _initialSnapshotLoaded = false;
    _allWardReports.clear();
    _knownReportIds.clear();
    _unreadIds.clear();
    _error = null;

    final stream = _overrideStream ?? _firestoreWardStream(wardNumber);
    if (stream == null) {
      _loading = false;
      notifyListeners();
      return;
    }

    _loading = true;
    notifyListeners();

    _subscription = stream.listen(
      _ingestSnapshot,
      onError: (Object err) {
        _loading = false;
        _error = 'Could not load ward reports.';
        notifyListeners();
      },
    );
  }

  Stream<List<SubmittedReport>>? _firestoreWardStream(int? wardNumber) {
    if (!FirebaseBootstrap.isReady || wardNumber == null) return null;
    return FirebaseFirestore.instance
        .collection('reports')
        .where('ward', isEqualTo: wardNumber)
        .snapshots()
        .map((snapshot) {
          final parsed = <SubmittedReport>[];
          for (final doc in snapshot.docs) {
            final raw = Map<String, dynamic>.from(doc.data());
            raw['id'] = doc.id;
            if (raw['createdAt'] is Timestamp) {
              raw['createdAt'] = (raw['createdAt'] as Timestamp)
                  .toDate()
                  .toUtc()
                  .toIso8601String();
            }
            if (raw['updatedAt'] is Timestamp) {
              raw['updatedAt'] = (raw['updatedAt'] as Timestamp)
                  .toDate()
                  .toUtc()
                  .toIso8601String();
            }
            final report = SubmittedReport.tryFromJson(raw);
            if (report != null) parsed.add(report);
          }
          return parsed;
        });
  }

  /// Processes a new snapshot of reports, triggering the audio chime and
  /// incrementing [unreadCount] for any newly routed report in this ward.
  @visibleForTesting
  void ingestReports(List<SubmittedReport> incoming) => _ingestSnapshot(incoming);

  void _ingestSnapshot(List<SubmittedReport> incoming) {
    final strictlyWard = incoming.where((r) {
      if (r.isCancelled) return false;
      if (_wardNumber != null && r.ward != _wardNumber) return false;
      return true;
    }).toList();

    var hasNewReport = false;
    if (_initialSnapshotLoaded) {
      for (final report in strictlyWard) {
        if (!_knownReportIds.contains(report.id)) {
          _unreadIds.add(report.id);
          hasNewReport = true;
        }
      }
    }

    _knownReportIds
      ..clear()
      ..addAll(strictlyWard.map((r) => r.id));
    _allWardReports
      ..clear()
      ..addAll(strictlyWard);
    _initialSnapshotLoaded = true;
    _loading = false;
    _error = null;

    if (hasNewReport) {
      _onNewReportChime();
    }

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
    if (_unreadIds.remove(reportId)) {
      notifyListeners();
    }
  }

  void markAllRead() {
    if (_unreadIds.isEmpty) return;
    _unreadIds.clear();
    notifyListeners();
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
