import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:maplibre/maplibre.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../features/map/view_models/map_view_model.dart';
import '../features/map/widgets/map_overlays.dart';
import '../l10n/app_strings.dart';
import '../models/civic_report.dart';
import '../models/municipality.dart';
import '../models/ward_zone.dart';
import '../services/auth_service.dart';
import '../services/location_service.dart';
import '../services/report_service.dart';
import '../theme/app_theme.dart';
import '../utils/geo_polygon.dart';
import '../utils/map_styles.dart';
import '../utils/map_support.dart';
import '../widgets/ns_bottom_nav.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_route.dart';
import 'report_issue_screen.dart';

/// The citizen Map tab.
///
/// The map runs edge to edge. A glass chip bar at the top carries the two wards
/// that matter - the one the account is routed to and the one the phone is
/// standing in - and a compact panel at the bottom summarises the ward the
/// citizen is currently in. Tapping either one lights up that boundary and
/// frames it.
///
/// Report pins are only drawn once the camera is close enough
/// ([_ReportPins.pinZoom]) that the pins mean something, and nearby reports
/// collapse into a count bubble until the citizen zooms further in. Far out,
/// where pins would be meaningless specks, a heat layer stands in for them so
/// the citizen still sees where their reports cluster.
class MapScreen extends StatelessWidget {
  const MapScreen({
    super.key,
    this.authService = const AuthService(),
    this.reportService,
    this.locationService = const LocationService(),
    this.onOpenFeed,
    this.onOpenProfile,
    this.showBottomNav = true,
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

  /// False when the screen is hosted inside the persistent tab shell, which
  /// owns the single bottom navigation bar.
  final bool showBottomNav;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<MapViewModel>(
      create: (_) => MapViewModel(
        authService: authService,
        reportService: reportService,
        locationService: locationService,
      )..start(),
      child: _MapView(
        onOpenFeed: onOpenFeed,
        onOpenProfile: onOpenProfile,
        showBottomNav: showBottomNav,
      ),
    );
  }
}

class _MapView extends StatefulWidget {
  const _MapView({
    this.onOpenFeed,
    this.onOpenProfile,
    this.showBottomNav = true,
  });

  final VoidCallback? onOpenFeed;
  final VoidCallback? onOpenProfile;
  final bool showBottomNav;

  @override
  State<_MapView> createState() => _MapViewState();
}

class _MapViewState extends State<_MapView> {
  /// Kathmandu, painted first so the map appears immediately; the activated
  /// wards replace it as soon as Firestore replies.
  static const _fallbackCenter = Geographic(lon: 85.3240, lat: 27.7172);

  /// Lalitpur's wards are purple so they never read as Kathmandu's green.
  static const _lmcFill = Color(0xFF8E5BD9);
  static const _lmcLine = Color(0xFF5B2E9E);

  /// The ward the phone is standing in, drawn in sky over everything else.
  static const _currentLine = Color(0xFF0B7FB5);

  /// Report heat: a soft warm halo around each cluster with a hotter core, so
  /// overlapping reports read as denser without hiding the basemap.
  static const _heatGlow = Color(0xFFF2733F);
  static const _heatCore = Color(0xFFD4380D);

  MapController? _controller;
  bool _fit = false;
  MapViewModel? _vm;

  /// Keeps the fix fresh while follow mode is on.
  Timer? _followTimer;

  /// A style change rebuilds the whole map widget, so the camera it had is
  /// carried over to the new one instead of dropping back to Kathmandu.
  Geographic? _restoreCenter;
  double? _restoreZoom;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final vm = context.read<MapViewModel>();
    _vm = vm;
    vm.onFitRequested = _fitCameraIfReady;
    vm.addListener(_onViewModelChanged);
  }

  @override
  void dispose() {
    _followTimer?.cancel();
    final vm = _vm;
    if (vm != null) {
      vm.removeListener(_onViewModelChanged);
      if (vm.onFitRequested == _fitCameraIfReady) vm.onFitRequested = null;
    }
    super.dispose();
  }

  /// Follow mode re-centres whenever a newer fix lands, without fighting a
  /// finger that is panning the map (a drag switches follow mode off).
  void _onViewModelChanged() {
    final vm = _vm;
    final controller = _controller;
    if (vm == null || controller == null) return;
    if (!vm.following || !vm.styleLoaded) return;
    final fix = vm.fix;
    final camera = controller.camera;
    if (fix == null || camera == null) return;
    if ((camera.center.lat - fix.latitude).abs() < 0.0002 &&
        (camera.center.lon - fix.longitude).abs() < 0.0002) {
      return;
    }
    controller.moveCamera(
      CameraUpdate.position(
        center: Geographic(lat: fix.latitude, lon: fix.longitude),
        zoom: math.max(camera.zoom, 15),
      ),
    );
  }

  void _onMapCreated(MapController controller) {
    _controller = controller;
    final center = _restoreCenter;
    final zoom = _restoreZoom;
    if (center == null || zoom == null) return;
    _restoreCenter = null;
    _restoreZoom = null;
    // The rebuilt map starts where the previous style left off, and the fit
    // that already happened must not yank it back to the city view.
    _fit = true;
    controller.moveCamera(CameraUpdate.position(center: center, zoom: zoom));
  }

  void _onStyleLoaded(StyleController style) {
    context.read<MapViewModel>().markStyleLoaded();
    _fitCameraIfReady();
  }

  void _onMapError(MapEventError error) {
    debugPrint('map ${error.kind.name} error: ${error.message}');
    // A failed tile or glyph keeps the map usable; only a style the map never
    // managed to load leaves nothing on screen to look at.
    if (error.kind != MapErrorKind.style) return;
    context.read<MapViewModel>().markStyleFailed();
  }

  /// Opens on both municipalities, so the citizen can see Lalitpur beside
  /// Kathmandu instead of only their own city.
  void _fitCameraIfReady() {
    final vm = context.read<MapViewModel>();
    final controller = _controller;
    if (_fit || !vm.styleLoaded || !vm.wardsLoaded || controller == null) {
      return;
    }
    _fit = true;

    if (vm.zones.isEmpty) {
      final first = vm.reports.isNotEmpty ? vm.reports.first : null;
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

    final box = bboxOfPolygons([for (final zone in vm.zones) ...zone.polygons]);
    controller.moveCamera(
      _cameraForBounds(
        box,
        padding: EdgeInsets.fromLTRB(
          24,
          96,
          24,
          MediaQuery.paddingOf(context).bottom + 200,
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
    if (controller == null || !context.read<MapViewModel>().styleLoaded) return;
    await controller.animateCamera(
      _cameraForBounds(
        zone.bbox,
        padding: EdgeInsets.fromLTRB(
          32,
          112,
          32,
          MediaQuery.paddingOf(context).bottom + 190,
        ),
      ),
      animation: const CameraAnimation.ease(
        duration: Duration(milliseconds: 420),
      ),
    );
  }

  /// Lights up the boundary the phone is standing in and zooms to it.
  void _showCurrentWard() {
    final vm = context.read<MapViewModel>();
    final zone = vm.currentZone;
    if (zone == null) return;
    HapticFeedback.selectionClick();
    vm.showCurrentWardHighlight();
    _focusZone(zone);
  }

  /// The saved ward and the ward the phone stands in are one and the same, so
  /// one tap lights that zone in both colours and frames it.
  void _showSameWard() {
    final vm = context.read<MapViewModel>();
    final zone = vm.currentZone ?? vm.myWardZone;
    if (zone == null) return;
    HapticFeedback.selectionClick();
    vm.showMyWardHighlight();
    vm.showCurrentWardHighlight();
    _focusZone(zone);
  }

  /// The one bar at the top stands for whichever ward matters right now: the
  /// saved one when the phone is standing in it too, otherwise the live one.
  /// Without a fix it falls back to the full ward list.
  void _onWardBarTap() {
    final vm = context.read<MapViewModel>();
    final myZone = vm.myWardZone;
    final currentZone = vm.currentZone;
    if (currentZone == null) {
      if (myZone != null) unawaited(_openWards());
      return;
    }
    if (myZone != null && myZone.docId == currentZone.docId) {
      _showSameWard();
      return;
    }
    _showCurrentWard();
  }

  /// Recentres on the phone, re-reading the fix when there was none yet.
  Future<void> _locate() async {
    final vm = context.read<MapViewModel>();
    final fix = vm.fix;
    if (fix == null) {
      if (!vm.locating) {
        setState(() {});
        await vm.loadFix();
      }
      return;
    }
    final controller = _controller;
    if (controller == null || !vm.styleLoaded) return;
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

  /// A single report opens straight away; a count bubble opens the list of
  /// reports inside it, with a shortcut to split the bubble by zooming in.
  void _openCluster(_PinCluster cluster, double zoom) {
    if (cluster.reports.length == 1) {
      _openReport(cluster.reports.first);
      return;
    }
    HapticFeedback.selectionClick();
    unawaited(
      _showSheet(
        (sheetContext) => _ClusterSheet(
          reports: cluster.reports,
          title: context.l10n.mapReportsHere(cluster.reports.length),
          distanceOf: (report) => _vm?.distanceTo(report),
          onOpenReport: (report) {
            Navigator.of(sheetContext).pop();
            _openReport(report);
          },
          onZoomIn: () {
            Navigator.of(sheetContext).pop();
            _zoomTo(
              cluster.longitude,
              cluster.latitude,
              math.min(17.5, zoom + 2),
            );
          },
        ),
      ),
    );
  }

  /// Follow mode keeps the camera on the phone, refreshing the fix every few
  /// seconds so the map walks with the citizen instead of waiting for a tap.
  /// Panning switches it off again.
  void _toggleFollowing() {
    final vm = context.read<MapViewModel>();
    if (vm.following) {
      _stopFollowing();
      return;
    }
    HapticFeedback.selectionClick();
    vm.setFollowing(true);
    _followTimer?.cancel();
    _followTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (!mounted) return;
      final live = context.read<MapViewModel>();
      if (!live.following) {
        _stopFollowing();
        return;
      }
      unawaited(live.loadFix());
    });
    unawaited(_locate());
  }

  void _stopFollowing() {
    _followTimer?.cancel();
    _followTimer = null;
    _vm?.setFollowing(false);
  }

  /// A style is only taken when the map is created, so switching to satellite
  /// rebuilds the map and carries the camera over to it.
  void _toggleSatellite() {
    final camera = _controller?.camera;
    if (camera != null) {
      _restoreCenter = camera.center;
      _restoreZoom = camera.zoom;
    }
    HapticFeedback.selectionClick();
    context.read<MapViewModel>().toggleSatellite();
  }

  /// A long press files a report at that spot: the ward it lands in is filled
  /// in, so the wizard opens with its pin already set.
  Future<void> _onLongPress(MapEventLongClick event) async {
    final vm = context.read<MapViewModel>();
    final latitude = event.point.lat;
    final longitude = event.point.lon;
    WardZone? zone;
    for (final candidate in vm.zones) {
      if (candidate.contains(latitude, longitude)) {
        zone = candidate;
        break;
      }
    }
    _stopFollowing();
    HapticFeedback.mediumImpact();
    final filed = await Navigator.of(context).push<bool>(
      NsPageRoute<bool>(
        builder: (_) => ReportIssueScreen(
          ward: zone?.ward,
          municipality: zone?.municipality.name,
          latitude: latitude,
          longitude: longitude,
        ),
      ),
    );
    if (!mounted || filed != true) return;
    await vm.refreshReports();
  }

  Future<void> _showSheet(WidgetBuilder builder) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: builder,
  );

  /// Categories, statuses and the time window in one sheet, so the map itself
  /// carries a single filter button instead of a chip per filter.
  Future<void> _openFilters() {
    HapticFeedback.selectionClick();
    final vm = context.read<MapViewModel>();
    return _showSheet((_) => _FiltersSheet(viewModel: vm));
  }

  /// The basemap, the boundaries and the ward list: the controls a citizen
  /// changes rarely enough that they do not belong on the map.
  Future<void> _openLayers() {
    HapticFeedback.selectionClick();
    final vm = context.read<MapViewModel>();
    return _showSheet(
      (sheetContext) => _LayersSheet(
        viewModel: vm,
        onToggleSatellite: _toggleSatellite,
        onOpenWards: () {
          Navigator.of(sheetContext).pop();
          unawaited(_openWards());
        },
      ),
    );
  }

  /// Every activated ward in both cities, searchable, with how many reports the
  /// map's current filters count inside each one.
  Future<void> _openWards() {
    HapticFeedback.selectionClick();
    final vm = context.read<MapViewModel>();
    return _showSheet(
      (sheetContext) => _WardListSheet(
        viewModel: vm,
        onPick: (zone) {
          Navigator.of(sheetContext).pop();
          _showBothWardHighlights();
          unawaited(_focusZone(zone));
        },
      ),
    );
  }

  /// The reports the map is currently counting inside [zone], opened from a
  /// ward count label.
  Future<void> _openWardReports(WardZone zone) {
    HapticFeedback.selectionClick();
    final vm = context.read<MapViewModel>();
    _showBothWardHighlights();
    unawaited(_focusZone(zone));
    return _showSheet(
      (sheetContext) => _WardReportsSheet(
        title: zone.label,
        reports: vm.reportsInZone(zone),
        nearby: vm.nearbyReports,
        distanceOf: vm.distanceTo,
        onOpenReport: (report) {
          Navigator.of(sheetContext).pop();
          _openReport(report);
        },
      ),
    );
  }

  void _showBothWardHighlights() {
    final vm = context.read<MapViewModel>();
    vm.showMyWardHighlight();
    vm.showCurrentWardHighlight();
  }

  void _zoomTo(double longitude, double latitude, double zoom) {
    final controller = _controller;
    if (controller == null) return;
    controller.animateCamera(
      CameraUpdate.position(
        center: Geographic(lon: longitude, lat: latitude),
        zoom: zoom,
      ),
      animation: const CameraAnimation.ease(
        duration: Duration(milliseconds: 380),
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

  static List<Feature<Point>> _reportPoints(List<SubmittedReport> reports) => [
    for (final report in reports)
      Feature<Point>(
        geometry: Point(
          Geographic(lon: report.longitude!, lat: report.latitude!),
        ),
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
    final vm = context.watch<MapViewModel>();

    final myZone = vm.myWardZone;
    final currentZone = vm.currentZone;
    final here = vm.fix;
    final pins = vm.pinReports;
    final heat = vm.heatReports;
    final wardCounts = vm.wardReportCounts;
    final nearby = vm.nearbyReports;
    final filterCount =
        vm.categoryKeys.length +
        vm.statusGroups.length +
        (vm.window == MapReportWindow.all ? 0 : 1);
    final showLegend = !vm.legendDismissed && heat.isNotEmpty;
    final filtersEmpty = vm.filtersActive && heat.isEmpty;
    final kmc = [
      for (final zone in vm.zones)
        if (zone.municipality == Municipality.kmc) zone,
    ];
    final lmc = [
      for (final zone in vm.zones)
        if (zone.municipality == Municipality.lmc) zone,
    ];

    final savedWard = vm.savedWard;
    final myWardLabel = savedWard == null
        ? strings.mapWardUnknown
        : '${Municipality.fromValue(vm.savedMunicipality).code} · '
              '${strings.mapWardValue(savedWard)}';
    final currentWardLabel = currentZone == null
        ? (vm.locating ? strings.mapFindingYou : strings.mapNoWardHere)
        : '${currentZone.municipality.code} · '
              '${strings.mapWardValue(currentZone.ward)}';
    final currentWardDetail = vm.reportsInCurrentZone == 0
        ? strings.mapNoReportsInWard
        : strings.mapReportsInWard(vm.reportsInCurrentZone);

    // Standing in the ward saved on the account would otherwise draw the same
    // ward twice, in two colours, so the two pills collapse into one.
    final sameWardZone =
        myZone != null &&
        currentZone != null &&
        myZone.docId == currentZone.docId;

    final pinColor = isDark ? AppColors.primary : AppColors.primaryDark;

    return Scaffold(
      // The floating nav sits over the map, so it runs to the edges.
      extendBody: widget.showBottomNav,
      bottomNavigationBar: widget.showBottomNav
          ? NsBottomNav(activeIndex: 2, onSelect: _onNavSelected)
          : null,
      body: Stack(
        children: [
          Positioned.fill(
            child: !mapRenderingSupported
                ? const SizedBox.shrink()
                : MapLibreMap(
                    // MapLibre takes a style when the map is created, so the
                    // satellite switch rebuilds the map widget.
                    key: ValueKey('map-style-${vm.satellite}'),
                    options: MapOptions(
                      style: vm.satellite
                          ? MapStyle.json(MapStyles.satellite)
                          : MapStyle.url(
                              MapStyles.forBrightness(
                                Theme.of(context).brightness,
                              ),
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
                    onLongClick: _onLongPress,
                    // A finger on the map means the citizen wants to look
                    // around, so follow mode steps aside.
                    onDragStart: (_) => _stopFollowing(),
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
                      if (vm.highlightCurrentWard && currentZone != null) ...[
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
                      if (vm.highlightMyWard && myZone != null) ...[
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
                      // Below pin zoom the pins are specks, so the reports are
                      // drawn as heat instead: a wide halo under a hot core,
                      // both of which fade out as the pins take over.
                      if (heat.isNotEmpty) ...[
                        CircleLayer(
                          id: 'map-report-heat-glow',
                          points: _reportPoints(heat),
                          radius: const .literal(42),
                          blur: const .literal(36),
                          color: const .literal(_heatGlow),
                          opacity: const .literal(0.4),
                          maxZoom: _ReportPins.pinZoom,
                        ),
                        CircleLayer(
                          id: 'map-report-heat-core',
                          points: _reportPoints(heat),
                          radius: const .literal(15),
                          blur: const .literal(13),
                          color: const .literal(_heatCore),
                          opacity: const .literal(0.48),
                          maxZoom: _ReportPins.pinZoom,
                        ),
                      ],
                    ],
                    children: [
                      if (mapRenderingSupported)
                        _ReportPins(
                          reports: pins,
                          color: pinColor,
                          onOpenReport: _openReport,
                          onOpenCluster: _openCluster,
                        ),
                      if (mapRenderingSupported && wardCounts.isNotEmpty)
                        _WardCounts(
                          zones: vm.zones,
                          counts: wardCounts,
                          onTap: _openWardReports,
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
                          bottom: bottomInset + 216,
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
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _WardPill(
                            key: sameWardZone
                                ? const Key('map-ward-pill-same')
                                : null,
                            label: sameWardZone
                                ? strings.mapWardSameHere
                                : '${strings.mapMyWard} · $myWardLabel',
                            value: currentWardLabel,
                            icon: sameWardZone
                                ? Icons.where_to_vote_rounded
                                : Icons.near_me_rounded,
                            tint: sameWardZone ? AppColors.sun : AppColors.sky,
                            edge: sameWardZone
                                ? AppColors.primaryDeep
                                : _currentLine,
                            active:
                                vm.highlightCurrentWard && currentZone != null,
                            onTap: _onWardBarTap,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            _RoundButton(
                              icon: Icons.tune_rounded,
                              tooltip: strings.mapFilters,
                              onTap: _openFilters,
                            ),
                            if (filterCount > 0)
                              Positioned(
                                right: -2,
                                top: -2,
                                child: _FilterBadge(count: filterCount),
                              ),
                          ],
                        ),
                      ],
                    ),
                    if (filtersEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: _NoticePill(label: strings.mapNoMatches),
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
                if (showLegend)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: MapLegendChip(onDismiss: vm.dismissLegend),
                    ),
                  ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    _RoundButton(
                      icon: Icons.layers_rounded,
                      tooltip: strings.mapLayers,
                      onTap: _openLayers,
                    ),
                    const SizedBox(width: 8),
                    _RoundButton(
                      icon: vm.following
                          ? Icons.gps_fixed_rounded
                          : Icons.my_location_rounded,
                      tooltip: vm.following
                          ? strings.mapFollowing
                          : strings.mapLocateMe,
                      primary: true,
                      busy: vm.locating && here == null,
                      onTap: _toggleFollowing,
                    ),
                  ],
                ),
                // The panel only earns its place once there is a ward to count
                // reports in; before that the bar above already says where the
                // citizen is, so a second card would be a duplicate.
                if (currentZone != null) ...[
                  const SizedBox(height: 8),
                  _WardPanel(
                    title: currentWardLabel,
                    detail: currentWardDetail,
                    nearby: nearby.isEmpty
                        ? null
                        : strings.mapNearbyCount(nearby.length),
                    tint: AppColors.sky,
                    edge: _currentLine,
                    loading: vm.locating,
                    onTap: _showCurrentWard,
                  ),
                ],
              ],
            ),
          ),
          if (vm.styleFailed && !vm.styleLoaded)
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

class _WardPill extends StatelessWidget {
  const _WardPill({
    super.key,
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
    this.nearby,
  });

  final String title;
  final String detail;

  /// How many reports are within reach, or null when the phone has no fix.
  final String? nearby;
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
                    if (detail.isNotEmpty) ...[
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
                  ],
                ),
              ),
              if (nearby != null) ...[
                const SizedBox(width: 6),
                Text(
                  nearby!,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: tokens.muted,
                  ),
                ),
              ],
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

/// The count on the filter button, so the map still shows that it is narrowed
/// without a row of chips reminding the citizen of it.
class _FilterBadge extends StatelessWidget {
  const _FilterBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        constraints: const BoxConstraints(minWidth: 17),
        height: 17,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.primaryDeep,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white, width: 1.5),
        ),
        child: Text(
          '$count',
          style: const TextStyle(
            fontSize: 9.5,
            height: 1,
            fontWeight: FontWeight.w900,
            color: Colors.white,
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
/// again as soon as the citizen zooms back out, handing over to the heat layer
/// in [_MapViewState] that shows where the reports are at that distance.
/// Reports that would overlap at that zoom are grouped into one bubble.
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
                      // The pin's colour is its status, so the map reads at a
                      // glance instead of needing a tap per pin.
                      color: MapStatusColors.of(cluster.reports.first.status),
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

/// A one-line notice that floats under the filters, e.g. when nothing matches.
class _NoticePill extends StatelessWidget {
  const _NoticePill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: tokens.surface.withValues(alpha: isDark ? 0.9 : 0.95),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tokens.border.withValues(alpha: 0.75)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          height: 1.15,
          fontWeight: FontWeight.w800,
          color: tokens.muted,
        ),
      ),
    );
  }
}

/// Report counts drawn on each ward while the camera is too far out for pins.
///
/// Tapping one frames the ward and lists its reports, so a number on the map is
/// always a way in.
class _WardCounts extends StatelessWidget {
  const _WardCounts({
    required this.zones,
    required this.counts,
    required this.onTap,
  });

  final List<WardZone> zones;
  final Map<String, int> counts;
  final ValueChanged<WardZone> onTap;

  @override
  Widget build(BuildContext context) {
    final zoom = CameraPosition.maybeOf(context)?.zoom ?? 0;
    if (zoom >= _ReportPins.pinZoom) return const SizedBox.shrink();

    final markers = <Marker>[];
    for (final zone in zones) {
      final count = counts[zone.docId];
      if (count == null) continue;
      final box = zone.bbox;
      markers.add(
        Marker(
          point: Geographic(
            lon: (box[1] + box[3]) / 2,
            lat: (box[0] + box[2]) / 2,
          ),
          size: const Size(44, 26),
          child: MapWardCountLabel(
            count: count,
            ward: zone.ward,
            onTap: () => onTap(zone),
          ),
        ),
      );
    }
    if (markers.isEmpty) return const SizedBox.shrink();
    return WidgetLayer(allowInteraction: true, markers: markers);
  }
}

/// The sheet behind a count bubble: every report the bubble stands for, plus a
/// shortcut that zooms until the bubble splits.
class _ClusterSheet extends StatelessWidget {
  const _ClusterSheet({
    required this.reports,
    required this.title,
    required this.distanceOf,
    required this.onOpenReport,
    required this.onZoomIn,
  });

  final List<SubmittedReport> reports;
  final String title;
  final double? Function(SubmittedReport report) distanceOf;
  final ValueChanged<SubmittedReport> onOpenReport;
  final VoidCallback onZoomIn;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    return _SheetFrame(
      title: title,
      trailing: TextButton.icon(
        onPressed: onZoomIn,
        icon: const Icon(Icons.zoom_in_rounded, size: 17),
        label: Text(strings.mapZoomIn),
      ),
      child: ListView(
        shrinkWrap: true,
        padding: EdgeInsets.fromLTRB(
          12,
          2,
          12,
          14 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          for (final report in reports)
            _ReportRow(
              report: report,
              distance: distanceOf(report),
              onTap: () => onOpenReport(report),
            ),
        ],
      ),
    );
  }
}

/// The reports the map counts inside one ward, with the ones around the phone
/// one tab away so the map needs no second card for them.
class _WardReportsSheet extends StatefulWidget {
  const _WardReportsSheet({
    required this.title,
    required this.reports,
    required this.nearby,
    required this.distanceOf,
    required this.onOpenReport,
  });

  final String title;
  final List<SubmittedReport> reports;
  final List<SubmittedReport> nearby;
  final double? Function(SubmittedReport report) distanceOf;
  final ValueChanged<SubmittedReport> onOpenReport;

  @override
  State<_WardReportsSheet> createState() => _WardReportsSheetState();
}

class _WardReportsSheetState extends State<_WardReportsSheet> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final reports = _tab == 0 ? widget.reports : widget.nearby;

    return _SheetFrame(
      title: widget.title,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
            child: _SheetTabs(
              labels: [
                strings.mapReportsHere(widget.reports.length),
                strings.mapNearbyShort,
              ],
              index: _tab,
              onChanged: (index) => setState(() => _tab = index),
            ),
          ),
          Flexible(
            child: reports.isEmpty
                ? Padding(
                    padding: EdgeInsets.fromLTRB(
                      18,
                      8,
                      18,
                      22 + MediaQuery.paddingOf(context).bottom,
                    ),
                    child: Text(
                      _tab == 0
                          ? strings.mapWardReportsEmpty
                          : strings.mapNearbyEmpty,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: tokens.muted,
                      ),
                    ),
                  )
                : ListView(
                    shrinkWrap: true,
                    padding: EdgeInsets.fromLTRB(
                      12,
                      0,
                      12,
                      14 + MediaQuery.paddingOf(context).bottom,
                    ),
                    children: [
                      for (final report in reports)
                        _ReportRow(
                          report: report,
                          distance: widget.distanceOf(report),
                          onTap: () => widget.onOpenReport(report),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// Two equal tabs, for a sheet that holds two lists of the same thing.
class _SheetTabs extends StatelessWidget {
  const _SheetTabs({
    required this.labels,
    required this.index,
    required this.onChanged,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Container(
      height: 38,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: tokens.surfaceSoft,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tokens.border.withValues(alpha: 0.7)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Semantics(
                button: true,
                selected: i == index,
                child: InkWell(
                  onTap: () => onChanged(i),
                  borderRadius: BorderRadius.circular(999),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOut,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: i == index ? tokens.surface : Colors.transparent,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: i == index
                            ? tokens.border.withValues(alpha: 0.9)
                            : Colors.transparent,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        labels[i],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.1,
                          fontWeight: FontWeight.w900,
                          color: i == index ? tokens.heading : tokens.muted,
                        ),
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

/// Every activated ward, grouped by city and searchable, with what the map
/// currently counts inside each one.
class _WardListSheet extends StatefulWidget {
  const _WardListSheet({required this.viewModel, required this.onPick});

  final MapViewModel viewModel;
  final ValueChanged<WardZone> onPick;

  @override
  State<_WardListSheet> createState() => _WardListSheetState();
}

class _WardListSheetState extends State<_WardListSheet> {
  final _field = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final vm = widget.viewModel;
    final query = _query.trim();
    final zones = query.isEmpty ? vm.zones : vm.searchZones(query);
    final counts = vm.wardReportCounts;

    final rows = <Widget>[];
    if (query.isNotEmpty) {
      if (zones.isEmpty) {
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 12, 2, 2),
            child: Text(
              strings.mapSearchEmpty,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: tokens.muted,
              ),
            ),
          ),
        );
      } else {
        for (final zone in zones) {
          rows.add(
            _WardListRow(
              label:
                  '${zone.municipality.code} · ${strings.mapWardValue(zone.ward)}',
              count: counts[zone.docId] ?? 0,
              mine: false,
              here: false,
              onTap: () => widget.onPick(zone),
            ),
          );
        }
      }
    } else {
      for (final municipality in Municipality.values) {
        final wards = [
          for (final zone in zones)
            if (zone.municipality == municipality) zone,
        ]..sort((a, b) => a.ward.compareTo(b.ward));
        if (wards.isEmpty) continue;
        rows.add(_SheetSection(label: municipality.label, inset: 2));
        for (final zone in wards) {
          rows.add(
            _WardListRow(
              label: zone.name.trim().isEmpty
                  ? strings.mapWardValue(zone.ward)
                  : '${zone.name.trim()} · ${strings.mapWardValue(zone.ward)}',
              count: counts[zone.docId] ?? 0,
              mine: zone.docId == vm.myWardZone?.docId,
              here: zone.docId == vm.currentZone?.docId,
              onTap: () => widget.onPick(zone),
            ),
          );
        }
      }
    }

    return _SheetFrame(
      title: strings.mapWardsTitle,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          12 + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('map-search-field'),
              controller: _field,
              textInputAction: TextInputAction.search,
              onChanged: (value) => setState(() => _query = value),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: tokens.heading,
              ),
              decoration: InputDecoration(
                isDense: true,
                hintText: strings.mapSearchHint,
                hintStyle: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: tokens.muted,
                ),
                prefixIcon: Icon(
                  Icons.search_rounded,
                  size: 19,
                  color: tokens.muted,
                ),
                filled: true,
                fillColor: tokens.surfaceSoft,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: tokens.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: tokens.border),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Flexible(child: ListView(shrinkWrap: true, children: rows)),
          ],
        ),
      ),
    );
  }
}

class _WardListRow extends StatelessWidget {
  const _WardListRow({
    required this.label,
    required this.count,
    required this.mine,
    required this.here,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool mine;
  final bool here;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
          child: Row(
            children: [
              if (mine || here) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: mine ? AppColors.sun : AppColors.sky,
                  ),
                ),
                const SizedBox(width: 8),
              ] else
                const SizedBox(width: 15),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.2,
                    fontWeight: FontWeight.w800,
                    color: tokens.heading,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  color: tokens.muted,
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, size: 18, color: tokens.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// Every map filter in one sheet: how far back to look, which statuses and
/// which categories. One place to narrow the map, and one place to widen it
/// again.
class _FiltersSheet extends StatelessWidget {
  const _FiltersSheet({required this.viewModel});

  final MapViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;

    final windows = <(MapReportWindow, String, IconData)>[
      (
        MapReportWindow.week,
        strings.mapWindowWeek,
        Icons.calendar_view_week_rounded,
      ),
      (
        MapReportWindow.month,
        strings.mapWindowMonth,
        Icons.calendar_month_rounded,
      ),
      (MapReportWindow.all, strings.mapWindowAll, Icons.all_inclusive_rounded),
    ];
    final groups = <(String, String, IconData)>[
      (
        MapViewModel.statusGroupPending,
        strings.reportStatusPending,
        Icons.hourglass_bottom_rounded,
      ),
      (
        MapViewModel.statusGroupReview,
        strings.reportStatusUnderReview,
        Icons.build_circle_outlined,
      ),
      (
        MapViewModel.statusGroupResolved,
        strings.reportStatusResolved,
        Icons.check_circle_outline_rounded,
      ),
    ];

    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) {
        final tokens = NsColors.of(context);
        final categories = viewModel.categoriesInPlay;
        return _SheetFrame(
          title: strings.mapFilters,
          trailing: viewModel.filtersActive
              ? TextButton(
                  onPressed: viewModel.clearFilters,
                  child: Text(strings.mapClearFilters),
                )
              : null,
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.only(
              bottom: 16 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              _SheetSection(label: strings.mapWindowLabel),
              for (final (window, label, icon) in windows)
                _FilterTile(
                  label: label,
                  icon: icon,
                  selected: viewModel.window == window,
                  onTap: () => viewModel.setWindow(window),
                ),
              _SheetSection(label: strings.mapAllStatuses),
              for (final (group, label, icon) in groups)
                _FilterTile(
                  label: label,
                  icon: icon,
                  selected: viewModel.statusGroups.contains(group),
                  onTap: () => viewModel.toggleStatusGroup(group),
                ),
              _SheetSection(label: strings.mapAllCategories),
              if (categories.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
                  child: Text(
                    strings.mapNoMatches,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: tokens.muted,
                    ),
                  ),
                )
              else
                for (final category in categories)
                  _FilterTile(
                    label: category.label(strings),
                    icon: category.icon,
                    selected: viewModel.categoryKeys.contains(category.key),
                    onTap: () => viewModel.toggleCategory(category.key),
                  ),
            ],
          ),
        );
      },
    );
  }
}

/// A small label over a group of rows in a sheet.
class _SheetSection extends StatelessWidget {
  const _SheetSection({required this.label, this.inset = 18});

  final String label;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 14, inset, 6),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          height: 1.1,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.4,
          color: tokens.muted,
        ),
      ),
    );
  }
}

/// The map's rarely-changed controls, kept off the map so only the controls
/// used on every visit float over it.
class _LayersSheet extends StatelessWidget {
  const _LayersSheet({
    required this.viewModel,
    required this.onToggleSatellite,
    required this.onOpenWards,
  });

  final MapViewModel viewModel;
  final VoidCallback onToggleSatellite;
  final VoidCallback onOpenWards;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;

    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) => _SheetFrame(
        title: strings.mapLayers,
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.only(
            top: 4,
            bottom: 16 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            _LayerRow(
              icon: viewModel.satellite
                  ? Icons.map_rounded
                  : Icons.satellite_alt_rounded,
              label: viewModel.satellite
                  ? strings.mapStandard
                  : strings.mapSatellite,
              onTap: onToggleSatellite,
              trailing: Switch.adaptive(
                value: viewModel.satellite,
                onChanged: (_) => onToggleSatellite(),
              ),
            ),
            _LayerRow(
              icon: Icons.grid_view_rounded,
              label: strings.mapWardsTitle,
              onTap: onOpenWards,
            ),
            _LayerRow(
              icon: Icons.refresh_rounded,
              label: strings.mapRefreshWards,
              busy: viewModel.refreshingWards,
              onTap: () => viewModel.refreshWards(),
            ),
            _SheetSection(label: strings.mapLegend),
            const Padding(
              padding: EdgeInsets.fromLTRB(18, 4, 18, 0),
              child: MapLegendLines(),
            ),
          ],
        ),
      ),
    );
  }
}

/// One row of the map settings sheet.
class _LayerRow extends StatelessWidget {
  const _LayerRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.trailing,
    this.busy = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Widget? trailing;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: busy ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: 18, color: tokens.muted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: tokens.heading,
                  ),
                ),
              ),
              if (busy)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

/// One selectable row of a filter sheet.
class _FilterTile extends StatelessWidget {
  const _FilterTile({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            child: Row(
              children: [
                Icon(icon, size: 18, color: tokens.muted),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: tokens.heading,
                    ),
                  ),
                ),
                Icon(
                  selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                  size: 20,
                  color: selected ? AppColors.primaryDeep : tokens.border,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A report inside one of the map's list sheets.
class _ReportRow extends StatelessWidget {
  const _ReportRow({
    required this.report,
    required this.distance,
    required this.onTap,
  });

  final SubmittedReport report;
  final double? distance;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final statusColor = MapStatusColors.of(report.status);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: statusColor.withValues(alpha: 0.14),
                  border: Border.all(color: statusColor.withValues(alpha: 0.5)),
                ),
                child: Icon(report.category.icon, size: 16, color: statusColor),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      report.category.label(strings),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.15,
                        fontWeight: FontWeight.w900,
                        color: tokens.heading,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      (report.locationLabel ?? '').trim().isEmpty
                          ? report.trackingCode
                          : report.locationLabel!.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (distance != null) ...[
                const SizedBox(width: 8),
                Text(
                  MapDistance.format(distance, strings),
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: tokens.muted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The shared shell of every map sheet: grab handle, title and content.
class _SheetFrame extends StatelessWidget {
  const _SheetFrame({required this.title, required this.child, this.trailing});

  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.72,
      ),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(
          color: tokens.border.withValues(alpha: 0.85),
          width: 1.2,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 42,
            height: 4.5,
            margin: const EdgeInsets.only(top: 10),
            decoration: BoxDecoration(
              color: tokens.hairline,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 10, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.15,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.3,
                      color: tokens.heading,
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
          Flexible(child: child),
        ],
      ),
    );
  }
}
