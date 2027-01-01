import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../model/civic_report.dart';
import '../model/municipality.dart';
import '../model/user_profile.dart';
import '../repo/anonymous_identity_service.dart';
import '../repo/category_service.dart';
import '../repo/comment_service.dart';
import '../repo/profile_service.dart';
import '../repo/report_service.dart';
import '../repo/report_watch_service.dart';
import '../repo/saved_reports_service.dart';

/// Which municipality slice of the community feed is shown.
///
/// "My ward" is a separate toggle so a citizen can narrow the selected area
/// instead of the two choices competing for one slot.
enum FeedFilter { all, kmc, lmc }

/// Result of a like toggle so the view can tell the citizen what happened.
enum FeedActionStatus { success, signedOut, failed }

/// Result of withdrawing a report.
enum ReportWithdrawStatus { withdrew, locked, failed }

/// Result of permanently deleting a report.
enum ReportDeleteStatus { deleted, locked, failed }

/// Owns the community feed: paging, filtering, optimistic likes, comment
/// previews and report withdrawal. The view only renders this state and
/// handles navigation, sheets and snackbars.
class FeedViewModel extends ChangeNotifier {
  FeedViewModel({ReportService? reportService, CommentService? commentService})
    : _service = reportService ?? ReportService.instance,
      _commentService = commentService ?? CommentService.instance {
    // Filing, editing or withdrawing a report elsewhere (the profile tab, for
    // one) must drop it here too, without waiting for a pull-to-refresh.
    ReportService.reportsChanged.addListener(_onReportsChanged);
  }

  final ReportService _service;
  final CommentService _commentService;

  List<SubmittedReport> _reports = const [];
  bool _loading = true;
  bool _failed = false;
  FeedFilter _filter = FeedFilter.all;
  bool _myWardOnly = false;
  String? _deskKey;
  String? _categoryKey;
  String _query = '';
  bool _nearMe = false;
  bool _savedOnly = false;
  double? _originLatitude;
  double? _originLongitude;
  String? _busyReportId;
  int _currentLimit = 20;
  bool _hasMore = true;
  bool _loadingMore = false;
  bool _disposed = false;
  StreamSubscription<List<SubmittedReport>>? _liveSubscription;
  final Map<String, CommentPreview> _commentPreviews = {};

  List<SubmittedReport> get reports => _reports;
  bool get loading => _loading;
  bool get failed => _failed;
  FeedFilter get filter => _filter;
  bool get myWardOnly => _myWardOnly;

  /// Parent group filter (a ward desk), or null.
  String? get deskKey => _deskKey;

  /// Subcategory filter, or null.
  String? get categoryKey => _categoryKey;
  String get query => _query;
  bool get nearMe => _nearMe;
  bool get savedOnly => _savedOnly;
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

  /// True while any filter, search term or the Near me sort is narrowing the
  /// feed. Paging is suspended then, because newly loaded pages cannot be
  /// trusted to fill the filtered view.
  bool get hasActiveFilters =>
      _filter != FeedFilter.all ||
      _myWardOnly ||
      _deskKey != null ||
      _categoryKey != null ||
      _query.trim().isNotEmpty ||
      _nearMe ||
      _savedOnly;

  /// Whether more pages should be fetched while scrolling.
  bool get wantsMore =>
      !_loadingMore && _hasMore && !_loading && !hasActiveFilters;

  /// Loads categories and the signed-in profile, then the first page.
  void start() {
    ProfileService.instance.notifier.addListener(_onProfileChanged);
    unawaited(
      SavedReportsService.instance.bind(
        ProfileService.instance.notifier.value?.uid,
      ),
    );
    unawaited(
      ReportWatchService.instance.bind(
        ProfileService.instance.notifier.value?.uid,
      ),
    );
    unawaited(
      CategoryService.instance.ensureLoaded().whenComplete(() {
        _notify();
      }),
    );
    // Load the profile when it is missing or still belongs to another account
    // (for example a ward officer who signed out before the citizen signed
    // in), so the feed never shows the previous account's name.
    final currentUid = _service.currentUserId;
    final liveProfile = ProfileService.instance.notifier.value;
    if (liveProfile == null ||
        (currentUid != null &&
            liveProfile.uid.isNotEmpty &&
            liveProfile.uid != currentUid)) {
      unawaited(ProfileService.instance.loadProfile());
    }
    unawaited(load());
    _watchLive();
  }

  /// Keeps cards live for upvote counts (US-34) and status changes without a
  /// pull-to-refresh. Returns without a subscription before Firebase starts.
  void _watchLive() {
    _liveSubscription?.cancel();
    _liveSubscription = null;
    final stream = _service.watchReports(limit: _currentLimit);
    if (stream == null) return;
    _liveSubscription = stream.listen(
      _mergeLive,
      onError: (_) {},
    );
  }

  /// Replaces known reports with their newest Firestore copy and adds reports
  /// that arrived since the last page load.
  void _mergeLive(List<SubmittedReport> incoming) {
    if (_disposed) return;
    final byId = {for (final report in incoming) report.id: report};
    final existingIds = _reports.map((r) => r.id).toSet();
    // A report that just became hidden (flagged as spam or merged) or was
    // withdrawn must leave the feed at once, not stay on screen until refresh.
    final merged = <SubmittedReport>[
      for (final report in _reports)
        if (!(byId[report.id] ?? report).isCancelled &&
            !(byId[report.id] ?? report).isHiddenFromPublic)
          byId[report.id] ?? report,
    ];
    final fresh = <SubmittedReport>[
      for (final report in incoming)
        if (!existingIds.contains(report.id) &&
            !report.isCancelled &&
            !report.isHiddenFromPublic)
          report,
    ];
    _reports = [...fresh, ...merged];
    _hasMore = _hasMore || fresh.isNotEmpty;
    _notify();
  }

  @visibleForTesting
  void applyLiveReports(List<SubmittedReport> incoming) => _mergeLive(incoming);

  SubmittedReport? reportById(String reportId) {
    for (final report in _reports) {
      if (report.id == reportId) return report;
    }
    return null;
  }

  void _onProfileChanged() {
    unawaited(
      SavedReportsService.instance.bind(
        ProfileService.instance.notifier.value?.uid,
      ),
    );
    unawaited(
      ReportWatchService.instance.bind(
        ProfileService.instance.notifier.value?.uid,
      ),
    );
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
      unawaited(
        SavedReportsService.instance.syncStatuses(
          ProfileService.instance.notifier.value?.uid,
          reports,
        ),
      );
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
      _watchLive();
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

  /// Selects the area. Choosing an area that no longer contains the saved home
  /// ward quietly drops the My ward narrowing instead of showing an empty feed.
  void setFilter(FeedFilter next, {UserProfile? profile}) {
    if (_filter == next) return;
    _filter = next;
    if (_myWardOnly && next != FeedFilter.all) {
      final home = profile?.homeMunicipality;
      if (home != null &&
          Municipality.fromValue(home) != _municipalityForFilter(next)) {
        _myWardOnly = false;
      }
    }
    notifyListeners();
  }

  /// Toggles the My ward narrowing. Turning it on snaps the area to the
  /// citizen's home municipality so the two controls never contradict.
  void setMyWard(bool value, UserProfile? profile) {
    final enabled = value && profile?.homeWard != null;
    if (enabled == _myWardOnly) return;
    _myWardOnly = enabled;
    if (enabled) {
      final home = profile?.homeMunicipality;
      if (home != null) {
        _filter = Municipality.fromValue(home) == Municipality.kmc
            ? FeedFilter.kmc
            : FeedFilter.lmc;
      }
    }
    notifyListeners();
  }

  /// Filters the feed to one parent group; a picked subcategory is dropped
  /// because it may belong to another group.
  void setDesk(String? key) {
    if (_deskKey == key) return;
    _deskKey = key;
    _categoryKey = null;
    notifyListeners();
  }

  /// Filters the feed to one subcategory and keeps its parent group selected.
  void setCategory(String? key) {
    if (key == null) {
      if (_categoryKey == null) return;
      _categoryKey = null;
      notifyListeners();
      return;
    }
    final resolved = CategoryService.instance.resolve(key);
    _categoryKey = key;
    _deskKey = resolved.desk;
    notifyListeners();
  }

  void setQuery(String value) {
    if (_query == value) return;
    _query = value;
    notifyListeners();
  }

  /// Enables or disables the distance sort and, when enabling, records the
  /// fix the view resolved for the citizen.
  void setNearMe({required bool enabled, double? latitude, double? longitude}) {
    if (enabled && latitude != null && longitude != null) {
      _originLatitude = latitude;
      _originLongitude = longitude;
    }
    if (_nearMe == enabled &&
        (!enabled || (_originLatitude != null && _originLongitude != null))) {
      return;
    }
    _nearMe = enabled;
    if (!enabled) {
      _originLatitude = null;
      _originLongitude = null;
    }
    notifyListeners();
  }

  /// Shows only the reports the citizen saved to follow.
  void setSavedOnly(bool value) {
    if (_savedOnly == value) return;
    _savedOnly = value;
    notifyListeners();
  }

  void clearFilters() {
    if (!hasActiveFilters) return;
    _filter = FeedFilter.all;
    _myWardOnly = false;
    _deskKey = null;
    _categoryKey = null;
    _query = '';
    _nearMe = false;
    _savedOnly = false;
    _originLatitude = null;
    _originLongitude = null;
    notifyListeners();
  }

  /// The feed keeps the "My ward" toggle only while a home ward is saved.
  /// Called while the view builds, so it never notifies on its own.
  void reconcileFilter(UserProfile? profile) {
    if (profile?.homeWard == null && _myWardOnly) {
      _myWardOnly = false;
    }
  }

  List<SubmittedReport> filteredReports(UserProfile? profile) {
    // A withdrawn report belongs only to its author's history.
    final query = _query.trim().toLowerCase();
    final filtered = <SubmittedReport>[
      for (final report in _reports)
        if (!report.isCancelled &&
            !report.isHiddenFromPublic &&
            _matchesArea(report) &&
            (!_myWardOnly || _matchesHomeWard(report, profile)) &&
            (_deskKey == null || report.category.desk == _deskKey) &&
            (_categoryKey == null || report.category.key == _categoryKey) &&
            (!_savedOnly || SavedReportsService.instance.isSaved(report.id)) &&
            (query.isEmpty || _matchesQuery(report, query)))
          report,
    ];

    if (_nearMe && _originLatitude != null && _originLongitude != null) {
      filtered.sort((a, b) {
        final aDistance = distanceKmFor(a) ?? double.infinity;
        final bDistance = distanceKmFor(b) ?? double.infinity;
        return aDistance.compareTo(bDistance);
      });
    }
    return filtered;
  }

  bool _matchesArea(SubmittedReport report) {
    final municipality = _municipalityForFilter(_filter);
    if (municipality == null) return true;
    if (report.municipality == null) return false;
    return Municipality.fromValue(report.municipality) == municipality;
  }

  Municipality? _municipalityForFilter(FeedFilter filter) => switch (filter) {
    FeedFilter.all => null,
    FeedFilter.kmc => Municipality.kmc,
    FeedFilter.lmc => Municipality.lmc,
  };

  bool _matchesQuery(SubmittedReport report, String query) {
    bool hit(String? value) =>
        value != null && value.toLowerCase().contains(query);
    return hit(report.description) ||
        hit(report.locationLabel) ||
        hit(report.coordinates) ||
        hit(report.trackingCode) ||
        hit(report.authorName) ||
        hit(report.authorUsername) ||
        hit(report.category.key) ||
        hit(report.category.desk) ||
        hit(report.municipality);
  }

  bool _matchesHomeWard(SubmittedReport report, UserProfile? profile) {
    final ward = profile?.homeWard;
    if (ward == null || report.ward != ward) return false;
    final homeMuni = profile?.homeMunicipality;
    if (homeMuni == null || report.municipality == null) return true;
    return Municipality.fromValue(report.municipality) ==
        Municipality.fromValue(homeMuni);
  }

  /// Distance from the Near me origin to the report, in kilometres. Null when
  /// either the origin or the report has no coordinates.
  double? distanceKmFor(SubmittedReport report) {
    final originLat = _originLatitude;
    final originLng = _originLongitude;
    if (originLat == null || originLng == null || !report.hasLocation) {
      return null;
    }
    return _haversineKm(
      originLat,
      originLng,
      report.latitude!,
      report.longitude!,
    );
  }

  static double _haversineKm(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const earthRadiusKm = 6371.0;
    final dLat = _radians(lat2 - lat1);
    final dLng = _radians(lng2 - lng1);
    final a =
        math.pow(math.sin(dLat / 2), 2) +
        math.cos(_radians(lat1)) *
            math.cos(_radians(lat2)) *
            math.pow(math.sin(dLng / 2), 2);
    return earthRadiusKm * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  static double _radians(double degrees) => degrees * math.pi / 180;

  bool isMine(SubmittedReport report) {
    final uid = _service.currentUserId;
    if (uid == null) return false;
    if (report.reporterId == uid) return true;
    // US-35: an anonymous report has no reporter UID; the citizen's own keyed
    // identity tag marks it as theirs.
    if (!report.isAnonymous || report.identityTag == null) return false;
    return report.identityTag ==
        AnonymousIdentityService.instance.cachedOwnerTag;
  }

  /// Old upvote-only entry point, still used by double-tap. Switching from a
  /// downvote removes the downvote in the optimistic copy; the Worker confirms
  /// the same move.
  Future<FeedActionStatus> toggleLike(SubmittedReport report) async {
    final uid = _service.currentUserId;
    if (uid == null) return FeedActionStatus.signedOut;

    final current = reportById(report.id) ?? report;
    final currentlyLiked = current.isLikedBy(uid);
    _replaceReport(
      current.id,
      current.withVote(uid, currentlyLiked ? null : ReportVote.upvote),
    );
    try {
      await _service.setLiked(current.id, liked: currentlyLiked);
      return FeedActionStatus.success;
    } catch (_) {
      // Roll back on failure.
      _replaceReport(current.id, current);
      return FeedActionStatus.failed;
    }
  }

  /// Sets, switches or clears this citizen's vote. Tapping the active arrow
  /// removes it; tapping the other arrow switches it.
  Future<FeedActionStatus> toggleVote(
    SubmittedReport report,
    ReportVote vote,
  ) async {
    final uid = _service.currentUserId;
    if (uid == null) return FeedActionStatus.signedOut;

    final current = reportById(report.id) ?? report;
    final target = current.voteOf(uid) == vote ? null : vote;
    _replaceReport(current.id, current.withVote(uid, target));
    try {
      await _service.setVote(current.id, vote: target);
      return FeedActionStatus.success;
    } catch (_) {
      _replaceReport(current.id, current);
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

  Future<ReportDeleteStatus> delete(SubmittedReport report) async {
    _busyReportId = report.id;
    notifyListeners();
    try {
      await _service.deleteReport(report.id);
      await load();
      return ReportDeleteStatus.deleted;
    } on ReportLockedException {
      await load();
      return ReportDeleteStatus.locked;
    } catch (_) {
      return ReportDeleteStatus.failed;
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

  void _onReportsChanged() {
    if (_disposed) return;
    unawaited(load());
  }

  @override
  void dispose() {
    _disposed = true;
    _liveSubscription?.cancel();
    ReportService.reportsChanged.removeListener(_onReportsChanged);
    ProfileService.instance.notifier.removeListener(_onProfileChanged);
    super.dispose();
  }
}
