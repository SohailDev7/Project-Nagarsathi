import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../models/civic_report.dart';
import '../../../models/municipality.dart';
import '../../../models/ward_zone.dart';
import '../../../services/auth_service.dart';
import '../../../services/location_service.dart';
import '../../../services/report_service.dart';
import '../../../services/ward_zone_service.dart';

/// Owns the ward map data: saved ward, activated boundaries, the live fix and
/// the citizen's report pins.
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
  bool _styleLoaded = false;
  bool _styleFailed = false;
  bool _wardsLoaded = false;
  bool _locating = true;
  bool _refreshingWards = false;
  bool _highlightMyWard = true;
  bool _highlightCurrentWard = true;
  bool _disposed = false;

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

  void start() {
    unawaited(loadWards());
    unawaited(loadFix());
    unawaited(loadReports());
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

  /// The citizen's own reports that carry coordinates.
  Future<void> loadReports() async {
    final reports = await _reportService.myReports(limit: reportLimit);
    if (_disposed) return;
    _reports = [
      for (final report in reports)
        if (report.hasLocation) report,
    ];
    notifyListeners();
    onFitRequested?.call();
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
    for (final zone in _zones) {
      if (zone.contains(fix.latitude, fix.longitude)) return zone;
    }
    return null;
  }

  /// How many of the citizen's reports sit inside the ward they stand in.
  int get reportsInCurrentZone {
    final zone = currentZone;
    if (zone == null) return 0;
    var count = 0;
    for (final report in _reports) {
      if (zone.contains(report.latitude!, report.longitude!)) count++;
    }
    return count;
  }

  @override
  void dispose() {
    _disposed = true;
    onFitRequested = null;
    super.dispose();
  }
}
