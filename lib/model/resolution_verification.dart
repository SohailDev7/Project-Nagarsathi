import 'dart:typed_data';

import 'package:geolocator/geolocator.dart';
import 'package:image/image.dart' as img;

/// Result of checking an After resolution photo's EXIF timestamp and GPS
/// coordinates against the original report (US-40).
enum ResolutionExifStatus {
  verified,
  noExifMetadata,
  timestampMismatch,
  locationMismatch,
}

class ResolutionExifResult {
  const ResolutionExifResult({
    required this.status,
    required this.message,
    this.capturedAt,
    this.latitude,
    this.longitude,
    this.distanceMeters,
  });

  final ResolutionExifStatus status;
  final String message;
  final DateTime? capturedAt;
  final double? latitude;
  final double? longitude;
  final double? distanceMeters;

  bool get isBlocking =>
      status == ResolutionExifStatus.timestampMismatch ||
      status == ResolutionExifStatus.locationMismatch;

  bool get isVerified => status == ResolutionExifStatus.verified;
}

/// Validates After photo EXIF timestamps and GPS coordinates against the
/// report's creation time and location (US-40).
abstract final class ResolutionExifVerifier {
  /// Maximum allowed distance in meters between the After photo's EXIF GPS
  /// coordinates and the report's location.
  static const double maxDistanceMeters = 500.0;

  /// Tolerance for clock skew before report creation.
  static const Duration timestampTolerance = Duration(minutes: 5);

  /// Extracts EXIF metadata from [bytes] and verifies it against the report.
  static ResolutionExifResult verifyBytes(
    Uint8List bytes, {
    required DateTime reportCreatedAt,
    double? reportLatitude,
    double? reportLongitude,
    DateTime? now,
  }) {
    final extracted = extractExif(bytes);
    return verifyMetadata(
      capturedAt: extracted.capturedAt,
      photoLatitude: extracted.latitude,
      photoLongitude: extracted.longitude,
      reportCreatedAt: reportCreatedAt,
      reportLatitude: reportLatitude,
      reportLongitude: reportLongitude,
      now: now,
    );
  }

  /// Verifies already-extracted EXIF metadata against the report's timestamp
  /// and coordinates.
  static ResolutionExifResult verifyMetadata({
    DateTime? capturedAt,
    double? photoLatitude,
    double? photoLongitude,
    required DateTime reportCreatedAt,
    double? reportLatitude,
    double? reportLongitude,
    DateTime? now,
  }) {
    final hasTimestamp = capturedAt != null;
    final hasPhotoGps = photoLatitude != null && photoLongitude != null;

    if (!hasTimestamp && !hasPhotoGps) {
      return const ResolutionExifResult(
        status: ResolutionExifStatus.noExifMetadata,
        message: 'No EXIF timestamp or GPS metadata found on this photo.',
      );
    }

    if (hasTimestamp) {
      final earliestAllowed = reportCreatedAt.subtract(timestampTolerance);
      final latestAllowed = (now ?? DateTime.now()).add(
        const Duration(minutes: 10),
      );
      if (capturedAt.isBefore(earliestAllowed)) {
        return ResolutionExifResult(
          status: ResolutionExifStatus.timestampMismatch,
          message:
              'Photo timestamp (${_fmtDate(capturedAt)}) is earlier than the report.',
          capturedAt: capturedAt,
          latitude: photoLatitude,
          longitude: photoLongitude,
        );
      }
      if (capturedAt.isAfter(latestAllowed)) {
        return ResolutionExifResult(
          status: ResolutionExifStatus.timestampMismatch,
          message: 'Photo timestamp appears to be in the future.',
          capturedAt: capturedAt,
          latitude: photoLatitude,
          longitude: photoLongitude,
        );
      }
    }

    double? distanceMeters;
    if (hasPhotoGps && reportLatitude != null && reportLongitude != null) {
      distanceMeters = Geolocator.distanceBetween(
        reportLatitude,
        reportLongitude,
        photoLatitude,
        photoLongitude,
      );
      if (distanceMeters > maxDistanceMeters) {
        return ResolutionExifResult(
          status: ResolutionExifStatus.locationMismatch,
          message:
              'Photo GPS is ${distanceMeters.round()} m away from the report location (max ${maxDistanceMeters.round()} m).',
          capturedAt: capturedAt,
          latitude: photoLatitude,
          longitude: photoLongitude,
          distanceMeters: distanceMeters,
        );
      }
    }

    return ResolutionExifResult(
      status: ResolutionExifStatus.verified,
      message: distanceMeters != null
          ? 'EXIF verified (${distanceMeters.round()} m from report)'
          : 'EXIF timestamp verified',
      capturedAt: capturedAt,
      latitude: photoLatitude,
      longitude: photoLongitude,
      distanceMeters: distanceMeters,
    );
  }

  /// Reads JPEG EXIF capture time and GPS coordinates from raw [bytes].
  static ({DateTime? capturedAt, double? latitude, double? longitude})
  extractExif(Uint8List bytes) {
    try {
      final exif = img.decodeJpgExif(bytes);
      if (exif == null) {
        return (capturedAt: null, latitude: null, longitude: null);
      }

      final rawDate =
          exif.exifIfd['DateTimeOriginal']?.toString() ??
          exif.exifIfd['DateTimeDigitized']?.toString() ??
          exif.imageIfd['DateTime']?.toString();
      final capturedAt = _parseExifDateTime(rawDate);

      final lat = _parseGpsCoordinate(
        exif.gpsIfd['GPSLatitude'],
        exif.gpsIfd['GPSLatitudeRef']?.toString(),
        negativeRef: 'S',
      );
      final lon = _parseGpsCoordinate(
        exif.gpsIfd['GPSLongitude'],
        exif.gpsIfd['GPSLongitudeRef']?.toString(),
        negativeRef: 'W',
      );

      return (capturedAt: capturedAt, latitude: lat, longitude: lon);
    } catch (_) {
      return (capturedAt: null, latitude: null, longitude: null);
    }
  }

  static DateTime? _parseExifDateTime(String? raw) {
    if (raw == null) return null;
    final match = RegExp(
      r'^(\d{4}):(\d{2}):(\d{2})\s+(\d{2}):(\d{2}):(\d{2})',
    ).firstMatch(raw.trim());
    if (match == null) return null;
    return DateTime(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
      int.parse(match.group(4)!),
      int.parse(match.group(5)!),
      int.parse(match.group(6)!),
    );
  }

  static double? _parseGpsCoordinate(
    img.IfdValue? value,
    String? ref, {
    required String negativeRef,
  }) {
    if (value == null || value.length < 3) return null;
    final deg = value.toDouble(0);
    final min = value.toDouble(1);
    final sec = value.toDouble(2);
    if (deg.isNaN || min.isNaN || sec.isNaN) return null;
    var decimal = deg + (min / 60.0) + (sec / 3600.0);
    if (ref != null && ref.trim().toUpperCase() == negativeRef) {
      decimal = -decimal;
    }
    return decimal;
  }

  static String _fmtDate(DateTime value) {
    final l = value.toLocal();
    final hh = l.hour.toString().padLeft(2, '0');
    final mm = l.minute.toString().padLeft(2, '0');
    return '${l.year}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')} $hh:$mm';
  }
}
