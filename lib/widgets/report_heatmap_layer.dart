import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:maplibre/maplibre.dart';

/// Density-weighted GPU heatmap layer for community civic reports.
///
/// Unlike stacked fixed-radius circles, MapLibre's native heatmap evaluates
/// Gaussian density per pixel:
/// - A single isolated report stays small and lands in the cool-to-amber band.
/// - Only overlapping clusters accumulate enough density to shift into orange
///   and crimson red.
/// - Radius scales smoothly with zoom, stays sharp enough to match the report
///   coordinates, and fades out only once the pins have taken over.
@immutable
class ReportHeatmapLayer extends Layer<Feature<Point>> {
  const ReportHeatmapLayer({
    required List<Feature<Point>> points,
    super.id = 'map-report-heat',
    super.minZoom = 0,
    super.maxZoom = 16.0,
  }) : super(list: points);

  /// Smooth thermal ramp from transparent edge -> cool mist -> warm amber
  /// (single report) -> orange (small group) -> crimson red (dense hotspot).
  static const List<Color> gradientColors = <Color>[
    Color(0x00000000),
    Color(0x4D38BDF8),
    Color(0xB8FBBF24),
    Color(0xD4F97316),
    Color(0xEBEE3B2B),
    Color(0xFFB91C1C),
  ];

  @override
  StyleLayer createStyleLayer({required String id, required String sourceId}) {
    return HeatmapStyleLayer(
      id: id,
      sourceId: sourceId,
      minZoom: minZoom,
      maxZoom: maxZoom,
      // Tight, zoom-adaptive kernel so isolated reports stay compact instead of
      // forming large blobs at city overview zoom. The radius is deliberately
      // smaller than a screen-space cluster so the glow stays centered on the
      // report and the exact pin can sit on top at close zoom.
      radius: Expression.interpolate(
        const Interpolation.linear(),
        Expression.zoom(),
        {
          9: const Literal(6),
          11: const Literal(9),
          13: const Literal(13),
          14.5: const Literal(18),
          16: const Literal(24),
        },
      ),
      // Keep single-point contribution below the orange/red stops so one
      // report never paints red on its own.
      weight: const Literal(0.55),
      intensity: Expression.interpolate(
        const Interpolation.linear(),
        Expression.zoom(),
        {
          9: const Literal(0.72),
          12: const Literal(0.88),
          14.5: const Literal(1.05),
        },
      ),
      color: Expression.interpolate(
        const Interpolation.linear(),
        Expression.heatmapDensity(),
        {
          0.0: Literal(gradientColors[0]),
          0.08: Literal(gradientColors[1]),
          0.20: Literal(gradientColors[2]),
          0.45: Literal(gradientColors[3]),
          0.72: Literal(gradientColors[4]),
          0.95: Literal(gradientColors[5]),
        },
      ),
      // The heat stays under the pins as a soft glow and only disappears once
      // the pins are fully in charge, so zooming into a hotspot never leaves an
      // empty patch where a report was.
      opacity: Expression.interpolate(
        const Interpolation.linear(),
        Expression.zoom(),
        {
          11: const Literal(0.84),
          13.5: const Literal(0.8),
          15: const Literal(0.55),
          maxZoom: const Literal(0.0),
        },
      ),
    );
  }
}
