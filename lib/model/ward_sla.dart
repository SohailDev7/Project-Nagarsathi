import '../constants/app_strings.dart';
import '../constants/wards_catalog.dart';
import 'civic_report.dart';
import 'report_timeline.dart';

/// Standard SLA response window and accountability metadata for a citizen
/// report (US-29).
class WardSlaSummary {
  const WardSlaSummary({
    required this.wardOfficeName,
    required this.departmentDesk,
    required this.contactNumber,
    required this.slaHours,
    required this.baseDeadline,
    required this.effectiveDeadline,
    required this.isExtended,
    this.extensionReason,
    this.isCompleted = false,
  });

  /// Default municipal SLA response window in hours.
  static const int defaultSlaHours = 48;

  final String wardOfficeName;
  final String departmentDesk;
  final String contactNumber;
  final int slaHours;
  final DateTime? baseDeadline;
  final DateTime? effectiveDeadline;
  final bool isExtended;
  final String? extensionReason;
  final bool isCompleted;

  bool get hasDeadline => effectiveDeadline != null;

  /// Time remaining until [effectiveDeadline] relative to [now].
  /// Negative when overdue.
  Duration? remainingAt(DateTime now) {
    final target = effectiveDeadline;
    if (target == null) return null;
    return target.difference(now);
  }

  /// True when the report is still open and past [effectiveDeadline].
  bool isOverdueAt(DateTime now) {
    if (isCompleted) return false;
    final left = remainingAt(now);
    return left != null && left.isNegative;
  }

  /// Builds a [WardSlaSummary] from a loaded [ReportTimeline] and [strings].
  factory WardSlaSummary.fromTimeline(
    ReportTimeline timeline,
    AppStrings strings,
  ) {
    final office = WardsCatalog.officeFor(
      wardNumber: timeline.wardNumber ?? _parseWardNumber(timeline.ward),
      municipality: timeline.municipality,
    );
    final deskKey = _resolveDeskKey(
      desk: timeline.desk,
      categoryKey: timeline.categoryKey,
    );
    final slaHours = timeline.slaHours > 0 ? timeline.slaHours : defaultSlaHours;
    final submittedAt =
        timeline.submittedAt ??
        timeline.milestoneFor(ReportPhase.submitted)?.occurredAt;
    final baseDeadline = submittedAt?.add(Duration(hours: slaHours));
    final extendedUntil = timeline.slaExtendedUntil;
    final reason = timeline.slaExtensionReason?.trim();
    final isExtended =
        extendedUntil != null || (reason != null && reason.isNotEmpty);
    final effectiveDeadline = extendedUntil ?? baseDeadline;

    return WardSlaSummary(
      wardOfficeName: office.officeName,
      departmentDesk: localizedDeskName(deskKey, strings),
      contactNumber: office.contactPhone,
      slaHours: slaHours,
      baseDeadline: baseDeadline,
      effectiveDeadline: effectiveDeadline,
      isExtended: isExtended,
      extensionReason: (reason != null && reason.isNotEmpty) ? reason : null,
      isCompleted: timeline.isResolved || timeline.hasRejection,
    );
  }

  /// Maps a desk key (`roads`, `sanitation`, ...) to a localized human-readable
  /// department desk label.
  static String localizedDeskName(String deskKey, AppStrings strings) {
    return switch (deskKey.trim().toLowerCase()) {
      'roads' => strings.deskRoads,
      'sanitation' => strings.deskSanitation,
      'electricity' || 'lighting' => strings.deskElectricity,
      'water' => strings.deskWater,
      'drainage' => strings.deskDrainage,
      'parks' => strings.deskParks,
      _ => strings.deskGeneral,
    };
  }

  /// Formats a positive or negative remaining duration into a concise,
  /// localized countdown string.
  static String formatCountdown(Duration remaining, AppStrings strings) {
    if (remaining.isNegative) {
      final overdue = remaining.abs();
      return strings.slaOverdueBy(_formatSpan(overdue, strings));
    }
    return strings.slaTimeRemaining(_formatSpan(remaining, strings));
  }

  static String _formatSpan(Duration span, AppStrings strings) {
    final totalMinutes = span.inMinutes;
    if (totalMinutes < 1) return strings.slaLessThanMinute;
    final days = span.inDays;
    final hours = span.inHours % 24;
    final minutes = span.inMinutes % 60;
    if (days > 0) {
      return hours > 0 ? '${days}d ${hours}h' : '${days}d';
    }
    if (span.inHours > 0) {
      return minutes > 0 ? '${span.inHours}h ${minutes}m' : '${span.inHours}h';
    }
    return '${totalMinutes}m';
  }

  static String _resolveDeskKey({String? desk, String? categoryKey}) {
    final cleanDesk = desk?.trim().toLowerCase();
    if (cleanDesk != null && cleanDesk.isNotEmpty) return cleanDesk;
    final cat = ReportCategory.fromKey(categoryKey);
    if (cat != null) return cat.desk;
    return 'general';
  }

  static int? _parseWardNumber(String wardLabel) {
    final match = RegExp(r'Ward\s+(\d+)', caseSensitive: false).firstMatch(wardLabel);
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }
}
