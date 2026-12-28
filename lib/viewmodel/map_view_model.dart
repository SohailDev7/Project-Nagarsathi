import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../model/civic_report.dart';
import '../model/issue_category.dart';
import '../model/municipality.dart';
import '../model/ward_zone.dart';
import '../repo/auth_service.dart';
import '../repo/location_service.dart';
import '../repo/report_service.dart';
import '../repo/ward_zone_service.dart';

/// How far back the map looks when it filters and heats reports.
enum MapReportWindow {
  week(Duration(days: 7)),
  month(Duration(days: 30)),
  all(null);

  const MapReportWindow(this.span);

  /// How old a report may be and still count, or null for no limit.
  final Duration? span;
}

/// Owns the ward map data: saved ward, activated boundaries, the live fix, the
/// citizen's report pins and the community reports the heat layer draws.
///
/// The map controller, camera moves and sheets stay in the view; the view sets
/// [_onFitRequested] so it can frame the map once the data is ready.
class MapViewModel extends ChangeNotifier {
  MapViewModel({
    this.authService = const AuthService(),
    ReportService? reportService,
    this.locationService = const LocationService(),
  }) : _reportService = reportService ?? ReportService.instance;

  /// Enough pins to show what is around the citizen without loading the whole
  /// report history.
  static const reportLimit = 50;

  /// Community reports the heat, the ward counts and the nearby list draw
  /// from. Far more than the pins, far less than the whole history.
  static const heatLimit = 300;

  /// The status groups the filter offers. A report's raw status is mapped onto
  /// one of these so the filter has three choices instead of six.
  static const statusGroupPending = 'pending';
  static const statusGroupReview = 'review';
  static const statusGroupResolved = 'resolved';

  final AuthService authService;
  final ReportService _reportService;
  final LocationService locationService;

  /// Called whenever the view may want to frame the map.
  VoidCallback? onFitRequested;

  String? _savedMunicipality;
  int? _savedWard;
  ({double latitude, double longitude})? _fix;
  List<WardZone> _zones = const [];
  List<SubmittedReport> _reports = const [];
  List<SubmittedReport> _communityReports = const [];
  Map<String, int> _wardCounts = const {};
  final Set<String> _categoryKeys = {};
  final Set<String> _statusGroups = {};
  MapReportWindow _window = MapReportWindow.all;
  bool _styleLoaded = false;
  bool _styleFailed = false;
  bool _wardsLoaded = false;
  bool _locating = true;
  bool _refreshingWards = false;
  bool _highlightMyWard = true;
  bool _highlightCurrentWard = true;
  bool _satellite = false;
  bool _following = false;
  bool _legendDismissed = false;
  bool _disposed = false;
  StreamSubscription<List<SubmittedReport>>? _liveSubscription;

  String? get savedMunicipality => _savedMunicipality;
  int? get savedWard => _savedWard;
  ({double latitude, double longitude})? get fix => _fix;
  List<WardZone> get zones => _zones;
  List<SubmittedReport> get reports => _reports;
  bool get styleLoaded => _styleLoaded;
  bool get styleFailed => _styleFailed;
  bool get wardsLoaded => _wardsLoaded;
  bool get locating => _locating;
  bool get refreshingWards => _refreshingWards;
  bool get highlightMyWard => _highlightMyWard;
  bool get highlightCurrentWard => _highlightCurrentWard;
  bool get satellite => _satellite;
  bool get following => _following;
  bool get legendDismissed => _legendDismissed;
  MapReportWindow get window => _window;
  Set<String> get categoryKeys => Set.unmodifiable(_categoryKeys);
  Set<String> get statusGroups => Set.unmodifiable(_statusGroups);

  /// True when anything is narrowing what the map draws.
  bool get filtersActive =>
      _categoryKeys.isNotEmpty ||
      _statusGroups.isNotEmpty ||
      _window != MapReportWindow.all;

  void start() {
    unawaited(loadWards());
    unawaited(loadFix());
    unawaited(loadReports());
    unawaited(loadCommunityReports());
    _watchLive();
  }

  String? get currentUserId => _reportService.currentUserId;

  SubmittedReport? reportById(String reportId) {
    for (final report in _communityReports) {
      if (report.id == reportId) return report;
    }
    for (final report in _reports) {
      if (report.id == reportId) return report;
    }
    return null;
  }

  /// Live report snapshots keep map cards and upvote counts current (US-34).
  void _watchLive() {
    _liveSubscription?.cancel();
    _liveSubscription = null;
    final stream = _reportService.watchReports(limit: heatLimit);
    if (stream == null) return;
    _liveSubscription = stream.listen(
      _mergeLive,
      onError: (_) {},
    );
  }

  void _mergeLive(List<SubmittedReport> incoming) {
    if (_disposed) return;
    final byId = {for (final report in incoming) report.id: report};
    List<SubmittedReport> merge(List<SubmittedReport> current) {
      final seen = <String>{};
      final next = <SubmittedReport>[];
      for (final report in current) {
        final value = byId[report.id] ?? report;
        if (value.hasLocation &&
            !value.isCancelled &&
            !value.isHiddenFromPublic &&
            seen.add(value.id)) {
          next.add(value);
        }
      }
      for (final report in incoming) {
        if (!report.hasLocation ||
            report.isCancelled ||
            report.isHiddenFromPublic) {
          continue;
        }
        if (seen.add(report.id)) next.add(report);
      }
      return next;
    }

    _communityReports = merge(_communityReports);
    _reports = merge(_reports);
    _recountWards();
    notifyListeners();
  }

  @visibleForTesting
  void applyLiveReports(List<SubmittedReport> incoming) => _mergeLive(incoming);

  /// Old upvote-only entry point kept for compatibility and old tests.
  Future<bool> toggleUpvote(SubmittedReport report) async {
    final uid = currentUserId;
    if (uid == null) return false;
    final current = reportById(report.id) ?? report;
    final wasUpvoted = current.isLikedBy(uid);
    _replaceReport(
      current.withVote(uid, wasUpvoted ? null : ReportVote.upvote),
    );
    try {
      await _reportService.setLiked(current.id, liked: wasUpvoted);
      return true;
    } catch (_) {
      _replaceReport(current);
      return false;
    }
  }

  /// Sets, switches or clears this citizen's vote on a map card (US-34).
  Future<bool> toggleVote(SubmittedReport report, ReportVote vote) async {
    final uid = currentUserId;
    if (uid == null) return false;
    final current = reportById(report.id) ?? report;
    final target = current.voteOf(uid) == vote ? null : vote;
    _replaceReport(current.withVote(uid, target));
    try {
      await _reportService.setVote(current.id, vote: target);
      return true;
    } catch (_) {
      _replaceReport(current);
      return false;
    }
  }

  void _replaceReport(SubmittedReport updated) {
    bool replaceIn(List<SubmittedReport> source) {
      final index = source.indexWhere((r) => r.id == updated.id);
      if (index < 0) return false;
      source[index] = updated;
      return true;
    }

    var changed = false;
    if (replaceIn(_communityReports)) changed = true;
    if (replaceIn(_reports)) changed = true;
    if (changed) {
      _recountWards();
      notifyListeners();
    }
  }

  /// Reads the saved ward and every municipality's activated boundaries.
  Future<void> loadWards() async {
    final saved = await authService.loadLocation();
    if (_disposed) return;
    _savedMunicipality = saved?.municipality;
    _savedWard = saved?.ward;
    notifyListeners();

    final zones = <WardZone>[];
    for (final municipality in Municipality.values) {
      zones.addAll(await WardZoneService.instance.loadActive(municipality));
    }
    if (_disposed) return;
    _zones = zones;
    _wardsLoaded = true;
    _recountWards();
    notifyListeners();
    onFitRequested?.call();
  }

  /// Drops the cached boundaries and reads them again.
  Future<void> refreshWards() async {
    if (_refreshingWards) return;
    _refreshingWards = true;
    notifyListeners();
    WardZoneService.instance.invalidate();
    await loadWards();
    if (_disposed) return;
    _refreshingWards = false;
    notifyListeners();
  }

  /// Asks the device where it is. Never throws, so a denied permission or a
  /// missing fix just leaves the pin off the map.
  Future<void> loadFix() async {
    final fix = await locationService.currentFix();
    if (_disposed) return;
    _fix = fix;
    _locating = false;
    notifyListeners();
  }

  /// The citizen's own reports that carry coordinates and have not been
  /// withdrawn.
  Future<void> loadReports() async {
    final reports = await _reportService.myReports(limit: reportLimit);
    if (_disposed) return;
    _reports = [
      for (final report in reports)
        if (report.hasLocation && !report.isCancelled) report,
    ];
    _recountWards();
    notifyListeners();
    onFitRequested?.call();
  }

  /// Every report the community feed can read, for the heat layer, the ward
  /// counts and the nearby list. Reads from `reports` under the same rules as
  /// the feed, so a signed-out citizen simply gets no heat.
  Future<void> loadCommunityReports() async {
    final reports = await _reportService.allReports(limit: heatLimit);
    if (_disposed) return;
    _communityReports = [
      for (final report in reports)
        if (report.hasLocation && !report.isCancelled) report,
    ];
    _recountWards();
    notifyListeners();
  }

  /// Re-reads the pins and the community data, e.g. after filing a report from
  /// a long press on the map.
  Future<void> refreshReports() async {
    await Future.wait([loadReports(), loadCommunityReports()]);
  }

  void markStyleLoaded() {
    if (_styleLoaded) return;
    _styleLoaded = true;
    _styleFailed = false;
    notifyListeners();
    onFitRequested?.call();
  }

  void markStyleFailed() {
    if (_styleLoaded || _styleFailed) return;
    _styleFailed = true;
    notifyListeners();
  }

  void showMyWardHighlight() {
    if (_highlightMyWard) return;
    _highlightMyWard = true;
    notifyListeners();
  }

  void showCurrentWardHighlight() {
    if (_highlightCurrentWard) return;
    _highlightCurrentWard = true;
    notifyListeners();
  }

  void toggleSatellite() {
    _satellite = !_satellite;
    notifyListeners();
  }

  /// Follow mode keeps the camera on the phone as the fix moves.
  void setFollowing(bool value) {
    if (_following == value) return;
    _following = value;
    notifyListeners();
  }

  void stopFollowing() => setFollowing(false);

  void dismissLegend() {
    if (_legendDismissed) return;
    _legendDismissed = true;
    notifyListeners();
  }

  void toggleCategory(String key) {
    if (!_categoryKeys.remove(key)) _categoryKeys.add(key);
    _recountWards();
    notifyListeners();
  }

  void toggleStatusGroup(String group) {
    if (!_statusGroups.remove(group)) _statusGroups.add(group);
    _recountWards();
    notifyListeners();
  }

  void setWindow(MapReportWindow window) {
    if (_window == window) return;
    _window = window;
    _recountWards();
    notifyListeners();
  }

  /// Steps all time -> week -> month -> all time, the order the chip cycles in.
  void cycleWindow() {
    _window = switch (_window) {
      MapReportWindow.all => MapReportWindow.week,
      MapReportWindow.week => MapReportWindow.month,
      MapReportWindow.month => MapReportWindow.all,
    };
    _recountWards();
    notifyListeners();
  }

  void clearFilters() {
    if (!filtersActive) return;
    _categoryKeys.clear();
    _statusGroups.clear();
    _window = MapReportWindow.all;
    _recountWards();
    notifyListeners();
  }

  /// The pins the map draws once the citizen zooms in: the same community
  /// reports that feed the heat, so every visible hotspot opens into exact
  /// report pins. Falls back to the citizen's own reports when the community
  /// query came back empty, so the map still means something when signed out.
  ///
  /// Withdrawn reports are filtered out here as well as in the service, so a
  /// pending refresh can never put one back on the map.
  List<SubmittedReport> get pinReports =>
      _visible(_communityReports.isEmpty ? _reports : _communityReports);

  /// The community heat, narrowed by the filters. Falls back to the citizen's
  /// own reports when the community query came back empty, so the heat still
  /// means something to a signed-out citizen.
  List<SubmittedReport> get heatReports =>
      _visible(_communityReports.isEmpty ? _reports : _communityReports);

  /// Categories present in the loaded reports, for the filter sheet.
  List<IssueCategory> get categoriesInPlay {
    final seen = <String>{};
    final categories = <IssueCategory>[];
    for (final report in [..._communityReports, ..._reports]) {
      if (seen.add(report.category.key)) categories.add(report.category);
    }
    categories.sort(
      (a, b) =>
          a.labelFor(language: 'en').compareTo(b.labelFor(language: 'en')),
    );
    return categories;
  }

  /// Reports per ward, keyed by [WardZone.docId], from what is on the map now.
  ///
  /// Recounted when the data or the filters change rather than on every build:
  /// a polygon hit test is far too expensive to repeat per frame.
  Map<String, int> get wardReportCounts => _wardCounts;

  void _recountWards() {
    final counts = <String, int>{};
    final reports = heatReports;
    for (final report in reports) {
      final zone = _zoneAt(report.latitude!, report.longitude!);
      if (zone == null) continue;
      counts[zone.docId] = (counts[zone.docId] ?? 0) + 1;
    }
    _wardCounts = counts;
  }

  /// The reports of the map's current data that sit inside [zone].
  List<SubmittedReport> reportsInZone(WardZone zone) => [
    for (final report in heatReports)
      if (zone.contains(report.latitude!, report.longitude!)) report,
  ];

  /// The closest reports to the phone, for the nearby card. Empty without a
  /// fix, so the card simply stays away.
  List<SubmittedReport> get nearbyReports {
    final fix = _fix;
    if (fix == null) return const [];
    final reports = [...heatReports];
    reports.sort((a, b) => distanceTo(a)!.compareTo(distanceTo(b)!));
    return reports.take(3).toList();
  }

  /// Metres from the phone to [report], or null without a fix.
  double? distanceTo(SubmittedReport report) {
    final fix = _fix;
    if (fix == null || !report.hasLocation) return null;
    const metersPerDegree = 111320.0;
    final north = (report.latitude! - fix.latitude) * metersPerDegree;
    final east =
        (report.longitude! - fix.longitude) *
        metersPerDegree *
        math.cos(fix.latitude * math.pi / 180);
    return math.sqrt(north * north + east * east);
  }

  /// Wards whose name, municipality or number matches [query].
  ///
  /// The map only carries Kathmandu and Lalitpur, so the search never leaves
  /// those two cities.
  List<WardZone> searchZones(String query) {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return const [];
    final matches = <WardZone>[];
    for (final zone in _zones) {
      final haystack = [
        zone.municipality.code,
        zone.municipality.name,
        'ward ${zone.ward}',
        '${zone.ward}',
        zone.name,
      ].join(' ').toLowerCase();
      if (haystack.contains(needle)) matches.add(zone);
    }
    // Exact ward numbers first, then the rest by city and ward number.
    matches.sort((a, b) {
      final aExact = '${a.ward}' == needle ? 0 : 1;
      final bExact = '${b.ward}' == needle ? 0 : 1;
      if (aExact != bExact) return aExact - bExact;
      final city = a.municipality.index.compareTo(b.municipality.index);
      return city != 0 ? city : a.ward.compareTo(b.ward);
    });
    return matches;
  }

  /// The zone the saved ward belongs to, used for the amber highlight.
  WardZone? get myWardZone {
    final ward = _savedWard;
    if (ward == null) return null;
    final municipality = Municipality.fromValue(_savedMunicipality);
    for (final zone in _zones) {
      if (zone.municipality == municipality && zone.ward == ward) return zone;
    }
    return null;
  }

  /// The zone that contains the live fix, used for the sky highlight.
  WardZone? get currentZone {
    final fix = _fix;
    if (fix == null) return null;
    return _zoneAt(fix.latitude, fix.longitude);
  }

  /// How many of the citizen's reports sit inside the ward they stand in.
  int get reportsInCurrentZone {
    final zone = currentZone;
    if (zone == null) return 0;
    var count = 0;
    for (final report in _reports) {
      if (report.isCancelled) continue;
      if (zone.contains(report.latitude!, report.longitude!)) count++;
    }
    return count;
  }

  WardZone? _zoneAt(double latitude, double longitude) {
    for (final zone in _zones) {
      if (zone.contains(latitude, longitude)) return zone;
    }
    return null;
  }

  /// Applies the window, the categories and the status groups. Withdrawn
  /// reports are never drawn, even if an older cached list still holds one.
  List<SubmittedReport> _visible(List<SubmittedReport> source) {
    final cutoff = _window.span == null
        ? null
        : DateTime.now().subtract(_window.span!);
    return [
      for (final report in source)
        if (!report.isCancelled &&
            !report.isHiddenFromPublic &&
            (!filtersActive ||
                ((_categoryKeys.isEmpty ||
                        _categoryKeys.contains(report.category.key)) &&
                    (_statusGroups.isEmpty ||
                        _statusGroups.contains(
                          _statusGroupOf(report.status),
                        )) &&
                    (cutoff == null || !report.createdAt.isBefore(cutoff)))))
          report,
    ];
  }

  static String _statusGroupOf(String status) => switch (status) {
    SubmittedReport.statusResolved => statusGroupResolved,
    SubmittedReport.statusUnderReview ||
    SubmittedReport.statusAssigned => statusGroupReview,
    // A re-opened report is open again until the ward resolves it.
    SubmittedReport.statusDisputed => statusGroupPending,
    _ => statusGroupPending,
  };

  @override
  void dispose() {
    _disposed = true;
    _liveSubscription?.cancel();
    onFitRequested = null;
    super.dispose();
  }
}
