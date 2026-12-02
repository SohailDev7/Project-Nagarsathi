import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:maplibre/maplibre.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../models/civic_report.dart';
import '../models/municipality.dart';
import '../models/ward_zone.dart';
import '../services/auth_service.dart';
import '../services/location_service.dart';
import '../services/report_service.dart';
import '../services/ward_zone_service.dart';
import '../theme/app_theme.dart';
import '../utils/geo_polygon.dart';
import '../utils/map_styles.dart';
import '../utils/map_support.dart';
import '../widgets/ns_bottom_nav.dart';
import '../widgets/ns_chip.dart';

/// The citizen Map tab.
///
/// The map runs edge to edge. A glass chip bar at the top carries the two wards
/// that matter - the one the account is routed to and the one the phone is
/// standing in - and a compact panel at the bottom summarises the ward the
/// citizen is currently in. Tapping either one lights up that boundary and
/// frames it.
///
/// Report pins are only drawn once the camera is close enough
/// ([_ReportPins.pinZoom]) that the pins mean something, and nearby
/// reports collapse into a count bubble until the citizen zooms further in.
class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    this.authService = const AuthService(),
    this.reportService,
    this.locationService = const LocationService(),
    this.onOpenFeed,
    this.onOpenProfile,
  });

  final AuthService authService;

  /// Overridable for tests; the shared service is used by default.
  final ReportService? reportService;

  /// Reads the current fix for the "you are here" pin and the current ward.
  /// Overridable for tests.
  final LocationService locationService;

  /// Opens the community feed after this screen pops.
  final VoidCallback? onOpenFeed;

  /// Opens the profile after this screen pops. The map is pushed from Home,
  /// which owns the profile route and its callbacks.
  final VoidCallback? onOpenProfile;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  /// Kathmandu, painted first so the map appears immediately; the activated
  /// wards replace it as soon as Firestore replies.
  static const _fallbackCenter = Geographic(lon: 85.3240, lat: 27.7172);

  /// Enough pins to show what is around the citizen without loading the whole
  /// report history.
  static const _reportLimit = 50;

  /// Lalitpur's wards are purple so they never read as Kathmandu's green.
  static const _lmcFill = Color(0xFF8E5BD9);
  static const _lmcLine = Color(0xFF5B2E9E);

  /// The ward the phone is standing in, drawn in sky over everything else.
  static const _currentLine = Color(0xFF0B7FB5);

  MapController? _controller;
  String? _savedMunicipality;
  int? _savedWard;
  ({double latitude, double longitude})? _fix;
  List<WardZone> _zones = const [];
  List<SubmittedReport> _reports = const [];
  bool _styleLoaded = false;
  bool _styleFailed = false;
  bool _wardsLoaded = false;
  bool _fit = false;
  bool _locating = true;
  bool _refreshingWards = false;
  bool _highlightMyWard = true;
  bool _highlightCurrentWard = true;

  @override
  void initState() {
    super.initState();
    _loadWards();
    unawaited(_loadFix());
    unawaited(_loadReports());
  }

  /// Reads the saved ward and every municipality's activated boundaries, so
  /// Kathmandu and Lalitpur are both on the map.
  Future<void> _loadWards() async {
    final saved = await widget.authService.loadLocation();
    if (!mounted) return;
    setState(() {
      _savedMunicipality = saved?.municipality;
      _savedWard = saved?.ward;
    });

    final zones = <WardZone>[];
    for (final municipality in Municipality.values) {
      zones.addAll(await WardZoneService.instance.loadActive(municipality));
    }
    if (!mounted) return;
    setState(() {
      _zones = zones;
      _wardsLoaded = true;
    });
    _fitCameraIfReady();
  }

  /// Drops the cached boundaries and reads them again, for when a ward office
  /// has just activated a new boundary set.
  Future<void> _refreshWards() async {
    if (_refreshingWards) return;
    setState(() => _refreshingWards = true);
    HapticFeedback.selectionClick();
    WardZoneService.instance.invalidate();
    await _loadWards();
    if (!mounted) return;
    setState(() => _refreshingWards = false);
  }

  /// Asks the device where it is for the "you are here" pin. Never throws, so a
  /// denied permission or a missing fix just leaves the pin off the map.
  Future<void> _loadFix() async {
    final fix = await widget.locationService.currentFix();
    if (!mounted) return;
    setState(() {
      _fix = fix;
      _locating = false;
    });
  }

  /// The citizen's own reports that carry coordinates. Reading follows the
  /// Firestore rules, so the map shows the filings this citizen may see.
  Future<void> _loadReports() async {
    final service = widget.reportService ?? ReportService.instance;
    final reports = await service.myReports(limit: _reportLimit);
    if (!mounted) return;
    setState(() {
      _reports = [
        for (final report in reports)
          if (report.hasLocation) report,
      ];
    });
    _fitCameraIfReady();
  }

  /// The zone the saved ward belongs to, used for the amber highlight.
  WardZone? get _myWardZone {
    final ward = _savedWard;
    if (ward == null) return null;
    final municipality = Municipality.fromValue(_savedMunicipality);
    for (final zone in _zones) {
      if (zone.municipality == municipality && zone.ward == ward) return zone;
    }
    return null;
  }

  /// The zone that contains the live fix, used for the sky highlight.
  WardZone? get _currentZone {
    final fix = _fix;
    if (fix == null) return null;
    for (final zone in _zones) {
      if (zone.contains(fix.latitude, fix.longitude)) return zone;
    }
    return null;
  }

  /// How many of the citizen's reports sit inside the ward they are standing in.
  int get _reportsInCurrentZone {
    final zone = _currentZone;
    if (zone == null) return 0;
    var count = 0;
    for (final report in _reports) {
      if (zone.contains(report.latitude!, report.longitude!)) count++;
    }
    return count;
  }

  void _onMapCreated(MapController controller) {
    _controller = controller;
  }

  void _onStyleLoaded(StyleController style) {
    if (!_styleLoaded) {
      setState(() {
        _styleLoaded = true;
        _styleFailed = false;
      });
    }
    _fitCameraIfReady();
  }

  void _onMapError(MapEventError error) {
    debugPrint('map ${error.kind.name} error: ${error.message}');
    // A failed tile or glyph keeps the map usable; only a style the map never
    // managed to load leaves nothing on screen to look at.
    if (error.kind != MapErrorKind.style || _styleLoaded || _styleFailed) {
      return;
    }
    if (!mounted) return;
    setState(() => _styleFailed = true);
  }

  /// Opens on both municipalities, so the citizen can see Lalitpur beside
  /// Kathmandu instead of only their own city.
  void _fitCameraIfReady() {
    final controller = _controller;
    if (_fit || !_styleLoaded || !_wardsLoaded || controller == null) return;
    _fit = true;

    if (_zones.isEmpty) {
      final first = _reports.isNotEmpty ? _reports.first : null;
      controller.moveCamera(
        CameraUpdate.position(
          center: first == null
              ? _fallbackCenter
              : Geographic(lat: first.latitude!, lon: first.longitude!),
          zoom: first == null ? 12 : 13.5,
        ),
      );
      return;
    }

    final box = bboxOfPolygons([for (final zone in _zones) ...zone.polygons]);
    controller.moveCamera(
      _cameraForBounds(
        box,
        padding: EdgeInsets.fromLTRB(
          24,
          104,
          24,
          MediaQuery.paddingOf(context).bottom + 180,
        ),
      ),
    );
  }

  CameraUpdate _cameraForBounds(
    List<double> box, {
    required EdgeInsets padding,
  }) {
    final south = box[0];
    final west = box[1];
    final north = box[2];
    final east = box[3];
    if ((north - south).abs() < 1e-6 || (east - west).abs() < 1e-6) {
      return CameraUpdate.position(
        center: Geographic(lon: (west + east) / 2, lat: (south + north) / 2),
        zoom: 14,
      );
    }
    return CameraUpdate.bounds(
      GeoBox(west: west, south: south, east: east, north: north),
      padding: padding,
      maxZoom: 15.5,
    );
  }

  Future<void> _focusZone(WardZone zone) async {
    final controller = _controller;
    if (controller == null || !_styleLoaded) return;
    await controller.animateCamera(
      _cameraForBounds(
        zone.bbox,
        padding: EdgeInsets.fromLTRB(
          32,
          120,
          32,
          MediaQuery.paddingOf(context).bottom + 172,
        ),
      ),
      animation: const CameraAnimation.ease(
        duration: Duration(milliseconds: 420),
      ),
    );
  }

  /// Lights up the saved ward's boundary and zooms to it.
  void _showMyWard() {
    final zone = _myWardZone;
    if (zone == null) return;
    HapticFeedback.selectionClick();
    if (!_highlightMyWard) setState(() => _highlightMyWard = true);
    unawaited(_focusZone(zone));
  }

  /// Lights up the boundary the phone is standing in and zooms to it.
  void _showCurrentWard() {
    final zone = _currentZone;
    if (zone == null) return;
    HapticFeedback.selectionClick();
    if (!_highlightCurrentWard) setState(() => _highlightCurrentWard = true);
    unawaited(_focusZone(zone));
  }

  /// Recentres on the phone, re-reading the fix when there was none yet.
  Future<void> _locate() async {
    final fix = _fix;
    if (fix == null) {
      if (!_locating) {
        setState(() => _locating = true);
        await _loadFix();
      }
      return;
    }
    final controller = _controller;
    if (controller == null || !_styleLoaded) return;
    HapticFeedback.selectionClick();
    await controller.animateCamera(
      CameraUpdate.position(
        center: Geographic(lon: fix.longitude, lat: fix.latitude),
        zoom: 16,
      ),
      animation: const CameraAnimation.ease(
        duration: Duration(milliseconds: 400),
      ),
    );
  }

  void _openReport(SubmittedReport report) {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.46,
        minChildSize: 0.3,
        maxChildSize: 0.9,
        expand: false,
        snap: true,
        builder: (context, scrollController) =>
            _ReportSheet(report: report, scrollController: scrollController),
      ),
    );
  }

  /// A single report opens straight away; a count bubble zooms until its
  /// reports separate.
  void _openCluster(_PinCluster cluster, double zoom) {
    if (cluster.reports.length == 1) {
      _openReport(cluster.reports.first);
      return;
    }
    final controller = _controller;
    if (controller == null) return;
    HapticFeedback.selectionClick();
    unawaited(
      controller.animateCamera(
        CameraUpdate.position(
          center: Geographic(lon: cluster.longitude, lat: cluster.latitude),
          zoom: math.min(17.5, zoom + 2),
        ),
        animation: const CameraAnimation.ease(
          duration: Duration(milliseconds: 380),
        ),
      ),
    );
  }

  void _onNavSelected(int index) {
    switch (index) {
      // Home is the root of the app, so leave the map *and* whatever screen
      // opened it (the feed or the profile, whose reports list sat under the
      // map) instead of popping back to that screen.
      case 0:
        Navigator.of(context).popUntil((route) => route.isFirst);
      case 1:
        if (widget.onOpenFeed != null) {
          final openFeed = widget.onOpenFeed!;
          Navigator.of(context).pop();
          openFeed();
        } else {
          Navigator.of(context).maybePop();
        }
      case 2:
        break;
      case 3:
        if (widget.onOpenProfile != null) {
          final openProfile = widget.onOpenProfile!;
          Navigator.of(context).pop();
          openProfile();
        } else {
          Navigator.of(context).maybePop();
        }
      default:
        Navigator.of(context).maybePop();
    }
  }

  static List<Feature<Polygon>> _polygons(Iterable<WardZone> zones) => [
    for (final zone in zones)
      for (final polygon in zone.polygons)
        if (polygon.isNotEmpty)
          Feature<Polygon>(
            geometry: Polygon.from([
              for (final ring in polygon)
                [
                  for (final point in ring)
                    Geographic(lon: point[1], lat: point[0]),
                ],
            ]),
          ),
  ];

  static List<Feature<LineString>> _outlines(WardZone zone) => [
    for (final polygon in zone.polygons)
      for (final ring in polygon)
        if (ring.length >= 2)
          Feature<LineString>(
            geometry: LineString.from([
              for (final point in ring)
                Geographic(lon: point[1], lat: point[0]),
            ]),
          ),
  ];

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final strings = context.l10n;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    final myZone = _myWardZone;
    final currentZone = _currentZone;
    final here = _fix;
    final kmc = [
      for (final zone in _zones)
        if (zone.municipality == Municipality.kmc) zone,
    ];
    final lmc = [
      for (final zone in _zones)
        if (zone.municipality == Municipality.lmc) zone,
    ];

    final myWardLabel = _savedWard == null
        ? strings.mapWardUnknown
        : '${Municipality.fromValue(_savedMunicipality).code} · '
              '${strings.mapWardValue(_savedWard!)}';
    final currentWardLabel = currentZone == null
        ? (_locating ? strings.mapFindingYou : strings.mapNoWardHere)
        : '${currentZone.municipality.code} · '
              '${strings.mapWardValue(currentZone.ward)}';
    final currentWardDetail = currentZone == null
        ? strings.mapNoReportsInWard
        : (_reportsInCurrentZone == 0
              ? strings.mapNoReportsInWard
              : strings.mapReportsInWard(_reportsInCurrentZone));

    final pinColor = isDark ? AppColors.primary : AppColors.primaryDark;

    return Scaffold(
      // The floating nav sits over the map, so it runs to the edges.
      extendBody: true,
      bottomNavigationBar: NsBottomNav(
        activeIndex: 2,
        onSelect: _onNavSelected,
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: !mapRenderingSupported
                ? const SizedBox.shrink()
                : MapLibreMap(
                    options: MapOptions(
                      style: MapStyle.url(
                        MapStyles.forBrightness(Theme.of(context).brightness),
                      ),
                      initCamera: const CameraUpdate.position(
                        center: _fallbackCenter,
                        zoom: 12,
                      ),
                      minZoom: 3,
                      maxZoom: 18,
                      // Rotation and tilt add nothing here and would skew
                      // the pins, so the map stays flat and north-up.
                      movements: const MapMovements(
                        rotate: false,
                        pitch: false,
                      ),
                    ),
                    onMapCreated: _onMapCreated,
                    onStyleLoaded: _onStyleLoaded,
                    onError: _onMapError,
                    layers: [
                      if (kmc.isNotEmpty)
                        PolygonLayer(
                          id: 'map-wards-kmc',
                          polygons: _polygons(kmc),
                          color: const .literal(AppColors.primary),
                          opacity: const .literal(0.12),
                          outlineColor: const .literal(AppColors.primaryDark),
                        ),
                      if (lmc.isNotEmpty)
                        PolygonLayer(
                          id: 'map-wards-lmc',
                          polygons: _polygons(lmc),
                          color: const .literal(_lmcFill),
                          opacity: const .literal(0.14),
                          outlineColor: const .literal(_lmcLine),
                        ),
                      if (_highlightCurrentWard && currentZone != null) ...[
                        PolygonLayer(
                          id: 'map-current-ward',
                          polygons: _polygons([currentZone]),
                          color: const .literal(AppColors.sky),
                          opacity: const .literal(0.2),
                          outlineColor: const .literal(_currentLine),
                        ),
                        PolylineLayer(
                          id: 'map-current-ward-outline',
                          polylines: _outlines(currentZone),
                          color: const .literal(_currentLine),
                          width: const .literal(3),
                        ),
                      ],
                      if (_highlightMyWard && myZone != null) ...[
                        PolygonLayer(
                          id: 'map-my-ward',
                          polygons: _polygons([myZone]),
                          color: const .literal(AppColors.sun),
                          opacity: const .literal(0.22),
                          outlineColor: const .literal(AppColors.primaryDeep),
                        ),
                        PolylineLayer(
                          id: 'map-my-ward-outline',
                          polylines: _outlines(myZone),
                          color: const .literal(AppColors.primaryDeep),
                          width: const .literal(3.2),
                        ),
                      ],
                    ],
                    children: [
                      if (mapRenderingSupported)
                        _ReportPins(
                          reports: _reports,
                          color: pinColor,
                          onOpenReport: _openReport,
                          onOpenCluster: _openCluster,
                        ),
                      if (mapRenderingSupported && here != null)
                        WidgetLayer(
                          markers: [
                            Marker(
                              point: Geographic(
                                lon: here.longitude,
                                lat: here.latitude,
                              ),
                              size: const Size(34, 34),
                              child: _HereDot(color: _currentLine),
                            ),
                          ],
                        ),
                      SourceAttribution(
                        // Clear of the floating nav and the bottom panel.
                        padding: EdgeInsets.only(
                          right: 10,
                          bottom: bottomInset + 168,
                        ),
                        backgroundColor: Colors.black.withValues(alpha: 0.42),
                        iconColor: Colors.white,
                        textStyle: const TextStyle(
                          fontSize: 9.5,
                          height: 1.25,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: _WardPill(
                        label: strings.mapMyWard,
                        value: myWardLabel,
                        icon: Icons.home_rounded,
                        tint: AppColors.sun,
                        edge: AppColors.primaryDeep,
                        active: _highlightMyWard && myZone != null,
                        onTap: myZone == null ? null : _showMyWard,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _WardPill(
                        label: strings.mapCurrentWard,
                        value: currentWardLabel,
                        icon: Icons.near_me_rounded,
                        tint: AppColors.sky,
                        edge: _currentLine,
                        active: _highlightCurrentWard && currentZone != null,
                        onTap: currentZone == null ? null : _showCurrentWard,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 14,
            right: 14,
            bottom: bottomInset + 84,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    _RoundButton(
                      icon: Icons.refresh_rounded,
                      tooltip: strings.mapRefreshWards,
                      busy: _refreshingWards,
                      onTap: _refreshWards,
                    ),
                    const SizedBox(width: 10),
                    _RoundButton(
                      icon: Icons.my_location_rounded,
                      tooltip: strings.mapLocateMe,
                      primary: true,
                      busy: _locating && here == null,
                      onTap: _locate,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _WardPanel(
                  title: currentWardLabel,
                  detail: currentWardDetail,
                  tint: AppColors.sky,
                  edge: _currentLine,
                  loading: _locating,
                  onTap: currentZone == null ? null : _showCurrentWard,
                ),
              ],
            ),
          ),
          if (_styleFailed && !_styleLoaded)
            Positioned.fill(
              child: ColoredBox(
                color: scheme.surface,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      strings.mapUnavailable,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: tokens.muted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

}

/// One ward, collapsed into a pill: a tinted icon, the small caption and the
/// ward itself. It lights up in its own colour while its boundary is drawn.
class _WardPill extends StatelessWidget {
  const _WardPill({
    required this.label,
    required this.value,
    required this.icon,
    required this.tint,
    required this.edge,
    required this.active,
    required this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color tint;
  final Color edge;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final enabled = onTap != null;

    return Semantics(
      button: enabled,
      selected: active,
      label: '$label $value',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            height: 54,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            decoration: BoxDecoration(
              color: active
                  ? tint.withValues(alpha: isDark ? 0.24 : 0.2)
                  : tokens.surface.withValues(alpha: isDark ? 0.9 : 0.95),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: active
                    ? edge.withValues(alpha: 0.9)
                    : tokens.border.withValues(alpha: 0.75),
                width: 1.4,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.32 : 0.1),
                  offset: const Offset(0, 6),
                  blurRadius: 18,
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: active
                        ? tint.withValues(alpha: isDark ? 0.85 : 0.95)
                        : tokens.surfaceSoft,
                    border: Border.all(
                      color: active ? edge : tokens.border,
                      width: 1.2,
                    ),
                  ),
                  child: Icon(
                    icon,
                    size: 16,
                    color: active
                        ? (isDark ? tokens.heading : AppColors.forest)
                        : tokens.muted,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 9.5,
                          height: 1.05,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                          color: active ? tokens.ink : tokens.muted,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.1,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.2,
                          color: enabled ? tokens.heading : tokens.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The compact card under the map: which ward the citizen is standing in and
/// how many of their reports are filed there.
class _WardPanel extends StatelessWidget {
  const _WardPanel({
    required this.title,
    required this.detail,
    required this.tint,
    required this.edge,
    required this.loading,
    required this.onTap,
  });

  final String title;
  final String detail;
  final Color tint;
  final Color edge;
  final bool loading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
          decoration: BoxDecoration(
            color: tokens.surface.withValues(alpha: isDark ? 0.92 : 0.96),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: tokens.border.withValues(alpha: 0.8),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.1),
                offset: const Offset(0, 8),
                blurRadius: 22,
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: tint.withValues(alpha: isDark ? 0.3 : 0.22),
                  border: Border.all(
                    color: edge.withValues(alpha: 0.7),
                    width: 1.2,
                  ),
                ),
                child: loading
                    ? Padding(
                        padding: const EdgeInsets.all(11),
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation(edge),
                        ),
                      )
                    : Icon(Icons.place_rounded, size: 19, color: edge),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.15,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.3,
                        color: tokens.heading,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                Icon(Icons.expand_more_rounded, size: 20, color: tokens.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// A floating round map control, e.g. recentre or reload the boundaries.
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.primary = false,
    this.busy = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool primary;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final background = primary
        ? AppColors.primary
        : tokens.surface.withValues(alpha: isDark ? 0.92 : 0.96);
    final foreground = primary ? AppColors.forest : tokens.ink;
    final size = primary ? 52.0 : 44.0;

    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: busy ? null : onTap,
            customBorder: const CircleBorder(),
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: background,
                border: Border.all(
                  color: primary
                      ? AppColors.primaryDeep.withValues(alpha: 0.55)
                      : tokens.border.withValues(alpha: 0.75),
                  width: 1.3,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.12),
                    offset: const Offset(0, 6),
                    blurRadius: 18,
                  ),
                ],
              ),
              child: Center(
                child: busy
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation(foreground),
                        ),
                      )
                    : Icon(icon, size: primary ? 23 : 19, color: foreground),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The citizen's report pins, drawn only while the camera is close enough that
/// they mean something.
///
/// The zoom is read from the map's own [CameraPosition], so the pins disappear
/// again as soon as the citizen zooms back out. Reports that would overlap at
/// that zoom are grouped into one numbered bubble.
class _ReportPins extends StatelessWidget {
  const _ReportPins({
    required this.reports,
    required this.color,
    required this.onOpenReport,
    required this.onOpenCluster,
  });

  /// Below this zoom the map shows only the ward boundaries.
  static const pinZoom = 15.0;

  final List<SubmittedReport> reports;
  final Color color;
  final ValueChanged<SubmittedReport> onOpenReport;
  final void Function(_PinCluster cluster, double zoom) onOpenCluster;

  @override
  Widget build(BuildContext context) {
    final zoom = CameraPosition.maybeOf(context)?.zoom ?? 0;
    if (zoom < pinZoom || reports.isEmpty) return const SizedBox.shrink();

    final clusters = _clusterReports(reports, zoom);
    return WidgetLayer(
      // The pins are buttons, so they must take pointers instead of passing
      // them to the map.
      allowInteraction: true,
      markers: [
        for (final cluster in clusters)
          cluster.reports.length == 1
              ? Marker(
                  point: Geographic(
                    lon: cluster.longitude,
                    lat: cluster.latitude,
                  ),
                  size: const Size(34, 45),
                  // The pin's tip sits on the exact spot.
                  alignment: Alignment.bottomCenter,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onOpenReport(cluster.reports.first),
                    child: _MapPin(
                      color: color,
                      icon: cluster.reports.first.category.icon,
                      width: 34,
                    ),
                  ),
                )
              : Marker(
                  point: Geographic(
                    lon: cluster.longitude,
                    lat: cluster.latitude,
                  ),
                  size: const Size(48, 48),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onOpenCluster(cluster, zoom),
                    child: _ClusterPin(
                      count: cluster.reports.length,
                      color: color,
                    ),
                  ),
                ),
      ],
    );
  }
}

/// Groups reports whose pins would overlap at [zoom] into one bubble.
///
/// The grid is expressed in degrees so no projection maths is needed; it
/// shrinks by half for every zoom level, so a bubble splits as the citizen
/// zooms in.
List<_PinCluster> _clusterReports(List<SubmittedReport> reports, double zoom) {
  if (reports.isEmpty) return const [];
  final cell = 0.0016 * math.pow(2, _ReportPins.pinZoom - zoom).toDouble();
  final cells = <String, _PinCluster>{};
  final clusters = <_PinCluster>[];
  for (final report in reports) {
    final latitude = report.latitude!;
    final longitude = report.longitude!;
    final key = '${(latitude / cell).floor()}:${(longitude / cell).floor()}';
    final existing = cells[key];
    if (existing == null) {
      final created = _PinCluster(
        latitude: latitude,
        longitude: longitude,
        reports: [report],
      );
      cells[key] = created;
      clusters.add(created);
    } else {
      existing.add(report);
    }
  }
  return clusters;
}

/// The phone's own position: a sky dot with a soft halo, never a pin, so it is
/// not mistaken for one of the citizen's reports.
class _HereDot extends StatelessWidget {
  const _HereDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color.withValues(alpha: 0.18),
          border: Border.all(color: color.withValues(alpha: 0.32), width: 1),
        ),
        child: Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                offset: const Offset(0, 2),
                blurRadius: 6,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A classic map pin: a smooth teardrop whose shoulders curve into the tip,
/// filled with a soft gradient, rimmed in white and holding the report's
/// category icon on a white badge.
///
/// The tip is the marker's anchor, so [Marker.alignment] of
/// [Alignment.bottomCenter] puts the point exactly on the coordinate.
class _MapPin extends StatelessWidget {
  const _MapPin({required this.color, this.icon, this.width = 34});

  final Color color;
  final IconData? icon;
  final double width;

  @override
  Widget build(BuildContext context) {
    final badge = width * 0.56;
    return SizedBox(
      width: width,
      height: width * 1.3,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          Positioned.fill(
            child: CustomPaint(painter: _PinPainter(color: color)),
          ),
          Positioned(
            top: width / 2 - badge / 2,
            child: Container(
              width: badge,
              height: badge,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.18),
                    offset: const Offset(0, 1),
                    blurRadius: 3,
                  ),
                ],
              ),
              child: Icon(icon, size: badge * 0.62, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class _PinPainter extends CustomPainter {
  const _PinPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.width / 2;
    final center = Offset(size.width / 2, radius);
    final tip = Offset(size.width / 2, size.height);
    final reach = tip.dy - center.dy;
    if (reach <= radius) return;

    // Where the straight edges of a classic pin would leave the head. Drawing
    // the sides as curves from these points keeps the outline smooth.
    final phi = math.acos((radius / reach).clamp(-1.0, 1.0));
    final leftAngle = math.pi / 2 + phi;
    final rightAngle = math.pi / 2 - phi;
    final left =
        center +
        Offset(radius * math.cos(leftAngle), radius * math.sin(leftAngle));
    final right =
        center +
        Offset(radius * math.cos(rightAngle), radius * math.sin(rightAngle));

    final path = Path()
      ..arcTo(
        Rect.fromCircle(center: center, radius: radius),
        rightAngle,
        -(2 * math.pi - 2 * phi),
        true,
      );
    final shoulder = reach * 0.44;
    path
      ..quadraticBezierTo(left.dx, tip.dy - shoulder, tip.dx, tip.dy)
      ..quadraticBezierTo(right.dx, tip.dy - shoulder, right.dx, right.dy)
      ..close();

    canvas.drawShadow(path, Colors.black, 5, true);
    final gradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color.lerp(color, Colors.white, 0.32)!, color],
    ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawPath(path, Paint()..shader = gradient);
    // A white rim keeps the pin readable on both basemaps.
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_PinPainter oldDelegate) => oldDelegate.color != color;
}

/// Reports that sit on top of each other at the current zoom, drawn as one
/// numbered bubble.
class _ClusterPin extends StatelessWidget {
  const _ClusterPin({required this.count, required this.color});

  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 44,
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color.lerp(color, Colors.white, 0.3)!, color],
          ),
          border: Border.all(color: Colors.white, width: 2.6),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.22),
              offset: const Offset(0, 4),
              blurRadius: 10,
            ),
          ],
        ),
        child: Text(
          '$count',
          style: const TextStyle(
            fontSize: 15,
            height: 1,
            fontWeight: FontWeight.w900,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

/// A report pin that was tapped: a draggable card with the photo, the note and
/// where it was filed.
class _ReportSheet extends StatelessWidget {
  const _ReportSheet({required this.report, required this.scrollController});

  final SubmittedReport report;
  final ScrollController scrollController;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final (statusLabel, statusTone) = _status(strings, report.status);
    final address = report.locationLabel?.trim() ?? '';
    final ward = report.ward;

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(
          color: tokens.border.withValues(alpha: 0.85),
          width: 1.2,
        ),
      ),
      child: ListView(
        controller: scrollController,
        padding: EdgeInsets.fromLTRB(
          18,
          10,
          18,
          20 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4.5,
              decoration: BoxDecoration(
                color: tokens.hairline,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              _thumbnail(context),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      report.category.label(strings),
                      key: const Key('map-report-category'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: tokens.heading,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${strings.reportTrackingLabel} ${report.trackingCode}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              NsChip(label: statusLabel, tone: statusTone, compact: true),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            report.description,
            key: const Key('map-report-description'),
            style: TextStyle(
              fontSize: 13.5,
              height: 1.45,
              fontWeight: FontWeight.w600,
              color: tokens.ink,
            ),
          ),
          const SizedBox(height: 16),
          Container(height: 1, color: tokens.hairline),
          const SizedBox(height: 12),
          _DetailRow(
            icon: Icons.place_rounded,
            label: ward == null
                ? (address.isEmpty ? strings.reportReviewNoLocation : address)
                : (address.isEmpty
                      ? strings.wardLabel('$ward')
                      : '${strings.wardLabel('$ward')} · $address'),
          ),
          const SizedBox(height: 8),
          _DetailRow(
            key: const Key('map-report-coordinates'),
            icon: Icons.my_location_rounded,
            label: report.coordinates,
          ),
        ],
      ),
    );
  }

  Widget _thumbnail(BuildContext context) {
    final tokens = NsColors.of(context);
    final url = report.thumbnailUrl ?? report.photoUrl;
    final placeholder = Container(
      color: tokens.mint,
      alignment: Alignment.center,
      child: Icon(report.category.icon, size: 22, color: tokens.accentText),
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: 62,
        height: 62,
        child: url == null || url.trim().isEmpty
            ? placeholder
            : Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }

  static (String, NsChipTone) _status(AppStrings strings, String status) {
    return switch (status) {
      SubmittedReport.statusPending => (
        strings.reportStatusPending,
        NsChipTone.sun,
      ),
      SubmittedReport.statusUnderReview => (
        strings.reportStatusUnderReview,
        NsChipTone.sky,
      ),
      SubmittedReport.statusAssigned => (
        strings.reportStatusAssigned,
        NsChipTone.sky,
      ),
      SubmittedReport.statusResolved => (
        strings.reportStatusResolved,
        NsChipTone.green,
      ),
      SubmittedReport.statusCancelled => (
        strings.reportStatusCancelled,
        NsChipTone.muted,
      ),
      _ => (strings.reportStatusReported, NsChipTone.green),
    };
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({super.key, required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 14, color: tokens.muted),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              height: 1.4,
              fontWeight: FontWeight.w700,
              color: tokens.ink,
            ),
          ),
        ),
      ],
    );
  }
}

/// Reports that would overlap at the current zoom, with their centre kept up to
/// date as members are added.
class _PinCluster {
  _PinCluster({
    required this.latitude,
    required this.longitude,
    required this.reports,
  });

  double latitude;
  double longitude;
  final List<SubmittedReport> reports;

  void add(SubmittedReport report) {
    final count = reports.length;
    latitude = (latitude * count + report.latitude!) / (count + 1);
    longitude = (longitude * count + report.longitude!) / (count + 1);
    reports.add(report);
  }
}
