import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:maplibre/maplibre.dart';
import 'package:material_ui/material_ui.dart';

import '../model/ward_zone.dart';
import '../constants/app_theme.dart';
import '../constants/map_styles.dart';
import '../constants/map_support.dart';
import 'ns_back_button.dart';
import 'ns_chip.dart';

/// Pinpoint map for one report (US-25).
///
/// Draws the ward boundary the report belongs to, a pin on the exact spot the
/// citizen picked, and lets the officer pan and zoom around it. The expand pill
/// opens [CaseLocationMapScreen] when the officer needs the whole map.
///
/// Widget tests run without a MapLibre platform implementation, so they get a
/// static panel with the same coordinates instead of an exception.
class NsCaseLocationMap extends StatelessWidget {
  const NsCaseLocationMap({
    super.key,
    required this.latitude,
    required this.longitude,
    this.zone,
    this.height = 210,
    this.radius = 18,
    this.onExpand,
  });

  final double latitude;
  final double longitude;

  /// Boundary of the ward the report was routed to, when it could be loaded.
  final WardZone? zone;

  final double height;
  final double radius;

  /// Shows the expand pill over the map; opens the fullscreen map.
  final VoidCallback? onExpand;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final point = Geographic(lon: longitude, lat: latitude);

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        key: const Key('case-map'),
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (!mapRenderingSupported)
              _StaticPanel(
                latitude: latitude,
                longitude: longitude,
                tokens: tokens,
              )
            else
              MapLibreMap(
                // The map lives inside a scrolling page, so it claims drag and
                // pinch up front instead of handing them to the scroll view.
                gestureRecognizers: const {
                  Factory<OneSequenceGestureRecognizer>(
                    EagerGestureRecognizer.new,
                  ),
                },
                options: MapOptions(
                  style: MapStyle.url(
                    MapStyles.forBrightness(Theme.of(context).brightness),
                  ),
                  initCamera: CameraUpdate.position(center: point, zoom: 16),
                  minZoom: 3,
                  maxZoom: 18,
                  // A report pin marks a flat, north-up spot; rotation would
                  // make it harder to compare with the printed address.
                  movements: const MapMovements(rotate: false, pitch: false),
                ),
                layers: [
                  if (zone != null) ...[
                    PolygonLayer(
                      id: 'case-ward-fill',
                      polygons: _casePolygons(zone!),
                      color: const .literal(AppColors.sky),
                      opacity: const .literal(0.14),
                      outlineColor: const .literal(AppColors.primaryDeep),
                    ),
                    PolylineLayer(
                      id: 'case-ward-outline',
                      polylines: _caseOutlines(zone!),
                      color: const .literal(AppColors.primaryDeep),
                      width: const .literal(2.6),
                    ),
                  ],
                ],
                children: [
                  WidgetLayer(
                    markers: [
                      Marker(
                        point: point,
                        size: const Size(52, 52),
                        child: _MapPinDot(
                          color: isDark
                              ? AppColors.primaryLight
                              : AppColors.primaryDark,
                          size: 44,
                        ),
                      ),
                    ],
                  ),
                  Positioned(
                    left: 8,
                    bottom: 8,
                    child: _CoordinatesPill(
                      latitude: latitude,
                      longitude: longitude,
                    ),
                  ),
                  SourceAttribution(
                    padding: const EdgeInsets.only(right: 6, bottom: 4),
                    backgroundColor: Colors.black.withValues(alpha: 0.42),
                    iconColor: Colors.white,
                    textStyle: const TextStyle(
                      fontSize: 8.5,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            if (onExpand != null)
              Positioned(
                top: 8,
                right: 8,
                child: _ExpandPill(
                  key: const Key('case-map-expand'),
                  onTap: onExpand!,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The report's pin at full size: a soft ward halo under a rimmed dot.
class _MapPinDot extends StatelessWidget {
  const _MapPinDot({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final halo = size + 12;
    return Center(
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: halo,
            height: halo,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: 0.16),
              border: Border.all(color: color.withValues(alpha: 0.3), width: 1),
            ),
          ),
          Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  offset: const Offset(0, 2),
                  blurRadius: 7,
                ),
              ],
            ),
            child: const Icon(
              Icons.location_on_rounded,
              size: 22,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

class _CoordinatesPill extends StatelessWidget {
  const _CoordinatesPill({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.52),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          '${latitude.toStringAsFixed(4)}, ${longitude.toStringAsFixed(4)}',
          style: const TextStyle(
            fontSize: 9,
            height: 1.1,
            letterSpacing: 0.2,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

/// Small glass pill that opens the fullscreen map, like the ward-zone map's.
class _ExpandPill extends StatelessWidget {
  const _ExpandPill({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Tooltip(
      message: 'Open fullscreen map',
      child: Material(
        color: tokens.surface.withValues(alpha: isDark ? 0.92 : 0.96),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(999),
          side: BorderSide(color: tokens.border, width: 1.4),
        ),
        child: InkWell(
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.open_in_full_rounded,
                  size: 12,
                  color: tokens.heading,
                ),
                const SizedBox(width: 4),
                Text(
                  'Fullscreen',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                    color: tokens.heading,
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

/// The report location on a full-bleed map, for checking the pin against the
/// street around it.
///
/// Follows the super-admin ward-zone map: a glass bar on top with the way back,
/// zoom and recentre controls on the right, and the pin's details on a card at
/// the bottom. The satellite switch rebuilds the map, so the camera is carried
/// over to the new style instead of dropping back to the default view.
class CaseLocationMapScreen extends StatefulWidget {
  const CaseLocationMapScreen({
    super.key,
    required this.latitude,
    required this.longitude,
    this.zone,
    this.title = 'Report location',
    this.subtitle,
    this.ward,
    this.address,
    this.landmarks = const [],
  });

  final double latitude;
  final double longitude;

  /// Boundary of the ward the report was routed to, when it could be loaded.
  final WardZone? zone;

  final String title;
  final String? subtitle;
  final int? ward;
  final String? address;
  final List<String> landmarks;

  @override
  State<CaseLocationMapScreen> createState() => _CaseLocationMapScreenState();
}

class _CaseLocationMapScreenState extends State<CaseLocationMapScreen> {
  MapController? _controller;
  bool _styleLoaded = false;
  bool _satellite = false;

  /// A style change rebuilds the whole map widget, so the camera it had is
  /// carried over to the new one instead of jumping back to the pin.
  Geographic? _restoreCenter;
  double? _restoreZoom;
  bool _restoredCamera = false;

  Geographic get _point =>
      Geographic(lon: widget.longitude, lat: widget.latitude);

  void _onMapCreated(MapController controller) {
    _controller = controller;
    final center = _restoreCenter;
    final zoom = _restoreZoom;
    _restoreCenter = null;
    _restoreZoom = null;
    if (center == null || zoom == null) return;
    _restoredCamera = true;
    controller.moveCamera(CameraUpdate.position(center: center, zoom: zoom));
  }

  void _onStyleLoaded() {
    _styleLoaded = true;
    if (_restoredCamera) {
      _restoredCamera = false;
      return;
    }
    _recenter(animate: false);
  }

  Future<void> _recenter({bool animate = true}) async {
    final controller = _controller;
    if (controller == null || !_styleLoaded) return;
    final update = CameraUpdate.position(center: _point, zoom: 16.5);
    if (animate) {
      await controller.animateCamera(
        update,
        animation: const CameraAnimation.ease(
          duration: Duration(milliseconds: 400),
        ),
      );
    } else {
      await controller.moveCamera(update);
    }
  }

  Future<void> _zoomBy(double delta) async {
    final controller = _controller;
    if (controller == null || !_styleLoaded) return;
    final camera = controller.camera;
    if (camera == null) return;
    await controller.animateCamera(
      CameraUpdate.position(
        center: camera.center,
        zoom: (camera.zoom + delta).clamp(3.0, 18.0),
      ),
      animation: const CameraAnimation.ease(
        duration: Duration(milliseconds: 200),
      ),
    );
  }

  void _toggleSatellite() {
    final camera = _controller?.camera;
    if (camera != null) {
      _restoreCenter = camera.center;
      _restoreZoom = camera.zoom;
    }
    HapticFeedback.selectionClick();
    setState(() => _satellite = !_satellite);
  }

  Future<void> _copyCoordinates() async {
    final text =
        '${widget.latitude.toStringAsFixed(5)}, '
        '${widget.longitude.toStringAsFixed(5)}';
    await Clipboard.setData(ClipboardData(text: text));
    HapticFeedback.selectionClick();
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      const SnackBar(content: Text('Coordinates copied to clipboard.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final zone = widget.zone;

    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: !mapRenderingSupported
                ? _StaticPanel(
                    latitude: widget.latitude,
                    longitude: widget.longitude,
                    tokens: tokens,
                  )
                : MapLibreMap(
                    // MapLibre takes a style when the map is created, so the
                    // satellite switch rebuilds the map widget.
                    key: ValueKey('case-map-style-$_satellite'),
                    gestureRecognizers: const {
                      Factory<OneSequenceGestureRecognizer>(
                        EagerGestureRecognizer.new,
                      ),
                    },
                    options: MapOptions(
                      style: _satellite
                          ? MapStyle.json(MapStyles.satellite)
                          : MapStyle.url(
                              MapStyles.forBrightness(
                                Theme.of(context).brightness,
                              ),
                            ),
                      initCamera: CameraUpdate.position(
                        center: _point,
                        zoom: 16.5,
                      ),
                      minZoom: 3,
                      maxZoom: 18,
                      movements: const MapMovements(
                        rotate: false,
                        pitch: false,
                      ),
                    ),
                    onMapCreated: _onMapCreated,
                    onStyleLoaded: (_) => _onStyleLoaded(),
                    onError: (error) =>
                        debugPrint('case map error: ${error.message}'),
                    layers: [
                      if (zone != null && zone.polygons.isNotEmpty) ...[
                        PolygonLayer(
                          id: 'case-fullscreen-ward-fill',
                          polygons: _casePolygons(zone),
                          color: const .literal(AppColors.sky),
                          opacity: const .literal(0.16),
                          outlineColor: const .literal(AppColors.primaryDeep),
                        ),
                        PolylineLayer(
                          id: 'case-fullscreen-ward-outline',
                          polylines: _caseOutlines(zone),
                          color: const .literal(AppColors.primaryDeep),
                          width: const .literal(3),
                        ),
                      ],
                    ],
                    children: [
                      WidgetLayer(
                        markers: [
                          Marker(
                            point: _point,
                            size: const Size(64, 64),
                            child: _MapPinDot(
                              color: isDark
                                  ? AppColors.primaryLight
                                  : AppColors.primaryDark,
                              size: 48,
                            ),
                          ),
                        ],
                      ),
                      SourceAttribution(
                        // Clear of the bottom details card and the controls.
                        padding: EdgeInsets.only(
                          right: 10,
                          bottom: bottomInset + 186,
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
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(8, 8, 10, 8),
                  decoration: BoxDecoration(
                    color: tokens.surface.withValues(
                      alpha: isDark ? 0.93 : 0.96,
                    ),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: tokens.border.withValues(alpha: 0.85),
                      width: 1.4,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDark ? 0.36 : 0.12,
                        ),
                        offset: const Offset(0, 6),
                        blurRadius: 18,
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      NsBackButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                height: 1.2,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.3,
                                color: tokens.heading,
                              ),
                            ),
                            if (widget.subtitle != null &&
                                widget.subtitle!.trim().isNotEmpty) ...[
                              const SizedBox(height: 1),
                              Text(
                                widget.subtitle!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.muted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (widget.ward != null) ...[
                        const SizedBox(width: 8),
                        NsChip(
                          label: 'Ward ${widget.ward}',
                          compact: true,
                          tone: NsChipTone.green,
                          icon: Icons.where_to_vote_rounded,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            right: 12,
            bottom: bottomInset + 168,
            child: Column(
              children: [
                _MapControlButton(
                  icon: _satellite
                      ? Icons.satellite_alt_rounded
                      : Icons.satellite_alt_outlined,
                  tooltip: _satellite ? 'Standard map' : 'Satellite map',
                  active: _satellite,
                  onTap: _toggleSatellite,
                ),
                const SizedBox(height: 8),
                _MapControlButton(
                  icon: Icons.add_rounded,
                  tooltip: 'Zoom in',
                  onTap: () => _zoomBy(1),
                ),
                const SizedBox(height: 8),
                _MapControlButton(
                  icon: Icons.remove_rounded,
                  tooltip: 'Zoom out',
                  onTap: () => _zoomBy(-1),
                ),
                const SizedBox(height: 8),
                _MapControlButton(
                  icon: Icons.center_focus_strong_rounded,
                  tooltip: 'Back to the pin',
                  primary: true,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    _recenter();
                  },
                ),
              ],
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 0,
            child: SafeArea(
              top: false,
              minimum: const EdgeInsets.only(bottom: 12),
              child: _buildDetailsCard(tokens, isDark),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailsCard(NsColors tokens, bool isDark) {
    final coordinateText =
        '${widget.latitude.toStringAsFixed(5)}, '
        '${widget.longitude.toStringAsFixed(5)}';
    final address = widget.address?.trim() ?? '';
    final hasAddress = address.isNotEmpty;
    final hasLandmarks = widget.landmarks.isNotEmpty;

    return Container(
      key: const Key('case-map-info'),
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      decoration: BoxDecoration(
        color: tokens.surface.withValues(alpha: isDark ? 0.95 : 0.97),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: tokens.border, width: NsTokens.borderWidth),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.4 : 0.14),
            offset: const Offset(0, 8),
            blurRadius: 22,
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: tokens.mint,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.my_location_rounded,
                  size: 19,
                  color: tokens.accentText,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'EXACT PIN',
                      style: TextStyle(
                        fontSize: 9.2,
                        letterSpacing: 0.8,
                        fontWeight: FontWeight.w900,
                        color: tokens.muted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      coordinateText,
                      key: const Key('case-map-coordinates'),
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.15,
                        fontWeight: FontWeight.w900,
                        color: tokens.heading,
                      ),
                    ),
                  ],
                ),
              ),
              _MapCopyButton(onTap: _copyCoordinates),
            ],
          ),
          if (hasLandmarks || hasAddress) ...[
            const SizedBox(height: 10),
            Divider(height: 1, thickness: 1.2, color: tokens.hairline),
            const SizedBox(height: 10),
          ],
          if (hasLandmarks)
            _MapInfoLine(
              icon: Icons.signpost_rounded,
              text: widget.landmarks.join(' · '),
            ),
          if (hasLandmarks && hasAddress) const SizedBox(height: 6),
          if (hasAddress)
            _MapInfoLine(icon: Icons.place_rounded, text: address),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.layers_rounded, size: 13, color: tokens.muted),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  _satellite
                      ? 'Satellite basemap'
                      : 'Ward boundary drawn on the map',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.muted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MapInfoLine extends StatelessWidget {
  const _MapInfoLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 13, color: tokens.muted),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.35,
              fontWeight: FontWeight.w700,
              color: tokens.ink,
            ),
          ),
        ),
      ],
    );
  }
}

class _MapCopyButton extends StatelessWidget {
  const _MapCopyButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Tooltip(
      message: 'Copy coordinates',
      child: Material(
        color: tokens.mint,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 34,
            height: 34,
            child: Icon(Icons.copy_rounded, size: 16, color: tokens.accentText),
          ),
        ),
      ),
    );
  }
}

class _MapControlButton extends StatelessWidget {
  const _MapControlButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.primary = false,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool primary;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final background = primary
        ? AppColors.primary
        : active
        ? tokens.mint
        : tokens.surface.withValues(alpha: isDark ? 0.92 : 0.96);
    final foreground = primary
        ? AppColors.forest
        : active
        ? tokens.accentText
        : tokens.heading;
    final size = primary ? 50.0 : 42.0;

    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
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
                      : tokens.border.withValues(alpha: 0.8),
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
                child: Icon(icon, size: primary ? 23 : 19, color: foreground),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StaticPanel extends StatelessWidget {
  const _StaticPanel({
    required this.latitude,
    required this.longitude,
    required this.tokens,
  });

  final double latitude;
  final double longitude;
  final NsColors tokens;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: tokens.mint,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.location_on_rounded, size: 34, color: tokens.accentText),
          const SizedBox(height: 4),
          Text(
            '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: tokens.heading,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Live map unavailable on this device',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: tokens.muted,
            ),
          ),
        ],
      ),
    );
  }
}

List<Feature<Polygon>> _casePolygons(WardZone zone) => [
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

List<Feature<LineString>> _caseOutlines(WardZone zone) => [
  for (final polygon in zone.polygons)
    for (final ring in polygon)
      if (ring.length >= 2)
        Feature<LineString>(
          geometry: LineString.from([
            for (final point in ring) Geographic(lon: point[1], lat: point[0]),
          ]),
        ),
];
