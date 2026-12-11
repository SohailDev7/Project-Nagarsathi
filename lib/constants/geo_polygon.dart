import 'dart:math' as math;

/// Ring geometry helpers used to validate uploaded ward boundaries.
///
/// A ring is a list of `[lat, lng]` pairs; a polygon is a list of rings whose
/// first ring is the outer boundary; a zone is a list of polygons.
///
/// The checks are intentionally conservative and cheap enough to run on the
/// super-admin device: gaps are found by sampling a grid over the municipality
/// instead of computing an exact polygon union.

const double _metersPerDegreeLat = 110574;
const double _metersPerDegreeLngAtEquator = 111320;

double _metersPerDegreeLng(double latitude) =>
    _metersPerDegreeLngAtEquator * math.cos(latitude * math.pi / 180).abs();

/// True when [lat]/[lng] falls inside or on the edge of [ring].
///
/// Points on the boundary count as inside: neighbouring wards share an edge,
/// and a point exactly on that edge must not be reported as a coverage gap.
bool pointInRing(double lat, double lng, List<List<double>> ring) {
  if (ring.length < 3) return false;
  if (_pointOnRing(lat, lng, ring)) return true;
  var inside = false;
  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    final yi = ring[i][0];
    final xi = ring[i][1];
    final yj = ring[j][0];
    final xj = ring[j][1];
    final intersects =
        ((yi > lat) != (yj > lat)) &&
        (lng <
            (xj - xi) * (lat - yi) / ((yj - yi) == 0 ? 1e-12 : (yj - yi)) + xi);
    if (intersects) inside = !inside;
  }
  return inside;
}

bool pointInPolygon(double lat, double lng, List<List<List<double>>> polygon) {
  if (polygon.isEmpty) return false;
  if (!pointInRing(lat, lng, polygon.first)) return false;
  for (var index = 1; index < polygon.length; index++) {
    if (pointInRing(lat, lng, polygon[index])) return false;
  }
  return true;
}

/// Signed planar area of a ring, in square degrees (sign encodes winding).
double ringSignedArea(List<List<double>> ring) {
  if (ring.length < 3) return 0;
  var sum = 0.0;
  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    sum += (ring[j][1] * ring[i][0]) - (ring[i][1] * ring[j][0]);
  }
  return sum / 2;
}

/// Approximate area in square kilometres.
double ringAreaSqKm(List<List<double>> ring) {
  if (ring.length < 3) return 0;
  var latSum = 0.0;
  for (final point in ring) {
    latSum += point[0];
  }
  final meanLat = latSum / ring.length;
  final mPerLng = _metersPerDegreeLng(meanLat);
  var sum = 0.0;
  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    final xi = ring[i][1] * mPerLng;
    final yi = ring[i][0] * _metersPerDegreeLat;
    final xj = ring[j][1] * mPerLng;
    final yj = ring[j][0] * _metersPerDegreeLat;
    sum += (xj * yi) - (xi * yj);
  }
  return (sum / 2).abs() / 1000000;
}

/// `[minLat, minLng, maxLat, maxLng]` over every ring of every zone.
List<double> bboxOfPolygons(List<List<List<List<double>>>> polygons) {
  var minLat = double.infinity;
  var minLng = double.infinity;
  var maxLat = -double.infinity;
  var maxLng = -double.infinity;
  for (final polygon in polygons) {
    for (final ring in polygon) {
      for (final point in ring) {
        if (point[0] < minLat) minLat = point[0];
        if (point[0] > maxLat) maxLat = point[0];
        if (point[1] < minLng) minLng = point[1];
        if (point[1] > maxLng) maxLng = point[1];
      }
    }
  }
  if (minLat == double.infinity) return const [0, 0, 0, 0];
  return [minLat, minLng, maxLat, maxLng];
}

bool bboxIntersects(List<double> a, List<double> b) =>
    a[0] <= b[2] && b[0] <= a[2] && a[1] <= b[3] && b[1] <= a[3];

bool bboxContains(List<double> box, double lat, double lng) =>
    lat >= box[0] && lat <= box[2] && lng >= box[1] && lng <= box[3];

/// True when the ring's first and last points are (almost) the same.
bool ringIsClosed(List<List<double>> ring, {double tolerance = 1e-9}) {
  if (ring.length < 4) return false;
  final first = ring.first;
  final last = ring.last;
  return (first[0] - last[0]).abs() <= tolerance &&
      (first[1] - last[1]).abs() <= tolerance;
}

/// Returns the ring with its first point appended when it is not closed.
List<List<double>> closeRing(List<List<double>> ring) {
  if (ring.isEmpty) return ring;
  if (ringIsClosed(ring)) return ring;
  return [
    ...ring,
    [...ring.first],
  ];
}

/// Drops consecutive duplicate points.
List<List<double>> dedupeRing(List<List<double>> ring) {
  final result = <List<double>>[];
  for (final point in ring) {
    if (result.isEmpty) {
      result.add(point);
      continue;
    }
    final previous = result.last;
    if ((previous[0] - point[0]).abs() < 1e-12 &&
        (previous[1] - point[1]).abs() < 1e-12) {
      continue;
    }
    result.add(point);
  }
  return result;
}

int _orientation(
  List<double> a,
  List<double> b,
  List<double> c, {
  double epsilon = 1e-14,
}) {
  final value = (b[1] - a[1]) * (c[0] - a[0]) - (b[0] - a[0]) * (c[1] - a[1]);
  if (value.abs() <= epsilon) return 0;
  return value > 0 ? 1 : -1;
}

/// True when [point] lies on the segment from [a] to [b].
bool _pointOnSegment(
  List<double> a,
  List<double> point,
  List<double> b, {
  double tolerance = 1e-9,
}) {
  final cross =
      (b[0] - a[0]) * (point[1] - a[1]) - (b[1] - a[1]) * (point[0] - a[0]);
  if (cross.abs() > tolerance) return false;
  return point[0] >= math.min(a[0], b[0]) - tolerance &&
      point[0] <= math.max(a[0], b[0]) + tolerance &&
      point[1] >= math.min(a[1], b[1]) - tolerance &&
      point[1] <= math.max(a[1], b[1]) + tolerance;
}

/// True when [lat]/[lng] lies on an edge of [ring].
bool _pointOnRing(double lat, double lng, List<List<double>> ring) {
  if (ring.length < 2) return false;
  final point = [lat, lng];
  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    if (_pointOnSegment(ring[j], point, ring[i])) return true;
  }
  return false;
}

bool segmentsIntersect(
  List<double> a,
  List<double> b,
  List<double> c,
  List<double> d,
) {
  final o1 = _orientation(a, b, c);
  final o2 = _orientation(a, b, d);
  final o3 = _orientation(c, d, a);
  final o4 = _orientation(c, d, b);
  if (o1 != o2 && o3 != o4) return true;
  if (o1 == 0 && _pointOnSegment(a, c, b)) return true;
  if (o2 == 0 && _pointOnSegment(a, d, b)) return true;
  if (o3 == 0 && _pointOnSegment(c, a, d)) return true;
  if (o4 == 0 && _pointOnSegment(c, b, d)) return true;
  return false;
}

/// True only when the two segments cross through each other.
///
/// Unlike [segmentsIntersect], touching or collinear edges do not count. Two
/// wards that share a boundary must not be reported as overlapping.
bool _segmentsCrossProperly(
  List<double> a,
  List<double> b,
  List<double> c,
  List<double> d,
) {
  final o1 = _orientation(a, b, c);
  final o2 = _orientation(a, b, d);
  final o3 = _orientation(c, d, a);
  final o4 = _orientation(c, d, b);
  return o1 != 0 && o2 != 0 && o3 != 0 && o4 != 0 && o1 != o2 && o3 != o4;
}

/// True when two non-adjacent edges of [ring] cross each other.
bool ringSelfIntersects(List<List<double>> ring) {
  final points = closeRing(dedupeRing(ring));
  final count = points.length;
  if (count < 4) return false;
  final edges = count - 1;
  for (var i = 0; i < edges; i++) {
    for (var j = i + 1; j < edges; j++) {
      // Adjacent edges share a vertex by construction.
      if (j == i + 1) continue;
      if (i == 0 && j == edges - 1) continue;
      if (segmentsIntersect(
        points[i],
        points[i + 1],
        points[j],
        points[j + 1],
      )) {
        return true;
      }
    }
  }
  return false;
}

/// Caps a ring at [maxPoints] vertices so an imported boundary with thousands
/// of points stays cheap to test against its neighbours.
List<List<double>> _sample(List<List<double>> ring, {int maxPoints = 320}) {
  final closed = closeRing(dedupeRing(ring));
  if (closed.length <= maxPoints) return closed;
  final step = (closed.length / maxPoints).ceil();
  final sampled = <List<double>>[];
  for (var index = 0; index < closed.length; index += step) {
    sampled.add(closed[index]);
  }
  return closeRing(sampled);
}

bool _pointInPolygonStrict(
  double lat,
  double lng,
  List<List<List<double>>> polygon,
) {
  if (polygon.isEmpty) return false;
  if (!pointInRing(lat, lng, polygon.first)) return false;
  if (_pointOnRing(lat, lng, polygon.first)) return false;
  for (var index = 1; index < polygon.length; index++) {
    if (pointInRing(lat, lng, polygon[index])) return false;
  }
  return true;
}

/// A point that is strictly inside [polygon], or null when none is found.
///
/// The centroid is tried first; a coarse grid over the bounding box covers
/// C-shaped or donut-shaped wards where the centroid falls outside.
List<double>? _interiorPoint(List<List<List<double>>> polygon) {
  if (polygon.isEmpty || polygon.first.isEmpty) return null;
  var latSum = 0.0;
  var lngSum = 0.0;
  for (final point in polygon.first) {
    latSum += point[0];
    lngSum += point[1];
  }
  final count = polygon.first.length;
  final centroid = [latSum / count, lngSum / count];
  if (_pointInPolygonStrict(centroid[0], centroid[1], polygon)) {
    return centroid;
  }

  final box = bboxOfPolygons([polygon]);
  for (var row = 1; row < 6; row++) {
    for (var col = 1; col < 6; col++) {
      final lat = box[0] + (box[2] - box[0]) * row / 6;
      final lng = box[1] + (box[3] - box[1]) * col / 6;
      if (_pointInPolygonStrict(lat, lng, polygon)) return [lat, lng];
    }
  }
  return null;
}

/// A point that lies inside [polygons], suitable for placing a ward label.
///
/// Tries each polygon in turn, using the same centroid-then-grid strategy as
/// the overlap checks so concave or donut-shaped wards still get a label that
/// sits on land rather than in a hole.
List<double>? interiorPointOfPolygons(List<List<List<List<double>>>> polygons) {
  for (final polygon in polygons) {
    final point = _interiorPoint(polygon);
    if (point != null) return point;
  }
  return null;
}

bool _ringsCrossProperly(List<List<double>> a, List<List<double>> b) {
  final pointsA = _sample(a);
  final pointsB = _sample(b);
  for (var i = 0; i + 1 < pointsA.length; i++) {
    for (var j = 0; j + 1 < pointsB.length; j++) {
      if (_segmentsCrossProperly(
        pointsA[i],
        pointsA[i + 1],
        pointsB[j],
        pointsB[j + 1],
      )) {
        return true;
      }
    }
  }
  return false;
}

/// True when the two polygons share interior area.
///
/// Shared edges and touching corners are not an overlap, so a ward and its
/// neighbour validate cleanly even though their boundaries meet.
bool polygonsOverlap(List<List<List<double>>> a, List<List<List<double>>> b) {
  if (a.isEmpty || b.isEmpty) return false;
  if (!bboxIntersects(bboxOfPolygons([a]), bboxOfPolygons([b]))) return false;

  // Identical or fully-contained polygons share no vertex that is strictly
  // inside the other, so compare an interior point as well.
  final interiorA = _interiorPoint(a);
  if (interiorA != null &&
      _pointInPolygonStrict(interiorA[0], interiorA[1], b)) {
    return true;
  }
  final interiorB = _interiorPoint(b);
  if (interiorB != null &&
      _pointInPolygonStrict(interiorB[0], interiorB[1], a)) {
    return true;
  }

  // A vertex of one polygon strictly inside the other means one polygon is
  // (partly) covered by the other.
  for (final point in _sample(a.first)) {
    if (_pointInPolygonStrict(point[0], point[1], b)) return true;
  }
  for (final point in _sample(b.first)) {
    if (_pointInPolygonStrict(point[0], point[1], a)) return true;
  }

  // Crossing edges catch partial overlaps where no vertex is inside.
  return _ringsCrossProperly(a.first, b.first);
}

/// A point not covered by any zone but surrounded by them, i.e. a hole in the
/// municipal coverage. Sampling keeps this bounded even for detailed boundaries.
class GapSample {
  const GapSample(this.lat, this.lng);

  final double lat;
  final double lng;

  String get label => '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
}

List<GapSample> findCoverageGaps(
  List<List<List<List<double>>>> polygons, {
  int resolution = 32,
  int maxGaps = 40,
}) {
  if (polygons.isEmpty) return const [];
  final boxes = [
    for (final polygon in polygons) bboxOfPolygons([polygon]),
  ];
  final overall = <double>[
    double.infinity,
    double.infinity,
    -double.infinity,
    -double.infinity,
  ];
  for (final box in boxes) {
    overall[0] = math.min(overall[0], box[0]);
    overall[1] = math.min(overall[1], box[1]);
    overall[2] = math.max(overall[2], box[2]);
    overall[3] = math.max(overall[3], box[3]);
  }
  final latStep = (overall[2] - overall[0]) / resolution;
  final lngStep = (overall[3] - overall[1]) / resolution;
  if (latStep <= 0 || lngStep <= 0) return const [];

  /// Index of the polygon covering the point, or -1 when it is uncovered.
  int coveredBy(double lat, double lng) {
    for (var index = 0; index < polygons.length; index++) {
      if (!bboxContains(boxes[index], lat, lng)) continue;
      if (pointInPolygon(lat, lng, polygons[index])) return index;
    }
    return -1;
  }

  // Rasterise the coverage once, then look for uncovered samples with two
  // different wards on opposite sides. That catches a strip missed between two
  // wards (and a hole surrounded by several wards), while the open edge of one
  // ward - or a concave bay that belongs to it - has the same ward on both
  // sides and is not reported.
  final gridSize = resolution + 1;
  final grid = List.generate(gridSize, (row) {
    final lat = overall[0] + latStep * row;
    return List.generate(
      gridSize,
      (col) => coveredBy(lat, overall[1] + lngStep * col),
      growable: false,
    );
  }, growable: false);

  int firstCoveredInRow(int row, int start, int end, int step) {
    for (var col = start; step > 0 ? col <= end : col >= end; col += step) {
      if (grid[row][col] >= 0) return grid[row][col];
    }
    return -1;
  }

  int firstCoveredInColumn(int col, int start, int end, int step) {
    for (var row = start; step > 0 ? row <= end : row >= end; row += step) {
      if (grid[row][col] >= 0) return grid[row][col];
    }
    return -1;
  }

  final gaps = <GapSample>[];
  for (var row = 1; row < gridSize - 1; row++) {
    for (var col = 1; col < gridSize - 1; col++) {
      if (grid[row][col] >= 0) continue;
      final left = firstCoveredInRow(row, col - 1, 0, -1);
      final right = firstCoveredInRow(row, col + 1, gridSize - 1, 1);
      var isGap = left >= 0 && right >= 0 && left != right;
      if (!isGap) {
        final above = firstCoveredInColumn(col, row - 1, 0, -1);
        final below = firstCoveredInColumn(col, row + 1, gridSize - 1, 1);
        isGap = above >= 0 && below >= 0 && above != below;
      }
      if (isGap) {
        gaps.add(
          GapSample(overall[0] + latStep * row, overall[1] + lngStep * col),
        );
        if (gaps.length >= maxGaps) return gaps;
      }
    }
  }
  return gaps;
}
