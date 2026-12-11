import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../model/citizen_location.dart';
import '../constants/ward_lookup.dart';
import 'ward_zone_service.dart';

/// One place the landmark search found.
typedef MapSearchResult = ({String label, double latitude, double longitude});

/// Thrown when the ward cannot be detected. The message is citizen-friendly.
class LocationFailure implements Exception {
  const LocationFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Asks for the device location once, then works out which municipality and
/// ward it falls in.
///
/// Activated ward boundaries are the authority: a fix inside a published
/// polygon gives both the municipality and the ward exactly, without trusting
/// the device geocoder (which rarely reports a Nepali ward). The geocoder is
/// only a fallback for a point outside every published boundary.
class LocationService {
  const LocationService({this.wardZones});

  /// Overridable for tests; defaults to the shared Firestore-backed service.
  final WardZoneService? wardZones;

  WardZoneService get _zones => wardZones ?? WardZoneService.instance;

  /// How many places the landmark search offers at most.
  static const _maxSearchResults = 4;

  /// Reverse geocoding is a network-heavy plugin call for a value that never
  /// changes for a given spot, so results are kept per ~11 m square for a month.
  static const _geocodeTtlMs = 30 * 24 * 60 * 60 * 1000;
  static final Map<String, ({String? label, int? ward, String? municipality})>
  _describeCache = {};
  static final Map<String, String?> _labelCache = {};
  static final Map<String, List<String>> _landmarkCache = {};

  static final RegExp _plusCodePattern = RegExp(
    r'^[23456789CFGHJMPQRVWX]{4,8}\+[23456789CFGHJMPQRVWX]{2,3}$',
    caseSensitive: false,
  );
  static final RegExp _postalCodePattern = RegExp(r'\b\d{5}\b');
  static const _overpassEndpoint = 'https://overpass-api.de/api/interpreter';

  static String _geocodeKey(double latitude, double longitude) =>
      '${latitude.toStringAsFixed(4)},${longitude.toStringAsFixed(4)}';

  static Future<String?> _readGeocode(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('geocode_$key');
      if (raw == null) return null;
      final cached = jsonDecode(raw);
      if (cached is! Map) return null;
      if (DateTime.now().millisecondsSinceEpoch -
              (cached['at'] as num? ?? 0).toInt() >
          _geocodeTtlMs) {
        return null;
      }
      return jsonEncode(cached['value']);
    } catch (_) {
      return null;
    }
  }

  static void _writeGeocode(String key, Object? value) {
    unawaited(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          'geocode_$key',
          jsonEncode({
            'at': DateTime.now().millisecondsSinceEpoch,
            'value': value,
          }),
        );
      } catch (_) {
        // Best-effort disk cache; the memory copy still serves this session.
      }
    }());
  }

  /// Looks places and landmarks up by name, the way a maps app does, so the
  /// citizen can find a spot without dragging the map across the city.
  ///
  /// Never throws: no match or no geocoder both come back as an empty list.
  Future<List<MapSearchResult>> search(String query) async {
    final text = query.trim();
    if (text.isEmpty) return const <MapSearchResult>[];

    List<Location> matches;
    try {
      matches = await Geocoding().locationFromAddress(text);
    } catch (_) {
      return const <MapSearchResult>[];
    }

    // The geocoder returns bare coordinates, so each match is named by its own
    // address. Duplicates are dropped: one street can match twice.
    final candidates = <Location>[];
    final seen = <String>{};
    for (final match in matches) {
      if (candidates.length >= _maxSearchResults) break;
      final key =
          '${match.latitude.toStringAsFixed(4)},'
          '${match.longitude.toStringAsFixed(4)}';
      if (seen.add(key)) candidates.add(match);
    }

    final labels = await Future.wait([
      for (final match in candidates)
        _labelFor(match.latitude, match.longitude),
    ]);

    return [
      for (var index = 0; index < candidates.length; index++)
        (
          label: labels[index] ?? text,
          latitude: candidates[index].latitude,
          longitude: candidates[index].longitude,
        ),
    ];
  }

  Future<String?> _labelFor(double latitude, double longitude) async {
    final key = _geocodeKey(latitude, longitude);
    if (_labelCache.containsKey(key)) return _labelCache[key];
    final stored = await _readGeocode('label_v2_$key');
    if (stored != null) {
      final value = jsonDecode(stored);
      final label = value is String ? value : null;
      _labelCache[key] = label;
      return label;
    }
    try {
      final marks = await Geocoding().placemarkFromCoordinates(
        latitude,
        longitude,
      );
      if (marks.isEmpty) return null;
      final label = addressLabelFromPlacemark(marks.first);
      _labelCache[key] = label;
      _writeGeocode('label_v2_$key', label);
      return label;
    } catch (_) {
      return null;
    }
  }

  /// Returns the detected ward, or `null` when the citizen dismisses the
  /// system permission prompt.
  Future<CitizenLocation?> detect() async {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied) return null;
    if (permission == LocationPermission.deniedForever) {
      throw const LocationFailure(
        'Location is blocked. Allow it in system settings to find your ward.',
      );
    }

    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocationFailure('Turn on location so we can find your ward.');
    }

    final position = await _position();
    if (position == null) {
      throw const LocationFailure(
        "We couldn't get a location fix. Move somewhere open and try again.",
      );
    }

    final boundary = await _wardFromBoundaries(position);
    if (boundary != null) return boundary;

    final placemarks = await _placemarks(position);
    if (placemarks.isEmpty) {
      throw const LocationFailure(
        "We couldn't read the address for this spot. Please try again.",
      );
    }

    final mark = placemarks.first;
    final ward =
        WardLookup.wardFrom([
          mark.subLocality,
          mark.locality,
          mark.subAdministrativeArea,
          mark.name,
          mark.street,
          mark.thoroughfare,
          mark.administrativeArea,
        ]) ??
        WardLookup.wardNumber(mark.subLocality);
    if (ward == null) {
      throw const LocationFailure(
        "We couldn't read your ward here. Try again from your home lane.",
      );
    }

    final municipality = WardLookup.municipalityFrom([
      mark.subAdministrativeArea,
      mark.locality,
      mark.subLocality,
      mark.administrativeArea,
    ]);
    if (municipality == null) {
      throw const LocationFailure(
        "We couldn't read your municipality here. Please try again.",
      );
    }

    return CitizenLocation(
      latitude: position.latitude,
      longitude: position.longitude,
      municipality: municipality,
      ward: ward,
    );
  }

  /// The ward whose activated boundary contains [position], if any. Returns
  /// `null` while no boundaries are published or when the fix is outside them,
  /// so detection can fall back to the geocoder.
  Future<CitizenLocation?> _wardFromBoundaries(Position position) async {
    try {
      final zone = await _zones.resolve(
        latitude: position.latitude,
        longitude: position.longitude,
      );
      if (zone == null) return null;
      return CitizenLocation(
        latitude: position.latitude,
        longitude: position.longitude,
        municipality: zone.municipality.name,
        ward: zone.ward,
      );
    } catch (_) {
      return null;
    }
  }

  /// Where the device is right now, or `null` when permission is missing, the
  /// service is off, or no fix arrives. Used by the report map, which lets the
  /// citizen drop a pin instead of failing on a missing fix.
  Future<({double latitude, double longitude})?> currentFix() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }
      if (!await Geolocator.isLocationServiceEnabled()) return null;

      final position = await _position();
      if (position == null) return null;
      return (latitude: position.latitude, longitude: position.longitude);
    } catch (_) {
      return null;
    }
  }

  /// Reads a readable address for a dropped pin, so the report and the review
  /// step can show a place instead of only coordinates.
  ///
  /// Never throws: a device without a geocoder (or with no connection) still
  /// gets the coordinates.
  Future<({String? label, int? ward, String? municipality})> describe(
    double latitude,
    double longitude,
  ) async {
    final key = _geocodeKey(latitude, longitude);
    final hit = _describeCache[key];
    if (hit != null) return hit;
    final stored = await _readGeocode('describe_v2_$key');
    if (stored != null) {
      try {
        final decoded = jsonDecode(stored);
        if (decoded is Map) {
          final result = (
            label: decoded['label'] as String?,
            ward: (decoded['ward'] as num?)?.toInt(),
            municipality: decoded['municipality'] as String?,
          );
          _describeCache[key] = result;
          return result;
        }
      } catch (_) {
        // Corrupt entry: fall through to the geocoder.
      }
    }
    try {
      final marks = await Geocoding().placemarkFromCoordinates(
        latitude,
        longitude,
      );
      if (marks.isEmpty) {
        return (label: null, ward: null, municipality: null);
      }

      final mark = marks.first;
      final label = addressLabelFromPlacemark(mark);
      final result = (
        label: label,
        ward:
            WardLookup.wardFrom([
              mark.subLocality,
              mark.locality,
              mark.subAdministrativeArea,
              mark.name,
              mark.street,
              mark.thoroughfare,
            ]) ??
            WardLookup.wardNumber(mark.subLocality),
        municipality: WardLookup.municipalityFrom([
          mark.subAdministrativeArea,
          mark.locality,
          mark.subLocality,
          mark.administrativeArea,
        ]),
      );
      _describeCache[key] = result;
      _writeGeocode('describe_v2_$key', {
        'label': result.label,
        'ward': result.ward,
        'municipality': result.municipality,
      });
      return result;
    } catch (_) {
      return (label: null, ward: null, municipality: null);
    }
  }

  /// Joins the most specific address parts into one short, readable line.
  ///
  /// Strips Google Plus Codes (e.g. `P88F+VHW`), postal codes, and `Nepal`,
  /// keeps `Bagmati Province`, and shortens `Kathmandu` to `KMC`.
  static String? addressLabelFromPlacemark(Placemark mark) {
    final parts = <String>[];
    final seenLower = <String>{};

    for (final raw in [
      mark.name,
      mark.thoroughfare,
      mark.subLocality,
      mark.street,
      mark.locality,
      mark.administrativeArea,
    ]) {
      if (raw == null || raw.trim().isEmpty) continue;
      for (final segment in raw.split(',')) {
        var cleaned = segment.trim();
        if (cleaned.isEmpty) continue;
        if (_plusCodePattern.hasMatch(cleaned)) continue;

        cleaned = cleaned
            .replaceAll(_postalCodePattern, '')
            .replaceAll(RegExp(r'\s{2,}'), ' ')
            .trim();
        if (cleaned.isEmpty) continue;

        final lower = cleaned.toLowerCase();
        if (lower == 'nepal') continue;

        if (lower == 'kathmandu' || lower == 'kathmandu metropolitan city') {
          cleaned = 'KMC';
        }

        if (seenLower.add(cleaned.toLowerCase())) {
          parts.add(cleaned);
        }
      }
    }

    if (parts.isEmpty) return null;
    return parts.take(3).join(', ');
  }

  /// Returns up to [limit] nearest named buildings or landmarks (e.g. hospital,
  /// school, plaza) near ([latitude], [longitude]).
  ///
  /// Returns an empty list if no named buildings are found nearby or on
  /// network/timeout errors.
  Future<List<String>> nearbyLandmarks(
    double latitude,
    double longitude, {
    int limit = 2,
  }) async {
    final key = '${_geocodeKey(latitude, longitude)}:$limit';
    final cached = _landmarkCache[key];
    if (cached != null) return cached;

    try {
      final query =
          '[out:json][timeout:5];('
          'nwr(around:250,$latitude,$longitude)["name"]["amenity"];'
          'nwr(around:250,$latitude,$longitude)["name"]["healthcare"];'
          'nwr(around:250,$latitude,$longitude)["name"]["building"];'
          'nwr(around:250,$latitude,$longitude)["name"]["shop"];'
          'nwr(around:250,$latitude,$longitude)["name"]["tourism"];'
          'nwr(around:250,$latitude,$longitude)["name"]["office"];'
          'nwr(around:250,$latitude,$longitude)["name"]["historic"];'
          ');out center 30;';
      final response = await http
          .post(
            Uri.parse(_overpassEndpoint),
            headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
            body: {'data': query},
          )
          .timeout(const Duration(seconds: 6));

      if (response.statusCode != 200) return const [];
      final buildings = parseOverpassNearbyBuildings(
        response.body,
        latitude: latitude,
        longitude: longitude,
        limit: limit,
      );
      _landmarkCache[key] = buildings;
      return buildings;
    } catch (_) {
      return const [];
    }
  }

  /// Parses an Overpass JSON response into up to [limit] closest unique
  /// building/landmark names near ([latitude], [longitude]).
  static List<String> parseOverpassNearbyBuildings(
    String rawJson, {
    required double latitude,
    required double longitude,
    int limit = 2,
  }) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map) return const [];
    final elements = decoded['elements'];
    if (elements is! List) return const [];

    final candidates = <({String name, double distanceMeters})>[];
    for (final entry in elements) {
      if (entry is! Map) continue;
      final tags = entry['tags'];
      if (tags is! Map) continue;
      final rawName = tags['name'] ?? tags['name:en'];
      if (rawName is! String) continue;
      final name = rawName.trim();
      if (name.isEmpty || _plusCodePattern.hasMatch(name)) continue;

      final center = entry['center'];
      final lat = switch (entry['lat'] ?? (center is Map ? center['lat'] : null)) {
        final num value => value.toDouble(),
        _ => null,
      };
      final lon = switch (entry['lon'] ?? (center is Map ? center['lon'] : null)) {
        final num value => value.toDouble(),
        _ => null,
      };
      if (lat == null || lon == null) continue;

      candidates.add((
        name: name,
        distanceMeters: _approxDistanceMeters(latitude, longitude, lat, lon),
      ));
    }

    candidates.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
    final seen = <String>{};
    final result = <String>[];
    for (final item in candidates) {
      if (seen.add(item.name.toLowerCase())) {
        result.add(item.name);
        if (result.length >= limit) break;
      }
    }
    return result;
  }

  static double _approxDistanceMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const earthRadius = 6371000.0;
    final dLat = (lat2 - lat1) * math.pi / 180.0;
    final dLon = (lon2 - lon1) * math.pi / 180.0;
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180.0) *
            math.cos(lat2 * math.pi / 180.0) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadius * c;
  }

  /// Last fix the device already has, without prompting for permission. Used to
  /// keep real coordinates when the citizen picks the ward by hand.
  Future<({double latitude, double longitude})?> lastKnownFix() async {
    try {
      final position = await Geolocator.getLastKnownPosition();
      if (position == null) return null;
      return (latitude: position.latitude, longitude: position.longitude);
    } catch (_) {
      return null;
    }
  }

  Future<Position?> _position() async {
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 20),
        ),
      );
    } catch (_) {
      try {
        return await Geolocator.getLastKnownPosition();
      } catch (_) {
        return null;
      }
    }
  }

  Future<List<Placemark>> _placemarks(Position position) async {
    try {
      return await Geocoding().placemarkFromCoordinates(
        position.latitude,
        position.longitude,
      );
    } catch (_) {
      throw const LocationFailure(
        "We found your position but couldn't read the address. Please try again.",
      );
    }
  }
}
