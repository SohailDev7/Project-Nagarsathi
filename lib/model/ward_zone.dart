import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../constants/geo_polygon.dart';
import 'municipality.dart';

/// A municipal ward boundary made of one or more polygons.
///
/// Rings are stored as `[lat, lng]` pairs so a document can be read straight
/// into a map without a conversion step. [polygons] holds one entry per
/// polygon; each polygon is a list of rings whose first ring is the outer
/// boundary and any following rings are holes.
class WardZone {
  const WardZone({
    required this.municipality,
    required this.ward,
    required this.polygons,
    this.name = '',
    this.active = true,
    this.version = 1,
    this.updatedAt,
  });

  final Municipality municipality;
  final int ward;

  /// `List<polygon>`; a polygon is `List<ring>` and a ring is `List<[lat,lng]>`.
  final List<List<List<List<double>>>> polygons;

  final String name;
  final bool active;

  /// Boundary revision; bumped every time a municipality is activated.
  final int version;

  final DateTime? updatedAt;

  String get docId => '${municipality.code}_$ward';

  String get label {
    final wardLabel = municipality.wardLabel(ward);
    final trimmed = name.trim();
    // Older uploads stored the ward label itself as the name; avoid showing
    // "KMC · Ward 12 (KMC · Ward 12)".
    if (trimmed.isEmpty || trimmed == wardLabel) return wardLabel;
    return '$trimmed ($wardLabel)';
  }

  List<double> get bbox => bboxOfPolygons(polygons);

  int get ringCount =>
      polygons.fold(0, (total, polygon) => total + polygon.length);

  int get pointCount => polygons.fold(
    0,
    (total, polygon) =>
        total + polygon.fold(0, (points, ring) => points + ring.length),
  );

  /// Approximate area in square kilometres, holes subtracted.
  double get areaSqKm {
    var area = 0.0;
    for (final polygon in polygons) {
      for (var index = 0; index < polygon.length; index++) {
        final ringArea = ringAreaSqKm(polygon[index]);
        area += index == 0 ? ringArea : -ringArea;
      }
    }
    return area.abs();
  }

  bool contains(double lat, double lng) {
    for (final polygon in polygons) {
      if (polygon.isEmpty) continue;
      if (!pointInRing(lat, lng, polygon.first)) continue;
      var inHole = false;
      for (var index = 1; index < polygon.length; index++) {
        if (pointInRing(lat, lng, polygon[index])) {
          inHole = true;
          break;
        }
      }
      if (!inHole) return true;
    }
    return false;
  }

  WardZone copyWith({
    List<List<List<List<double>>>>? polygons,
    String? name,
    bool? active,
    int? version,
    DateTime? updatedAt,
  }) {
    return WardZone(
      municipality: municipality,
      ward: ward,
      polygons: polygons ?? this.polygons,
      name: name ?? this.name,
      active: active ?? this.active,
      version: version ?? this.version,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toJson() => {
    'municipality': municipality.code,
    'ward': ward,
    'name': name,
    // Firestore rejects nested arrays, so encode polygon rings as JSON.
    'polygons': jsonEncode(polygons),
    'bbox': bbox,
    'active': active,
    'version': version,
    'updatedAt': updatedAt == null ? null : Timestamp.fromDate(updatedAt!),
  };

  static WardZone? fromJson(String id, Map<String, dynamic> data) {
    // Documents written before the municipality/ward fields were added still
    // carry both in the document id (`KMC_12`).
    final idParts = id.split('_');
    final municipalityRaw = data['municipality'];
    final municipality = municipalityRaw == null
        ? Municipality.fromValue(idParts.first)
        : Municipality.fromValue(municipalityRaw);
    final wardRaw = data['ward'];
    final ward = wardRaw is num
        ? wardRaw.toInt()
        : idParts.length == 2
        ? int.tryParse(idParts.last)
        : null;
    if (ward == null || !municipality.hasWard(ward)) return null;

    final polygons = <List<List<List<double>>>>[];
    var rawPolygons = data['polygons'];
    if (rawPolygons is String) {
      try {
        rawPolygons = jsonDecode(rawPolygons);
      } catch (_) {
        rawPolygons = null;
      }
    }
    if (rawPolygons is List) {
      for (final polygon in rawPolygons) {
        final rings = _rings(polygon);
        if (rings.isNotEmpty) polygons.add(rings);
      }
    }
    // Tolerate a single polygon stored as a bare ring list.
    if (polygons.isEmpty) {
      final rings = _rings(rawPolygons);
      if (rings.isNotEmpty) polygons.add(rings);
    }
    if (polygons.isEmpty) return null;

    final updatedAt = switch (data['updatedAt']) {
      final Timestamp value => value.toDate(),
      final String value => DateTime.tryParse(value),
      _ => null,
    };
    final version = data['version'];

    return WardZone(
      municipality: municipality,
      ward: ward,
      polygons: polygons,
      name: data['name'] is String ? data['name'] as String : '',
      active: data['active'] != false,
      version: version is num ? version.toInt() : 1,
      updatedAt: updatedAt,
    );
  }

  /// Reads `[[ring…], …]` into rings of `[lat, lng]` pairs, dropping anything
  /// that is not a finite pair.
  static List<List<List<double>>> _rings(Object? raw) {
    final rings = <List<List<double>>>[];
    if (raw is! List) return rings;
    for (final ringRaw in raw) {
      if (ringRaw is! List) continue;
      final ring = <List<double>>[];
      for (final point in ringRaw) {
        if (point is! List || point.length < 2) continue;
        final lat = point[0];
        final lng = point[1];
        if (lat is! num || lng is! num) continue;
        if (!lat.isFinite || !lng.isFinite) continue;
        ring.add([lat.toDouble(), lng.toDouble()]);
      }
      if (ring.length >= 3) rings.add(ring);
    }
    return rings;
  }
}
