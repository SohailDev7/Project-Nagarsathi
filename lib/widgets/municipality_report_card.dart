import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../constants/app_theme.dart';
import '../model/civic_report.dart';
import '../viewmodel/municipality_home_view_model.dart';
import 'ns_card.dart';
import 'ns_chip.dart';

/// Locale-aware status label for a report in the municipality dashboard.
String municipalityStatusLabel(SubmittedReport report, AppStrings strings) =>
    switch (report.status) {
      SubmittedReport.statusUnderReview => strings.muniStatusUnderReview,
      SubmittedReport.statusAccepted => strings.muniStatusAccepted,
      SubmittedReport.statusAssigned => strings.muniStatusAssigned,
      SubmittedReport.statusInProgress => strings.statusInProgress,
      SubmittedReport.statusResolvedPending => strings.muniStatusAwaiting,
      SubmittedReport.statusRejected => strings.muniStatusRejected,
      SubmittedReport.statusResolved => strings.statusResolved,
      SubmittedReport.statusDisputed => strings.muniBadgeReopened,
      SubmittedReport.statusReinspectionScheduled =>
        strings.muniBadgeReinspection,
      SubmittedReport.statusEscalated => strings.muniBadgeEscalated,
      _ => strings.statusReported,
    };

NsChipTone municipalityStatusTone(String status) => switch (status) {
  SubmittedReport.statusResolved => NsChipTone.green,
  SubmittedReport.statusReported => NsChipTone.muted,
  SubmittedReport.statusDisputed ||
  SubmittedReport.statusEscalated ||
  SubmittedReport.statusReinspectionScheduled => NsChipTone.sun,
  _ => NsChipTone.sky,
};

String municipalitySlaLabel(
  SubmittedReport report,
  DateTime now,
  AppStrings strings,
) {
  if (report.isSlaCompleted) return strings.muniSlaDone;
  if (municipalityIsOverdueAt(report, now)) return strings.muniSlaOverdue;
  return strings.muniSlaOnTrack;
}

NsChipTone municipalitySlaTone(
  SubmittedReport report,
  DateTime now,
) {
  if (report.isSlaCompleted) return NsChipTone.green;
  if (municipalityIsOverdueAt(report, now)) return NsChipTone.sun;
  return NsChipTone.green;
}

String municipalityCategoryLabel(
  MunicipalityCategoryFilter filter,
  AppStrings strings,
) => switch (filter) {
  MunicipalityCategoryFilter.all => strings.muniFilterAllCategories,
  MunicipalityCategoryFilter.roads => strings.categoryRoads,
  MunicipalityCategoryFilter.sanitation => strings.deskSanitation,
  MunicipalityCategoryFilter.lighting => strings.deskElectricity,
  MunicipalityCategoryFilter.water => strings.deskWater,
};

String municipalitySortLabel(
  MunicipalityReportsSort sort,
  AppStrings strings,
) => switch (sort) {
  MunicipalityReportsSort.oldestWaiting => strings.muniSortOldest,
  MunicipalityReportsSort.newest => strings.muniSortNewest,
  MunicipalityReportsSort.priority => strings.muniSortPriority,
  MunicipalityReportsSort.ward => strings.muniSortWard,
};

/// One report card in the municipality dashboard. Shows the status, SLA state
/// and waiting age with text, so color is never the only signal.
class MunicipalityReportCard extends StatelessWidget {
  const MunicipalityReportCard({
    super.key,
    required this.report,
    required this.strings,
    required this.onTap,
  });

  final SubmittedReport report;
  final AppStrings strings;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final now = DateTime.now();
    final overdue = municipalityIsOverdueAt(report, now);
    final age = municipalityAgeLabel(municipalityWaitingSince(report), now);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key('municipality-report-${report.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: NsCard(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: tokens.mint,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  report.category.icon,
                  size: 20,
                  color: tokens.accentText,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            report.category.label(strings),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: tokens.heading,
                            ),
                          ),
                        ),
                        if (report.isEmergency) ...[
                          const SizedBox(width: 6),
                          Container(
                            key: const Key('muni-emergency-badge'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFDC2626),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.warning_amber_rounded,
                                  size: 11,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  strings.reportEmergencyBadge,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(width: 6),
                        NsChip(
                          label: report.priority.label,
                          tone: _priorityTone(report.priority),
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      report.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        color: tokens.ink,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        NsChip(
                          label: municipalityStatusLabel(report, strings),
                          tone: municipalityStatusTone(report.status),
                          compact: true,
                        ),
                        NsChip(
                          label: municipalitySlaLabel(report, now, strings),
                          tone: municipalitySlaTone(report, now),
                          compact: true,
                        ),
                        NsChip(
                          label: strings.muniWaitingFor(age),
                          tone: overdue ? NsChipTone.sun : NsChipTone.muted,
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${strings.muniWardLabel(report.ward ?? 0)} · '
                      '${report.trackingCode}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static NsChipTone _priorityTone(ReportPriority priority) => switch (priority) {
    ReportPriority.critical || ReportPriority.high => NsChipTone.sun,
    ReportPriority.medium => NsChipTone.sky,
    ReportPriority.low => NsChipTone.green,
  };
}

/// Horizontal strip of report photos with a fallback for broken images.
class MunicipalityPhotoStrip extends StatelessWidget {
  const MunicipalityPhotoStrip({
    super.key,
    required this.urls,
    required this.keyPrefix,
  });

  final List<String> urls;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    if (urls.isEmpty) return const SizedBox.shrink();
    final tokens = NsColors.of(context);
    return SizedBox(
      height: 96,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: urls.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, index) => Semantics(
          label: 'Photo ${index + 1}',
          image: true,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.network(
              urls[index],
              key: Key('$keyPrefix-$index'),
              width: 96,
              height: 96,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Container(
                width: 96,
                height: 96,
                color: tokens.surfaceSoft,
                alignment: Alignment.center,
                child: Icon(
                  Icons.broken_image_rounded,
                  size: 22,
                  color: tokens.muted,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
