import 'dart:async';
import 'dart:convert';

import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/citizen_location.dart';
import '../utils/ward_lookup.dart';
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
    final stored = await _readGeocode('label_$key');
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
      final label = _addressLabel(marks.first);
      _labelCache[key] = label;
      _writeGeocode('label_$key', label);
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
    final stored = await _readGeocode('describe_$key');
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
      final label = _addressLabel(mark);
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
      _writeGeocode('describe_$key', {
        'label': result.label,
        'ward': result.ward,
        'municipality': result.municipality,
      });
      return result;
    } catch (_) {
      return (label: null, ward: null, municipality: null);
    }
  }

  /// Joins the most specific address parts into one short line.
  static String? _addressLabel(Placemark mark) {
    final parts = <String>[];
    for (final part in [
      mark.name,
      mark.street,
      mark.thoroughfare,
      mark.subLocality,
      mark.locality,
    ]) {
      final value = part?.trim();
      if (value == null || value.isEmpty) continue;
      if (!parts.contains(value)) parts.add(value);
    }
    if (parts.isEmpty) return null;
    return parts.take(3).join(', ');
  }

  /// Returns up to [limit] closest recognized local landmarks or street names
  /// near ([latitude], [longitude]) for US-18.
  Future<List<String>> nearbyLandmarks(
    double latitude,
    double longitude, {
    int limit = 3,
  }) async {
    try {
      final placemarks = await Geocoding().placemarkFromCoordinates(
        latitude,
        longitude,
      );
      final suggestions = <String>[];
      for (final mark in placemarks) {
        for (final candidate in [
          mark.street,
          mark.thoroughfare,
          mark.name,
          mark.subLocality,
          mark.locality,
        ]) {
          final value = candidate?.trim();
          if (value == null || value.isEmpty) continue;
          if (!suggestions.contains(value)) {
            suggestions.add(value);
            if (suggestions.length >= limit) return suggestions;
          }
        }
      }
      return suggestions;
    } catch (_) {
      return const [];
    }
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
