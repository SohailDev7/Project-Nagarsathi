import 'dart:math' as math;

import 'civic_report.dart';
import 'issue_category.dart';

/// US-33: finds existing reports near a new report's pin.
///
/// A neighbour's report counts as a possible duplicate when it has the same
/// category, sits within [radiusMeters] of the new pin, and is still open
/// (not withdrawn, hidden, rejected or already resolved).
abstract final class DuplicateReport {
  /// Checks for existing reports within this many metres of the pin.
  static const double radiusMeters = 100;

  /// True while the ward can still act on [report], so supporting it matters.
  static bool isOpen(SubmittedReport report) =>
      !report.isCancelled &&
      !report.isHiddenFromPublic &&
      !report.isRejected &&
      !report.isResolved &&
      !report.isResolvedPending;
}

/// One existing report near the new pin, with its distance from the pin.
class NearbyReportMatch {
  const NearbyReportMatch({
    required this.report,
    required this.distanceMeters,
  });

  final SubmittedReport report;

  /// Straight-line distance between the pin and the existing report.
  final double distanceMeters;
}

/// Great-circle distance between two points, in metres (haversine formula).
double distanceMetersBetween(
  double latitude1,
  double longitude1,
  double latitude2,
  double longitude2,
) {
  const earthRadiusMeters = 6371000.0;
  double radians(double degrees) => degrees * math.pi / 180.0;

  final deltaLat = radians(latitude2 - latitude1);
  final deltaLon = radians(longitude2 - longitude1);
  final a =
      math.sin(deltaLat / 2) * math.sin(deltaLat / 2) +
      math.cos(radians(latitude1)) *
          math.cos(radians(latitude2)) *
          math.sin(deltaLon / 2) *
          math.sin(deltaLon / 2);
  return 2 * earthRadiusMeters * math.asin(math.min(1.0, math.sqrt(a)));
}

/// Existing reports within [radiusMeters] of the pin with the same category,
/// closest first. Reports without a location are skipped.
List<NearbyReportMatch> findNearbyDuplicateReports({
  required List<SubmittedReport> reports,
  required double latitude,
  required double longitude,
  required IssueCategory category,
  double radiusMeters = DuplicateReport.radiusMeters,
}) {
  final matches = <NearbyReportMatch>[];
  for (final report in reports) {
    if (report.category.key != category.key) continue;
    if (!DuplicateReport.isOpen(report)) continue;
    final lat = report.latitude;
    final lon = report.longitude;
    if (lat == null || lon == null) continue;
    final distance = distanceMetersBetween(latitude, longitude, lat, lon);
    if (distance > radiusMeters) continue;
    matches.add(NearbyReportMatch(report: report, distanceMeters: distance));
  }
  matches.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
  return matches;
}

/// Keeps only the nearby reports the moderation worker confirmed as duplicates.
List<NearbyReportMatch> keepConfirmedDuplicates(
  List<NearbyReportMatch> nearby,
  Set<String> matchedIds,
) => [
  for (final match in nearby)
    if (matchedIds.contains(match.report.id)) match,
];
