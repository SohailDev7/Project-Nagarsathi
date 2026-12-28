import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../constants/app_theme.dart';
import '../model/civic_report.dart';
import '../model/report_progress.dart';
import '../model/ward_triage_decision.dart';

/// Rounded horizontal SLA progress track paired with accessible semantics.
///
/// Never relies on colour alone: callers pair this bar with a status badge,
/// icon, and countdown label.
class NsSlaProgressBar extends StatelessWidget {
  const NsSlaProgressBar({
    super.key,
    required this.progress,
    required this.color,
    this.trackColor,
    this.height = 6,
    this.semanticLabel,
  });

  /// Fraction of the SLA window elapsed, clamped to `0.0..1.0`.
  final double progress;
  final Color color;
  final Color? trackColor;
  final double height;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final clamped = progress.clamp(0.0, 1.0);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return Semantics(
      label: semanticLabel,
      value: '${(clamped * 100).round()}%',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(height / 2),
        child: SizedBox(
          height: height,
          child: LayoutBuilder(
            builder: (context, constraints) {
              return Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: trackColor ?? tokens.surfaceSoft),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: AnimatedContainer(
                      duration: disableAnimations
                          ? Duration.zero
                          : const Duration(milliseconds: 300),
                      curve: const Cubic(0.32, 0.72, 0, 1),
                      width: constraints.maxWidth * clamped,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(height / 2),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Computes elapsed fraction (0..1) between [start] and [deadline] at [now].
double computeSlaProgress({
  required DateTime start,
  required DateTime deadline,
  required DateTime now,
  bool completed = false,
}) {
  if (completed) return 1.0;
  final total = deadline.difference(start).inSeconds;
  if (total <= 0) return 1.0;
  final elapsed = now.difference(start).inSeconds;
  return (elapsed / total).clamp(0.0, 1.0);
}

/// Highlighted civic acknowledgement banner shown in the Feed comments sheet,
/// Feed detail sheet, and anywhere citizens need an immediate ward status cue.
class NsWardAcknowledgementBanner extends StatelessWidget {
  const NsWardAcknowledgementBanner({
    super.key,
    required this.report,
    this.compact = false,
  });

  final SubmittedReport report;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final wardName = report.ward == null
        ? strings.wardOfficeGeneric
        : 'Ward ${report.ward}';
    final team = MaintenanceTeam.tryFromKey(report.assignedTeam);
    final staff = report.assignedStaff?.trim() ?? '';
    final rejection = TriageRejectionReason.tryFromWire(report.rejectionReason);

    final (IconData icon, Color fg, Color bg, String badge, String message) =
        switch (report.status) {
          SubmittedReport.statusRejected => (
            Icons.block_rounded,
            Theme.of(context).colorScheme.error,
            Theme.of(context).colorScheme.error.withValues(alpha: 0.10),
            strings.wardNoticeRejectedBadge(wardName),
            [
              strings.wardNoticeRejectedBody(
                wardName,
                rejection?.label ?? strings.wardNoticeNoReason,
              ),
              if ((report.rejectionNote ?? '').trim().isNotEmpty)
                report.rejectionNote!.trim(),
            ].join(' — '),
          ),
          SubmittedReport.statusResolved => (
            Icons.verified_rounded,
            tokens.accentText,
            tokens.mint,
            strings.wardNoticeResolvedBadge(wardName),
            strings.wardNoticeResolvedBody(wardName),
          ),
          SubmittedReport.statusDisputed => (
            Icons.restart_alt_rounded,
            tokens.amberText,
            tokens.amberSurface,
            strings.wardNoticeDisputedBadge(wardName),
            strings.wardNoticeDisputedBody(wardName),
          ),
          SubmittedReport.statusResolvedPending => (
            Icons.fact_check_rounded,
            tokens.skyText,
            tokens.skySurface,
            strings.wardNoticeAwaitingBadge(wardName),
            strings.wardNoticeAwaitingBody(wardName),
          ),
          SubmittedReport.statusInProgress => (
            Icons.construction_rounded,
            tokens.amberText,
            tokens.amberSurface,
            strings.wardNoticeInProgressBadge(wardName),
            strings.wardNoticeInProgressBody(
              wardName,
              team?.label,
              staff.isEmpty ? null : staff,
            ),
          ),
          SubmittedReport.statusAssigned => (
            Icons.engineering_rounded,
            tokens.skyText,
            tokens.skySurface,
            strings.wardNoticeAssignedBadge(wardName),
            strings.wardNoticeAssignedBody(
              wardName,
              team?.label,
              staff.isEmpty ? null : staff,
            ),
          ),
          SubmittedReport.statusAccepted => (
            Icons.verified_user_rounded,
            tokens.accentText,
            tokens.mint,
            strings.wardNoticeAcknowledgedBadge(wardName),
            strings.wardNoticeAcceptedBody(wardName),
          ),
          SubmittedReport.statusUnderReview => (
            Icons.verified_user_rounded,
            tokens.skyText,
            tokens.skySurface,
            strings.wardNoticeAcknowledgedBadge(wardName),
            strings.wardNoticeUnderReviewBody(wardName),
          ),
          _ => (
            Icons.schedule_rounded,
            tokens.muted,
            tokens.surfaceSoft,
            wardName,
            strings.wardNoticeUnderReviewBody(wardName),
          ),
        };

    return Container(
      key: const Key('ward-acknowledgement-banner'),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: fg.withValues(alpha: 0.22), width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: fg),
            Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  12,
                  compact ? 10 : 12,
                  14,
                  compact ? 10 : 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(icon, size: 15, color: fg),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            badge.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              letterSpacing: 0.5,
                              fontWeight: FontWeight.w700,
                              color: fg,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      message,
                      maxLines: compact ? 2 : 4,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 13 : 14,
                        height: 1.4,
                        fontWeight: FontWeight.w600,
                        color: tokens.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Highlighted warm amber card for formal SLA extension notices.
class NsSlaExtensionNoticeCard extends StatelessWidget {
  const NsSlaExtensionNoticeCard({
    super.key,
    required this.reason,
    this.extendedUntil,
    this.title,
  });

  final String reason;
  final DateTime? extendedUntil;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final untilText = extendedUntil == null
        ? null
        : MaterialLocalizations.of(
            context,
          ).formatMediumDate(extendedUntil!.toLocal());

    return Container(
      key: const Key('sla-extension-notice'),
      decoration: BoxDecoration(
        color: tokens.amberSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: tokens.amberText.withValues(alpha: 0.25),
          width: 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: tokens.amberText),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 11, 14, 11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.update_rounded,
                          size: 15,
                          color: tokens.amberText,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            (title ?? strings.slaExtensionNoticeLabel)
                                .toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              letterSpacing: 0.5,
                              fontWeight: FontWeight.w700,
                              color: tokens.amberText,
                            ),
                          ),
                        ),
                        if (untilText != null) ...[
                          const SizedBox(width: 8),
                          Text(
                            untilText,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.amberText,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      reason,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.4,
                        fontWeight: FontWeight.w500,
                        color: tokens.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Highlighted official ward notice card for `progressNotes`.
///
/// Reused across Feed comments, Feed detail preview, Timeline, and the Ward
/// officer console so public notices share one unmistakable civic identity.
class NsOfficialNoticeCard extends StatelessWidget {
  const NsOfficialNoticeCard({
    super.key,
    required this.note,
    this.timeLabel,
    this.highlighted = false,
  });

  final ReportProgressNote note;
  final String? timeLabel;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final author = note.hasAuthor ? note.author : strings.wardOfficeGeneric;
    final formattedTime = timeLabel ?? _formatDate(context, note.createdAt);

    return Container(
      decoration: BoxDecoration(
        color: tokens.skySurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: tokens.skyText.withValues(alpha: highlighted ? 0.55 : 0.24),
          width: highlighted ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: tokens.skyText),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 11, 14, 11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.campaign_rounded,
                          size: 15,
                          color: tokens.skyText,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            strings.officialNoticeBadge.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              letterSpacing: 0.5,
                              fontWeight: FontWeight.w700,
                              color: tokens.skyText,
                            ),
                          ),
                        ),
                        if (formattedTime.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Text(
                            formattedTime,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: tokens.muted,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      note.body,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.42,
                        fontWeight: FontWeight.w500,
                        color: tokens.ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: tokens.skyText,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _formatDate(BuildContext context, DateTime value) {
    if (value.millisecondsSinceEpoch <= 0) return '';
    final local = value.toLocal();
    final date = MaterialLocalizations.of(context).formatMediumDate(local);
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(local),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return '$date · $time';
  }
}
