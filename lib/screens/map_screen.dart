import 'dart:async';

import 'package:maplibre/maplibre.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../models/municipality.dart';
import '../models/ward_zone.dart';
import '../services/auth_service.dart';
import '../services/location_service.dart';
import '../services/ward_zone_service.dart';
import '../theme/app_theme.dart';
import '../utils/geo_polygon.dart';
import '../utils/map_support.dart';
import '../widgets/ns_bottom_nav.dart';
import '../widgets/ns_route.dart';
import 'feed_screen.dart';

/// The citizen Map tab: every activated ward boundary, the ward the account is
/// routed to and, from the live fix, the ward the phone is standing in.
///
/// The basemap follows the app theme: OpenFreeMap's colorful Bright style in
/// light mode and its Dark style in dark mode. Kathmandu's wards are green and
/// Lalitpur's are purple so the two municipalities stay distinguishable.
class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    this.authService = const AuthService(),
    this.locationService = const LocationService(),
    this.onOpenFeed,
    this.onOpenProfile,
  });

  final AuthService authService;

  /// Reads the current fix for the "you are here" dot and the current ward.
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
  static const _lightStyleUrl = 'https://tiles.openfreemap.org/styles/bright';
  static const _darkStyleUrl = 'https://styles.maptoolkit.org/dark.json';

  /// Kathmandu, painted first so the map appears immediately; the activated
  /// wards replace it as soon as Firestore replies.
  static const _fallbackCenter = Geographic(lon: 85.3240, lat: 27.7172);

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
  bool _styleLoaded = false;
  bool _styleFailed = false;
  bool _wardsLoaded = false;
  bool _fit = false;
  bool _locating = true;
  bool _highlightMyWard = true;
  bool _highlightCurrentWard = true;

  @override
  void initState() {
    super.initState();
    _loadWards();
    unawaited(_loadFix());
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

  /// Asks the device where it is for the "you are here" dot. Never throws, so
  /// a denied permission or a missing fix just leaves the dot off the map.
  Future<void> _loadFix() async {
    final fix = await widget.locationService.currentFix();
    if (!mounted) return;
    setState(() {
      _fix = fix;
      _locating = false;
    });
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
      controller.moveCamera(
        const CameraUpdate.position(center: _fallbackCenter, zoom: 12),
      );
      return;
    }
    final box = bboxOfPolygons([for (final zone in _zones) ...zone.polygons]);
    controller.moveCamera(
      _updateForBounds(
        box,
        padding: const EdgeInsets.fromLTRB(24, 116, 24, 132),
      ),
    );
  }

  CameraUpdate _updateForBounds(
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
      _updateForBounds(
        zone.bbox,
        padding: const EdgeInsets.fromLTRB(32, 126, 32, 146),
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
    if (!_highlightMyWard) setState(() => _highlightMyWard = true);
    unawaited(_focusZone(zone));
  }

  /// Lights up the boundary the phone is standing in and zooms to it.
  void _showCurrentWard() {
    final zone = _currentZone;
    if (zone == null) return;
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

  void _onNavSelected(int index) {
    switch (index) {
      case 1:
        if (widget.onOpenFeed != null) {
          final openFeed = widget.onOpenFeed!;
          Navigator.of(context).pop();
          openFeed();
        } else {
          Navigator.of(context).pushReplacement(
            NsPageRoute<void>(builder: (_) => const FeedScreen()),
          );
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
        Navigator.of(context).popUntil((route) => route.isFirst);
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

    final myZone = _myWardZone;
    final currentZone = _currentZone;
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

    final here = _fix;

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
                        isDark ? _darkStyleUrl : _lightStyleUrl,
                      ),
                      initCamera: const CameraUpdate.position(
                        center: _fallbackCenter,
                        zoom: 12,
                      ),
                      minZoom: 3,
                      maxZoom: 18,
                      // Rotation and tilt add nothing here and would skew future
                      // pins, so the map stays flat and north-up.
                      movements: const MapMovements(
                        rotate: false,
                        pitch: false,
                      ),
                    ),
                    onMapCreated: _onMapCreated,
                    onStyleLoaded: _onStyleLoaded,
                    onError: _onMapError,
                    layers: [
                      if (_zones.isNotEmpty) ...[
                        if (kmc.isNotEmpty)
                          PolygonLayer(
                            id: 'map-wards-kmc',
                            polygons: _polygons(kmc),
                            color: const .literal(AppColors.primary),
                            opacity: const .literal(0.14),
                            outlineColor: const .literal(AppColors.primaryDark),
                          ),
                        if (lmc.isNotEmpty)
                          PolygonLayer(
                            id: 'map-wards-lmc',
                            polygons: _polygons(lmc),
                            color: const .literal(_lmcFill),
                            opacity: const .literal(0.16),
                            outlineColor: const .literal(_lmcLine),
                          ),
                      ],
                      if (_highlightCurrentWard && currentZone != null) ...[
                        PolygonLayer(
                          id: 'map-current-ward',
                          polygons: _polygons([currentZone]),
                          color: const .literal(AppColors.sky),
                          opacity: const .literal(0.26),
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
                          opacity: const .literal(0.3),
                          outlineColor: const .literal(AppColors.primaryDeep),
                        ),
                        PolylineLayer(
                          id: 'map-my-ward-outline',
                          polylines: _outlines(myZone),
                          color: const .literal(AppColors.primaryDeep),
                          width: const .literal(3.4),
                        ),
                      ],
                    ],
                    children: [
                      if (here != null)
                        WidgetLayer(
                          markers: [
                            Marker(
                              point: Geographic(
                                lon: here.longitude,
                                lat: here.latitude,
                              ),
                              size: const Size(34, 34),
                              child: const _HereMarker(),
                            ),
                          ],
                        ),
                      SourceAttribution(
                        // Clear of the floating nav and the screen's rounded corner.
                        padding: const EdgeInsets.only(right: 10, bottom: 96),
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
                child: _MapBar(
                  myWardValue: myWardLabel,
                  currentWardValue: currentWardLabel,
                  myWardActive: _highlightMyWard && myZone != null,
                  currentWardActive:
                      _highlightCurrentWard && currentZone != null,
                  myWardEnabled: myZone != null,
                  currentWardEnabled: currentZone != null,
                  locating: _locating,
                  onTapMyWard: _showMyWard,
                  onTapCurrentWard: _showCurrentWard,
                  onLocate: _locate,
                ),
              ),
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

/// One compact strip at the top of the map: the saved ward, the ward the phone
/// is in, and a button to recentre on the live fix. Tapping either ward zooms
/// to its boundary and toggles its highlight.
class _MapBar extends StatelessWidget {
  const _MapBar({
    required this.myWardValue,
    required this.currentWardValue,
    required this.myWardActive,
    required this.currentWardActive,
    required this.myWardEnabled,
    required this.currentWardEnabled,
    required this.locating,
    required this.onTapMyWard,
    required this.onTapCurrentWard,
    required this.onLocate,
  });

  final String myWardValue;
  final String currentWardValue;
  final bool myWardActive;
  final bool currentWardActive;
  final bool myWardEnabled;
  final bool currentWardEnabled;
  final bool locating;
  final VoidCallback onTapMyWard;
  final VoidCallback onTapCurrentWard;
  final VoidCallback onLocate;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      height: 48,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: tokens.border.withValues(alpha: 0.9),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.08),
            offset: const Offset(0, 5),
            blurRadius: 16,
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: _WardChip(
              label: strings.mapMyWard,
              value: myWardValue,
              dotColor: AppColors.sun,
              borderColor: AppColors.primaryDeep,
              active: myWardActive,
              onTap: myWardEnabled ? onTapMyWard : null,
            ),
          ),
          Container(width: 1, height: 22, color: tokens.hairline),
          Expanded(
            child: _WardChip(
              label: strings.mapCurrentWard,
              value: currentWardValue,
              dotColor: AppColors.sky,
              borderColor: _MapScreenState._currentLine,
              active: currentWardActive,
              onTap: currentWardEnabled ? onTapCurrentWard : null,
            ),
          ),
          Container(width: 1, height: 22, color: tokens.hairline),
          SizedBox(
            width: 44,
            height: 48,
            child: Tooltip(
              message: strings.mapLocateMe,
              child: InkWell(
                onTap: onLocate,
                child: Center(
                  child: locating
                      ? SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation(
                              tokens.accentText,
                            ),
                          ),
                        )
                      : Icon(
                          Icons.my_location_rounded,
                          size: 20,
                          color: tokens.accentText,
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

class _WardChip extends StatelessWidget {
  const _WardChip({
    required this.label,
    required this.value,
    required this.dotColor,
    required this.borderColor,
    required this.active,
    required this.onTap,
  });

  final String label;
  final String value;
  final Color dotColor;
  final Color borderColor;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active ? dotColor : tokens.hairline,
                border: Border.all(
                  color: active ? borderColor : tokens.border,
                  width: 1,
                ),
              ),
            ),
            const SizedBox(width: 6),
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
                      fontSize: 9,
                      height: 1.1,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.2,
                      color: active ? tokens.ink : tokens.muted,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.15,
                      fontWeight: FontWeight.w900,
                      color: onTap == null ? tokens.muted : tokens.heading,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The dot for "you are here": a soft halo with a white-ringed centre so it
/// stays visible on both the bright and the dark basemap.
class _HereMarker extends StatelessWidget {
  const _HereMarker();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.sky.withValues(alpha: 0.22),
        ),
        child: Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: _MapScreenState._currentLine,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.32),
                offset: const Offset(0, 1),
                blurRadius: 4,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
