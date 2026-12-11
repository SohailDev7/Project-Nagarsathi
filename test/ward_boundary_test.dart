import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:projectnagarsathi/model/municipality.dart';
import 'package:projectnagarsathi/model/ward_zone.dart';
import 'package:projectnagarsathi/repo/ward_zone_service.dart';
import 'package:projectnagarsathi/constants/boundary_parser.dart';
import 'package:projectnagarsathi/constants/geo_polygon.dart';

Map<String, Object?> feature(
  int? ward, {
  String? name,
  String municipality = 'Kathmandu',
  List<List<List<double>>>? rings,
}) => {
  'type': 'Feature',
  'properties': {'ward': ward, 'name': name, 'municipality': municipality},
  'geometry': {
    'type': 'Polygon',
    'coordinates':
        rings ??
        [
          [
            [85.30, 27.70],
            [85.31, 27.70],
            [85.31, 27.71],
            [85.30, 27.71],
            [85.30, 27.70],
          ],
        ],
  },
};

String collection(List<Map<String, Object?>> features) =>
    jsonEncode({'type': 'FeatureCollection', 'features': features});

void main() {
  test('parses a geojson ward', () {
    final parsed = BoundaryParser.parse(collection([feature(1)]));
    expect(parsed.errors, isEmpty);
    expect(parsed.zones, hasLength(1));
    expect(parsed.zones.single.ward, 1);
    expect(parsed.zones.single.pointCount, 5);
  });

  test('parses ward from names', () {
    final parsed = BoundaryParser.parse(
      collection([
        feature(null, name: 'Ward 12'),
        feature(null, name: 'वडा १३'),
        feature(null, name: 'Kathmandu Ward No. 14'),
        feature(null, name: 'Kathmandu-08'),
        feature(null, name: 'Lalitpur-21', municipality: 'LMC'),
      ]),
    );
    expect(parsed.errors, isEmpty, reason: parsed.errors.join('; '));
    expect(parsed.zones.map((z) => z.ward), [12, 13, 14, 8, 21]);
  });

  test('parses municipality from feature properties', () {
    final parsed = BoundaryParser.parse(
      collection([feature(3, municipality: 'Lalitpur Metropolitan City')]),
    );
    expect(parsed.errors, isEmpty, reason: parsed.errors.join('; '));
    expect(parsed.zones.single.municipality, Municipality.lmc);
  });

  test('parses a KML ward', () {
    const kml = '''
<?xml version="1.0" encoding="UTF-8"?>
<kml><Document><Placemark>
<name>Kathmandu Ward 7</name>
<Polygon><outerBoundaryIs><LinearRing><coordinates>
85.30,27.70,0 85.31,27.70,0 85.31,27.71,0 85.30,27.71,0 85.30,27.70,0
</coordinates></LinearRing></outerBoundaryIs></Polygon>
</Placemark></Document></kml>
''';
    final parsed = BoundaryParser.parse(kml, fileName: 'wards.kml');
    expect(parsed.errors, isEmpty, reason: parsed.errors.join('; '));
    expect(parsed.zones.single.ward, 7);
    expect(parsed.zones.single.contains(27.705, 85.305), isTrue);
  });

  test('round trips a ward zone', () {
    final parsed = BoundaryParser.parse(collection([feature(1)]));
    final zone = parsed.zones.single;
    final serialized = zone.toJson();
    expect(serialized['polygons'], isA<String>());
    final fromToJson = WardZone.fromJson(
      zone.docId,
      Map<String, dynamic>.from(serialized),
    );
    expect(fromToJson, isNotNull);
    expect(fromToJson!.contains(27.705, 85.305), isTrue);

    final restored = WardZone.fromJson(
      zone.docId,
      jsonDecode(
        jsonEncode({
          'municipality': 'KMC',
          'ward': 1,
          'polygons': zone.polygons,
          'bbox': zone.bbox,
          'active': true,
          'version': 2,
        }),
      ) as Map<String, dynamic>,
    );
    expect(restored, isNotNull);
    expect(restored!.contains(27.705, 85.305), isTrue);
    expect(restored.areaSqKm, closeTo(zone.areaSqKm, 1e-9));
  });

  test('validates adjacent wards without false gaps or overlaps', () async {
    final parsed = BoundaryParser.parse(
      collection([
        feature(
          1,
          rings: [
            [
              [85.30, 27.70],
              [85.31, 27.70],
              [85.31, 27.71],
              [85.30, 27.71],
              [85.30, 27.70],
            ],
          ],
        ),
        feature(
          2,
          rings: [
            [
              [85.31, 27.70],
              [85.32, 27.70],
              [85.32, 27.71],
              [85.31, 27.71],
              [85.31, 27.70],
            ],
          ],
        ),
      ]),
    );
    expect(parsed.errors, isEmpty, reason: parsed.errors.join('; '));
    final validation = await WardZoneService().validate(
      municipality: Municipality.kmc,
      zones: parsed.zones,
    );
    expect(validation.blockers.map((issue) => issue.message), isEmpty);
  });

  test('detects a gap between disjoint wards', () {
    final gaps = findCoverageGaps([
      [
        [
          [27.70, 85.30],
          [27.71, 85.30],
          [27.71, 85.31],
          [27.70, 85.31],
          [27.70, 85.30],
        ],
      ],
      [
        [
          [27.70, 85.33],
          [27.71, 85.33],
          [27.71, 85.34],
          [27.70, 85.34],
          [27.70, 85.33],
        ],
      ],
    ]);
    // The gap is only 0.02 degrees wide, so the coarse grid may miss it.
    expect(gaps, isNotEmpty);
  });

  test('a concave ward is not reported as a coverage gap', () {
    final uShape = [
      [
        [27.700, 85.300],
        [27.700, 85.320],
        [27.702, 85.320],
        [27.702, 85.318],
        [27.710, 85.318],
        [27.710, 85.302],
        [27.702, 85.302],
        [27.702, 85.300],
        [27.700, 85.300],
      ],
    ];
    expect(findCoverageGaps([uShape]), isEmpty);
  });

  test('self intersection is detected', () {
    final ring = [
      [27.70, 85.30],
      [27.71, 85.31],
      [27.71, 85.30],
      [27.70, 85.31],
      [27.70, 85.30],
    ];
    expect(ringSelfIntersects(ring), isTrue);
  });

  test('parses a bare geometry object', () {
    final parsed = BoundaryParser.parse(
      jsonEncode({
        'type': 'Polygon',
        'ward': 5,
        'name': 'Ward 5',
        'coordinates': [
          [
            [85.30, 27.70],
            [85.31, 27.70],
            [85.31, 27.71],
            [85.30, 27.71],
            [85.30, 27.70],
          ],
        ],
      }),
    );
    expect(parsed.errors, isEmpty, reason: parsed.errors.join('; '));
    expect(parsed.zones.single.ward, 5);
  });

  test('reads a Devanagari ward with a number word', () {
    final parsed = BoundaryParser.parse(
      collection([feature(null, name: 'वडा नं. १२')]),
    );
    expect(parsed.errors, isEmpty, reason: parsed.errors.join('; '));
    expect(parsed.zones.single.ward, 12);
  });

  test('keeps same-numbered wards from different municipalities', () {
    final parsed = BoundaryParser.parse(
      collection([
        feature(3, municipality: 'Kathmandu'),
        feature(3, municipality: 'Lalitpur'),
      ]),
    );
    expect(parsed.errors, isEmpty, reason: parsed.errors.join('; '));
    expect(parsed.zones, hasLength(2));
    expect(
      parsed.zones.map((zone) => zone.municipality),
      containsAll([Municipality.kmc, Municipality.lmc]),
    );
  });

  test('identical polygons overlap', () {
    final polygon = [
      [
        [27.70, 85.30],
        [27.71, 85.30],
        [27.71, 85.31],
        [27.70, 85.31],
        [27.70, 85.30],
      ],
    ];
    expect(polygonsOverlap(polygon, polygon), isTrue);
  });

  test('adjacent polygons do not overlap', () {
    final left = [
      [
        [27.70, 85.30],
        [27.71, 85.30],
        [27.71, 85.31],
        [27.70, 85.31],
        [27.70, 85.30],
      ],
    ];
    final right = [
      [
        [27.70, 85.31],
        [27.71, 85.31],
        [27.71, 85.32],
        [27.70, 85.32],
        [27.70, 85.31],
      ],
    ];
    expect(polygonsOverlap(left, right), isFalse);
  });

  test('a gap between wards warns without blocking activation', () async {
    final parsed = BoundaryParser.parse(
      collection([
        feature(
          1,
          rings: [
            [
              [85.30, 27.70],
              [85.31, 27.70],
              [85.31, 27.71],
              [85.30, 27.71],
              [85.30, 27.70],
            ],
          ],
        ),
        feature(
          2,
          rings: [
            [
              [85.33, 27.70],
              [85.34, 27.70],
              [85.34, 27.71],
              [85.33, 27.71],
              [85.33, 27.70],
            ],
          ],
        ),
      ]),
    );
    final validation = await WardZoneService().validate(
      municipality: Municipality.kmc,
      zones: parsed.zones,
    );
    expect(validation.canActivate, isTrue);
    expect(
      validation.warnings.map((issue) => issue.message),
      contains(contains('gap')),
    );
  });

  test('rejects a ward from another municipality', () async {
    final parsed = BoundaryParser.parse(
      collection([feature(3, municipality: 'Lalitpur')]),
    );
    final validation = await WardZoneService().validate(
      municipality: Municipality.kmc,
      zones: parsed.zones,
    );
    expect(
      validation.blockers.map((issue) => issue.message),
      contains(contains('belongs to LMC')),
    );
  });

  test('does not repeat the ward label in the display name', () {
    final parsed = BoundaryParser.parse(collection([feature(4)]));
    expect(parsed.zones.single.name, 'KMC · Ward 4');
    expect(parsed.zones.single.label, 'KMC · Ward 4');
  });

  test('ignores a UTF-8 BOM', () {
    final parsed = BoundaryParser.parse('\uFEFF${collection([feature(1)])}');
    expect(parsed.errors, isEmpty, reason: parsed.errors.join('; '));
    expect(parsed.zones.single.ward, 1);
  });

  test('reads ward and municipality from KML ExtendedData', () {
    const kml = '''
<?xml version="1.0" encoding="UTF-8"?>
<kml><Document><Placemark>
<name>Boundary A</name>
<ExtendedData>
  <Data name="ward_no"><value>8</value></Data>
  <Data name="municipality"><value>Lalitpur</value></Data>
</ExtendedData>
<Polygon><outerBoundaryIs><LinearRing><coordinates>
85.30,27.70,0 85.31,27.70,0 85.31,27.71,0 85.30,27.71,0 85.30,27.70,0
</coordinates></LinearRing></outerBoundaryIs></Polygon>
</Placemark></Document></kml>
''';
    final parsed = BoundaryParser.parse(kml, fileName: 'wards.kml');
    expect(parsed.errors, isEmpty, reason: parsed.errors.join('; '));
    expect(parsed.zones.single.ward, 8);
    expect(parsed.zones.single.municipality, Municipality.lmc);
  });

  test('reads the ward from the document id when the field is missing', () {
    final parsed = BoundaryParser.parse(collection([feature(6)]));
    final zone = WardZone.fromJson(
      'LMC_6',
      jsonDecode(jsonEncode({'polygons': parsed.zones.single.polygons}))
          as Map<String, dynamic>,
    );
    expect(zone, isNotNull);
    expect(zone!.municipality, Municipality.lmc);
    expect(zone.ward, 6);
  });

  test(
    'a full grid of adjacent wards validates without false alarms',
    () async {
      final zones = <WardZone>[];
      for (var row = 0; row < 4; row++) {
        for (var col = 0; col < 8; col++) {
          final west = 85.30 + col * 0.005;
          final south = 27.70 + row * 0.005;
          final east = west + 0.005;
          final north = south + 0.005;
          zones.add(
            WardZone(
              municipality: Municipality.kmc,
              ward: row * 8 + col + 1,
              polygons: [
                [
                  [
                    [south, west],
                    [south, east],
                    [north, east],
                    [north, west],
                    [south, west],
                  ],
                ],
              ],
            ),
          );
        }
      }
      final validation = await WardZoneService().validate(
        municipality: Municipality.kmc,
        zones: zones,
      );
      expect(validation.blockers.map((issue) => issue.message), isEmpty);
    },
  );
}
