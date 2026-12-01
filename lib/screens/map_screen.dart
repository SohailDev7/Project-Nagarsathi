import 'dart:async';

import 'package:maplibre/maplibre.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../models/citizen_location.dart';
import '../models/municipality.dart';
import '../models/ward_zone.dart';
import '../services/auth_service.dart';
import '../services/ward_zone_service.dart';
import '../theme/app_theme.dart';
import '../utils/map_support.dart';
import '../widgets/ns_bottom_nav.dart';
import '../widgets/ns_route.dart';
import 'feed_screen.dart';

/// The citizen Map tab: a MapLibre map centred on the ward the citizen
/// confirmed, so they can see the area their reports are routed to.
///
/// The basemap follows the app theme: OpenFreeMap's colorful Bright style in
/// light mode and its Dark style in dark mode. MapLibre swaps the style when
/// the citizen changes theme, and the camera stays where it was, so the
/// ward's position is never lost.
class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    this.authService = const AuthService(),
    this.onOpenFeed,
    this.onOpenProfile,
  });

  final AuthService authService;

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

  /// Kathmandu, painted first so the map appears immediately; the saved ward
  /// replaces it as soon as Firestore replies.
  static const _fallbackCenter = Geographic(lon: 85.3240, lat: 27.7172);
  static const _wardZoom = 16.0;
  static const _fallbackZoom = 12.0;

  MapController? _controller;
  CitizenLocation? _location;
  List<WardZone> _zones = const [];
  bool _styleLoaded = false;
  bool _styleFailed = false;
  bool _centredOnWard = false;

  @override
  void initState() {
    super.initState();
    _loadLocation();
  }

  Future<void> _loadLocation() async {
    final saved = await widget.authService.loadLocation();
    if (!mounted) return;
    setState(() => _location = saved);
    _centreOnWard();
    unawaited(_loadZones());
  }

  /// Draws the activated ward boundaries so the citizen can see the coverage
  /// the super admin published.
  Future<void> _loadZones() async {
    final municipality = Municipality.fromValue(_location?.municipality);
    final zones = await WardZoneService.instance.loadActive(municipality);
    if (!mounted) return;
    setState(() => _zones = zones);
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
    _centreOnWard();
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

  /// Moves the camera to the saved ward once the map is ready, without ever
  /// showing a loading state over the tiles.
  void _centreOnWard() {
    final location = _location;
    final controller = _controller;
    if (!_styleLoaded ||
        controller == null ||
        location == null ||
        _centredOnWard) {
      return;
    }
    _centredOnWard = true;
    controller.moveCamera(
      CameraUpdate.position(
        center: Geographic(lon: location.longitude, lat: location.latitude),
        zoom: _wardZoom,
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

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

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
                        zoom: _fallbackZoom,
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
                      if (_zones.isNotEmpty)
                        PolygonLayer(
                          polygons: [
                            for (final zone in _zones)
                              for (final polygon in zone.polygons)
                                if (polygon.isNotEmpty)
                                  Feature(
                                    geometry: Polygon.from([
                                      for (final ring in polygon)
                                        [
                                          for (final point in ring)
                                            Geographic(
                                              lon: point[1],
                                              lat: point[0],
                                            ),
                                        ],
                                    ]),
                                  ),
                          ],
                          color: const .literal(AppColors.primary),
                          opacity: const .literal(0.16),
                          outlineColor: const .literal(AppColors.primaryDark),
                        ),
                    ],
                    children: [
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
