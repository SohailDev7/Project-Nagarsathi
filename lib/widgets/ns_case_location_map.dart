import 'package:maplibre/maplibre.dart';
import 'package:material_ui/material_ui.dart';

import '../models/ward_zone.dart';
import '../theme/app_theme.dart';
import '../utils/map_styles.dart';
import '../utils/map_support.dart';

/// Pinpoint map for one report (US-25).
///
/// Draws the ward boundary the report belongs to, a pin on the exact spot the
/// citizen picked, and lets the officer pan and zoom around it. Widget tests run
/// without a MapLibre platform implementation, so they get a static panel with
/// the same coordinates instead of an exception.
class NsCaseLocationMap extends StatelessWidget {
  const NsCaseLocationMap({
    super.key,
    required this.latitude,
    required this.longitude,
    this.zone,
    this.height = 210,
  });

  final double latitude;
  final double longitude;

  /// Boundary of the ward the report was routed to, when it could be loaded.
  final WardZone? zone;

  final double height;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final point = Geographic(lon: longitude, lat: latitude);

    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        key: const Key('case-map'),
        height: height,
        child: !mapRenderingSupported
            ? _StaticPanel(
                latitude: latitude,
                longitude: longitude,
                tokens: tokens,
              )
            : MapLibreMap(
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
                      polygons: _polygons(zone!),
                      color: const .literal(AppColors.sky),
                      opacity: const .literal(0.14),
                      outlineColor: const .literal(AppColors.primaryDeep),
                    ),
                    PolylineLayer(
                      id: 'case-ward-outline',
                      polylines: _outlines(zone!),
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
                        size: const Size(44, 44),
                        child: _Pin(
                          color: isDark
                              ? AppColors.primaryLight
                              : AppColors.primaryDark,
                        ),
                      ),
                    ],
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
      ),
    );
  }

  static List<Feature<Polygon>> _polygons(WardZone zone) => [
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
}

class _Pin extends StatelessWidget {
  const _Pin({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Icon(Icons.location_on_rounded, size: 42, color: color),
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
