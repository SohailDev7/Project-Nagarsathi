import 'dart:convert';

import 'package:xml/xml.dart';

import '../models/municipality.dart';
import '../models/ward_zone.dart';
import 'geo_polygon.dart';

/// Outcome of reading an uploaded boundary file.
class ParsedBoundaries {
  const ParsedBoundaries({
    required this.format,
    this.zones = const [],
    this.warnings = const [],
    this.errors = const [],
  });

  /// `geojson` or `kml`.
  final String format;

  final List<WardZone> zones;
  final List<String> warnings;
  final List<String> errors;

  bool get isUsable => zones.isNotEmpty;
}

/// Reads GeoJSON or KML municipal ward boundaries.
///
/// Ward numbers come from feature properties (`ward`, `ward_no`, `wardno`,
/// `ward_number`, …) or, when absent, from the placemark/feature name
/// (`Ward 12`, `वडा १२`). Municipality codes come from properties or the file
/// name; anything unrecognised falls back to the caller's municipality.
abstract final class BoundaryParser {
  static final _wardPattern = RegExp(
    r'(?:ward|वडा)\s*(?:no\.?|number|#|नं\.?|नम्बर)?\s*[-–—:.]?\s*(\d{1,2})(?!\d)',
    caseSensitive: false,
  );

  static final _municipalityWardPattern = RegExp(
    r'^(?:kathmandu|lalitpur|ktm|kmc|lmc)\s*[-–—:.#]?\s*(\d{1,2})(?!\d)',
    caseSensitive: false,
  );

  static final _bareNumberPattern = RegExp(r'^(\d{1,2})$');

  static const _wardPropertyKeys = <String>[
    'ward',
    'wardno',
    'ward_no',
    'ward_n',
    'new_ward_n',
    'ward_number',
    'wardnumber',
    'ward_num',
    'wardnum',
    'ward_id',
    'ward_ref',
  ];

  static const _municipalityPropertyKeys = <String>[
    'municipality',
    'municipality_code',
    'municipalitycode',
    'municipality_name',
    'city',
    'local_level',
    'palika',
  ];

  /// Parses [content]; [fileName] is only used to infer the municipality and
  /// to pick the format when the content is ambiguous.
  static ParsedBoundaries parse(
    String content, {
    String fileName = '',
    Municipality? municipality,
  }) {
    // A UTF-8 BOM breaks both jsonDecode and the XML prolog check.
    final text = content.startsWith('\uFEFF') ? content.substring(1) : content;
    final trimmed = text.trimLeft();
    final extension = _extension(fileName);
    final looksKml =
        extension == 'kml' ||
        trimmed.startsWith('<?xml') ||
        trimmed.startsWith('<kml') ||
        trimmed.startsWith('<KML');
    final inferred =
        municipality ?? _municipalityFromText(fileName) ?? Municipality.kmc;

    if (looksKml) return _parseKml(text, fileName, inferred);
    return _parseGeoJson(text, fileName, inferred);
  }

  static String _extension(String fileName) {
    final dot = fileName.lastIndexOf('.');
    if (dot < 0) return '';
    return fileName.substring(dot + 1).toLowerCase();
  }

  static Municipality? _municipalityFromText(String text) {
    final lower = text.toLowerCase();
    if (lower.contains('lalitpur') || lower.contains('lmc')) {
      return Municipality.lmc;
    }
    if (lower.contains('kathmandu') ||
        lower.contains('ktm') ||
        lower.contains('kmc')) {
      return Municipality.kmc;
    }
    return null;
  }

  static int? _wardFromValue(Object? value) {
    if (value == null) return null;
    if (value is num) {
      final ward = value.toInt();
      return ward > 0 && ward <= 99 ? ward : null;
    }
    final text = _asciiDigits(value.toString().trim());
    final match =
        _wardPattern.firstMatch(text) ??
        _municipalityWardPattern.firstMatch(text) ??
        _bareNumberPattern.firstMatch(text);
    if (match == null) return null;
    final ward = int.tryParse(match.group(1)!);
    if (ward == null || ward < 1 || ward > 99) return null;
    return ward;
  }

  /// Converts Devanagari digits to ASCII so `वडा १२` reads as 12.
  static String _asciiDigits(String input) {
    var output = input;
    for (var index = 0; index < 10; index++) {
      output = output.replaceAll(String.fromCharCode(0x0966 + index), '$index');
    }
    return output;
  }

  static String _normalizedKey(String key) =>
      key.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '');

  static int? _wardFromProperties(Map<String, Object?> properties) {
    for (final entry in properties.entries) {
      if (_wardPropertyKeys.contains(_normalizedKey(entry.key))) {
        final ward = _wardFromValue(entry.value);
        if (ward != null) return ward;
      }
    }
    for (final entry in properties.entries) {
      final key = _normalizedKey(entry.key);
      if (key == 'name' || key == 'title' || key == 'description') {
        final ward = _wardFromValue(entry.value);
        if (ward != null) return ward;
      }
    }
    return null;
  }

  static Municipality? _municipalityFromProperties(
    Map<String, Object?> properties,
  ) {
    for (final entry in properties.entries) {
      if (_municipalityPropertyKeys.contains(_normalizedKey(entry.key))) {
        final found = _municipalityFromText('${entry.value}');
        if (found != null) return found;
      }
    }
    // Ward names often carry the city too ("Kathmandu Ward 12").
    for (final entry in properties.entries) {
      final key = _normalizedKey(entry.key);
      if (key == 'name' || key == 'title') {
        final found = _municipalityFromText('${entry.value}');
        if (found != null) return found;
      }
    }
    return null;
  }

  // ── GeoJSON ───────────────────────────────────────────────────────────────

  static ParsedBoundaries _parseGeoJson(
    String content,
    String fileName,
    Municipality fallback,
  ) {
    final errors = <String>[];
    final warnings = <String>[];
    final zones = <(Municipality, int), List<List<List<List<double>>>>>{};

    Object? decoded;
    try {
      decoded = jsonDecode(content);
    } catch (error) {
      return ParsedBoundaries(
        format: 'geojson',
        errors: ['The file is not valid JSON: $error'],
      );
    }
    if (decoded is! Map) {
      return const ParsedBoundaries(
        format: 'geojson',
        errors: ['The GeoJSON root must be an object.'],
      );
    }

    final features = <Object?>[];
    final type = '${decoded['type']}';
    if (type == 'FeatureCollection') {
      final raw = decoded['features'];
      if (raw is List) features.addAll(raw);
    } else if (type == 'Feature') {
      features.add(decoded);
    } else if (decoded['geometry'] != null) {
      features.add({'type': 'Feature', 'properties': {}, ...decoded});
    } else if (decoded['coordinates'] != null ||
        decoded['geometries'] != null) {
      // A bare geometry object. It has no standard properties, but ward and
      // municipality keys on the object itself are still honoured.
      final rootProperties = decoded['properties'];
      features.add({
        'type': 'Feature',
        'properties': <String, Object?>{
          if (rootProperties is Map)
            for (final entry in rootProperties.entries)
              '${entry.key}': entry.value,
          if (decoded['ward'] != null) 'ward': decoded['ward'],
          if (decoded['name'] != null) 'name': decoded['name'],
        },
        'geometry': decoded,
      });
    } else {
      return const ParsedBoundaries(
        format: 'geojson',
        errors: [
          'Expected a FeatureCollection, a Feature, or a geometry object.',
        ],
      );
    }
    if (features.isEmpty) {
      return const ParsedBoundaries(
        format: 'geojson',
        errors: ['The FeatureCollection has no features.'],
      );
    }

    for (var index = 0; index < features.length; index++) {
      final feature = features[index];
      if (feature is! Map) {
        warnings.add('Feature ${index + 1} is not an object and was skipped.');
        continue;
      }
      final propertiesRaw = feature['properties'];
      final properties = <String, Object?>{
        if (propertiesRaw is Map)
          for (final entry in propertiesRaw.entries)
            '${entry.key}': entry.value,
      };
      final municipality = _municipalityFromProperties(properties) ?? fallback;
      final ward =
          _wardFromProperties(properties) ??
          _wardFromValue(properties['name']) ??
          _wardFromValue(properties['title']);
      if (ward == null) {
        warnings.add(
          'Feature ${index + 1} has no ward number in its properties and was '
          'skipped.',
        );
        continue;
      }
      if (!municipality.hasWard(ward)) {
        warnings.add(
          'Ward $ward is outside ${municipality.code} '
          '(1-${municipality.wardCount}) and was skipped.',
        );
        continue;
      }

      final polygons = _geoJsonPolygons(feature['geometry'], warnings, ward);
      if (polygons.isEmpty) {
        warnings.add('Ward $ward has no usable polygon geometry.');
        continue;
      }
      zones.putIfAbsent((municipality, ward), () => []).addAll(polygons);
    }

    if (zones.isEmpty) {
      errors.add(
        'No ward polygons were found. Add a "ward" property to each feature '
        'or "Ward N" to each feature name.',
      );
    }

    return ParsedBoundaries(
      format: 'geojson',
      zones: [
        for (final entry in zones.entries)
          WardZone(
            municipality: entry.key.$1,
            ward: entry.key.$2,
            polygons: entry.value,
            name: entry.key.$1.wardLabel(entry.key.$2),
          ),
      ],
      warnings: warnings,
      errors: errors,
    );
  }

  static List<List<List<List<double>>>> _geoJsonPolygons(
    Object? geometry,
    List<String> warnings,
    int ward,
  ) {
    if (geometry is! Map) return const [];
    final type = '${geometry['type']}';
    final coordinates = geometry['coordinates'];
    final polygons = <List<List<List<double>>>>[];

    switch (type) {
      case 'Polygon':
        final rings = _polygonRings(coordinates, warnings, ward);
        if (rings.isNotEmpty) return [rings];
        return const [];
      case 'MultiPolygon':
        if (coordinates is List) {
          for (final polygon in coordinates) {
            final rings = _polygonRings(polygon, warnings, ward);
            if (rings.isNotEmpty) polygons.add(rings);
          }
        }
        return polygons;
      case 'GeometryCollection':
        final geometries = geometry['geometries'];
        if (geometries is List) {
          for (final child in geometries) {
            polygons.addAll(_geoJsonPolygons(child, warnings, ward));
          }
        }
        return polygons;
      default:
        warnings.add('Ward $ward uses an unsupported geometry "$type".');
        return const [];
    }
  }

  static List<List<List<double>>> _polygonRings(
    Object? coordinates,
    List<String> warnings,
    int ward,
  ) {
    if (coordinates is! List) return const [];
    final rings = <List<List<double>>>[];
    for (var index = 0; index < coordinates.length; index++) {
      final ring = _ringFromCoordinates(coordinates[index], lngFirst: true);
      final closed = closeRing(ring);
      if (closed.length < 4) continue;
      rings.add(closed);
    }
    if (rings.isEmpty) {
      warnings.add('Ward $ward has a polygon with too few points.');
    }
    return rings;
  }

  /// GeoJSON stores `[lng, lat]`; our rings store `[lat, lng]`.
  static List<List<double>> _ringFromCoordinates(
    Object? raw, {
    required bool lngFirst,
  }) {
    if (raw is! List) return const [];
    final ring = <List<double>>[];
    for (final point in raw) {
      if (point is! List || point.length < 2) continue;
      final first = point[0];
      final second = point[1];
      if (first is! num || second is! num) continue;
      final lat = lngFirst ? second.toDouble() : first.toDouble();
      final lng = lngFirst ? first.toDouble() : second.toDouble();
      if (!lat.isFinite || !lng.isFinite) continue;
      if (lat.abs() > 90 || lng.abs() > 180) continue;
      ring.add([lat, lng]);
    }
    return dedupeRing(ring);
  }

  // ── KML ───────────────────────────────────────────────────────────────────

  /// Reads `ExtendedData` items (`<Data>` and `<SimpleData>`) as properties.
  static Map<String, Object?> _kmlProperties(XmlElement placemark) {
    final properties = <String, Object?>{};
    for (final data in placemark.findAllElements('Data')) {
      final key = data.getAttribute('name')?.trim();
      if (key == null || key.isEmpty) continue;
      final value =
          data.findElements('value').firstOrNull?.innerText ?? data.innerText;
      properties[key] = value.trim();
    }
    for (final data in placemark.findAllElements('SimpleData')) {
      final key = data.getAttribute('name')?.trim();
      if (key == null || key.isEmpty) continue;
      properties[key] = data.innerText.trim();
    }
    return properties;
  }

  static ParsedBoundaries _parseKml(
    String content,
    String fileName,
    Municipality fallback,
  ) {
    final errors = <String>[];
    final warnings = <String>[];
    final zones = <(Municipality, int), List<List<List<List<double>>>>>{};

    XmlDocument document;
    try {
      document = XmlDocument.parse(content);
    } catch (error) {
      return ParsedBoundaries(
        format: 'kml',
        errors: ['The KML file is not valid XML: $error'],
      );
    }

    final placemarks = document.findAllElements('Placemark').toList();
    if (placemarks.isEmpty) {
      return const ParsedBoundaries(
        format: 'kml',
        errors: ['No Placemarks were found in the KML file.'],
      );
    }

    for (var index = 0; index < placemarks.length; index++) {
      final placemark = placemarks[index];
      final nameElement = placemark.findElements('name').firstOrNull;
      final name = nameElement?.innerText.trim() ?? '';
      final description =
          placemark.findElements('description').firstOrNull?.innerText ?? '';
      final properties = <String, Object?>{
        ..._kmlProperties(placemark),
        'name': name,
        if (description.trim().isNotEmpty) 'description': description,
      };
      final municipality =
          _municipalityFromProperties(properties) ??
          _municipalityFromText(name) ??
          _municipalityFromText(description) ??
          fallback;
      final ward =
          _wardFromProperties(properties) ??
          _wardFromValue(name) ??
          _wardFromValue(description);
      if (ward == null) {
        warnings.add(
          'Placemark ${index + 1} ("$name") has no ward number in its name and '
          'was skipped.',
        );
        continue;
      }
      if (!municipality.hasWard(ward)) {
        warnings.add(
          'Ward $ward is outside ${municipality.code} '
          '(1-${municipality.wardCount}) and was skipped.',
        );
        continue;
      }

      final polygons = <List<List<List<double>>>>[];
      // A Placemark may hold several Polygon elements (MultiGeometry).
      for (final polygon in placemark.findAllElements('Polygon')) {
        final rings = <List<List<double>>>[];
        final outer = polygon
            .findAllElements('outerBoundaryIs')
            .expand((element) => element.findAllElements('LinearRing'))
            .firstOrNull;
        if (outer != null) {
          final ring = _kmlRing(outer);
          if (ring.length >= 4) rings.add(ring);
        }
        for (final inner
            in polygon
                .findAllElements('innerBoundaryIs')
                .expand((element) => element.findAllElements('LinearRing'))) {
          final ring = _kmlRing(inner);
          if (ring.length >= 4) rings.add(ring);
        }
        if (rings.isNotEmpty) polygons.add(rings);
      }
      if (polygons.isEmpty) {
        warnings.add('Ward $ward has no usable polygon in its Placemark.');
        continue;
      }
      zones.putIfAbsent((municipality, ward), () => []).addAll(polygons);
    }

    if (zones.isEmpty) {
      errors.add(
        'No ward polygons were found. Name each Placemark like "Ward 12".',
      );
    }

    return ParsedBoundaries(
      format: 'kml',
      zones: [
        for (final entry in zones.entries)
          WardZone(
            municipality: entry.key.$1,
            ward: entry.key.$2,
            polygons: entry.value,
            name: entry.key.$1.wardLabel(entry.key.$2),
          ),
      ],
      warnings: warnings,
      errors: errors,
    );
  }

  /// KML coordinates are `lng,lat[,alt]` tuples separated by whitespace.
  static List<List<double>> _kmlRing(XmlElement linearRing) {
    final coordinates = linearRing
        .findAllElements('coordinates')
        .map((element) => element.innerText)
        .join(' ');
    final ring = <List<double>>[];
    for (final tuple in coordinates.split(RegExp(r'\s+'))) {
      if (tuple.trim().isEmpty) continue;
      final parts = tuple.split(',');
      if (parts.length < 2) continue;
      final lng = double.tryParse(parts[0].trim());
      final lat = double.tryParse(parts[1].trim());
      if (lat == null || lng == null) continue;
      if (!lat.isFinite || !lng.isFinite) continue;
      if (lat.abs() > 90 || lng.abs() > 180) continue;
      ring.add([lat, lng]);
    }
    return closeRing(dedupeRing(ring));
  }
}
