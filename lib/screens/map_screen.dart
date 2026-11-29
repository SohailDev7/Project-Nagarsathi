import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_vector_tiles/flutter_map_vector_tiles.dart' as vt;
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_strings.dart';
import '../models/citizen_location.dart';
import '../services/auth_service.dart';
import '../widgets/ns_bottom_nav.dart';

/// The citizen Map tab: an OpenFreeMap view centred on the ward the citizen
/// confirmed, so they can see the area their reports are routed to.
///
/// The style is OpenFreeMap's Positron: a muted vector basemap with roads,
/// water, buildings and place names but no points of interest — no hospital,
/// temple or shop icons. Our own map art and pins arrive in a later version,
/// so the surface stays clean apart from the attribution those tiles require.
class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    this.authService = const AuthService(),
    this.onOpenProfile,
  });

  final AuthService authService;

  /// Opens the profile after this screen pops. The map is pushed from Home,
  /// which owns the profile route and its callbacks.
  final VoidCallback? onOpenProfile;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  static const _styleUrl = 'https://tiles.openfreemap.org/styles/positron';
  static const _copyrightUrl = 'https://www.openstreetmap.org/copyright';

  /// Identifies the app to the tile server, as OpenFreeMap asks.
  static const _userAgent = 'NagarSathi/1.3.2 (com.softwarica.nagarsathi.projectnagarsathi)';

  /// Kathmandu, painted first so the map appears immediately; the saved ward
  /// replaces it as soon as Firestore replies.
  static const _fallbackCenter = LatLng(27.7172, 85.3240);
  static const _wardZoom = 16.0;
  static const _fallbackZoom = 12.0;

  final _mapController = MapController();

  vt.Style? _style;
  bool _styleFailed = false;
  CitizenLocation? _location;
  bool _mapReady = false;
  bool _centredOnWard = false;

  @override
  void initState() {
    super.initState();
    _loadStyle();
    _loadLocation();
  }

  @override
  void dispose() {
    _mapController.dispose();
    _style?.dispose();
    super.dispose();
  }

  Future<void> _loadStyle() async {
    try {
      final style = await vt.StyleReader(
        uri: _styleUrl,
        headers: const {'User-Agent': _userAgent},
      ).read();
      if (!mounted) {
        style.dispose();
        return;
      }
      setState(() => _style = style);
    } catch (error) {
      debugPrint('map style failed: $error');
      if (!mounted) return;
      setState(() => _styleFailed = true);
    }
  }

  Future<void> _loadLocation() async {
    final saved = await widget.authService.loadLocation();
    if (!mounted) return;
    setState(() => _location = saved);
    _centreOnWard();
  }

  void _onMapReady() {
    _mapReady = true;
    _centreOnWard();
  }

  /// Slides the camera to the saved ward once the map and profile are both
  /// ready, without ever showing a loading state over the tiles.
  void _centreOnWard() {
    final location = _location;
    if (!_mapReady || location == null || _centredOnWard) return;
    _centredOnWard = true;
    _mapController.move(
      LatLng(location.latitude, location.longitude),
      _wardZoom,
    );
  }

  Future<void> _openCopyright() async {
    try {
      await launchUrl(
        Uri.parse(_copyrightUrl),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      // No browser available: the attribution stays readable on screen.
    }
  }

  void _onNavSelected(int index) {
    switch (index) {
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

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final style = _style;
    final attribution = style == null
        ? ''
        : style.attributions.map((entry) => entry.text).join(' · ');

    return Scaffold(
      // The floating nav sits over the map, so it runs to the edges.
      extendBody: true,
      bottomNavigationBar: NsBottomNav(activeIndex: 2, onSelect: _onNavSelected),
      body: Stack(
        children: [
          Positioned.fill(
            child: style == null
                ? ColoredBox(
                    color: scheme.surface,
                    child: _styleFailed
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(32),
                              child: Text(
                                strings.mapUnavailable,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  )
                : FlutterMap(
                    mapController: _mapController,
                    options: MapOptions(
                      initialCenter: _fallbackCenter,
                      initialZoom: _fallbackZoom,
                      minZoom: 3,
                      maxZoom: 18,
                      backgroundColor: scheme.surface,
                      // Rotation adds nothing here and would tilt future pins.
                      interactionOptions: const InteractionOptions(
                        flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                      ),
                      onMapReady: _onMapReady,
                    ),
                    children: [
                      vt.VectorTileLayer(
                        theme: style.theme,
                        tileProviders: style.providers,
                        rasterSources: style.rasterSources,
                        sprites: style.sprites,
                        glyphs: style.glyphs,
                      ),
                    ],
                  ),
          ),
          if (attribution.isNotEmpty)
            Positioned(
              top: 0,
              right: 8,
              child: SafeArea(
                bottom: false,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 0.8,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: GestureDetector(
                      onTap: _openCopyright,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.42),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          child: Text(
                            attribution,
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontSize: 9.5,
                              height: 1.25,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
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
