import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../constants/app_theme.dart';
import '../model/report_timeline.dart';
import '../model/ward_triage_decision.dart';

/// Refined Apple-style vertical stepper showing every phase of a report in
/// lifecycle order.
class NsStatusTimeline extends StatelessWidget {
  const NsStatusTimeline({super.key, required this.timeline});

  final ReportTimeline timeline;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (timeline.hasRejection || timeline.wasReassigned) ...[
          _DecisionNote(timeline: timeline),
          const SizedBox(height: 18),
        ],
        for (final phase in ReportPhase.values)
          _TimelineStep(
            label: _phaseLabel(strings, phase),
            milestone: timeline.milestoneFor(phase),
            reached: timeline.isReached(phase),
            isCurrent: phase == timeline.currentPhase,
            isLast: phase == ReportPhase.values.last,
            color: _phaseColor(context, phase),
          ),
      ],
    );
  }

  static String _phaseLabel(AppStrings strings, ReportPhase phase) {
    return switch (phase) {
      ReportPhase.submitted => strings.phaseSubmitted,
      ReportPhase.assigned => strings.phaseAssigned,
      ReportPhase.inProgress => strings.phaseInProgress,
      ReportPhase.resolved => strings.phaseResolved,
    };
  }

  static Color _phaseColor(BuildContext context, ReportPhase phase) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return switch (phase) {
      ReportPhase.submitted => tokens.muted,
      ReportPhase.assigned => tokens.skyText,
      ReportPhase.inProgress => tokens.amberText,
      ReportPhase.resolved => isDark ? tokens.accentText : AppColors.primary,
    };
  }
}

/// Flat note that explains a ward decision the phases cannot show: a
/// rejection with its official reason, or a transfer from another ward.
class _DecisionNote extends StatelessWidget {
  const _DecisionNote({required this.timeline});

  final ReportTimeline timeline;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final reason = TriageRejectionReason.tryFromWire(timeline.rejectionReason);
    final isRejection = timeline.hasRejection;
    final accent = isRejection
        ? Theme.of(context).colorScheme.error
        : tokens.skyText;
    final surface = isRejection
        ? Theme.of(context).colorScheme.error.withValues(alpha: 0.08)
        : tokens.skySurface;
    final title = isRejection
        ? 'Report rejected by the ward office'
        : 'Moved from Ward ${timeline.reassignedFromWard}';
    final note = isRejection
        ? timeline.rejectionMessage
        : timeline.transferMessage;

    return Container(
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.25)),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: accent),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(13),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          isRejection
                              ? Icons.cancel_outlined
                              : Icons.swap_horiz_rounded,
                          size: 17,
                          color: accent,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            title,
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.25,
                              fontWeight: FontWeight.w700,
                              color: tokens.heading,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (isRejection && reason != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Reason: ${reason.label}',
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.35,
                          fontWeight: FontWeight.w700,
                          color: tokens.ink,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        reason.citizenMessage,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.35,
                          fontWeight: FontWeight.w500,
                          color: tokens.muted,
                        ),
                      ),
                    ],
                    if (note != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        note,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.38,
                          fontWeight: FontWeight.w500,
                          color: tokens.ink,
                        ),
                      ),
                    ],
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

class _TimelineStep extends StatelessWidget {
  const _TimelineStep({
    required this.label,
    required this.milestone,
    required this.reached,
    required this.isCurrent,
    required this.isLast,
    required this.color,
  });

  final String label;
  final ReportMilestone? milestone;
  final bool reached;
  final bool isCurrent;
  final bool isLast;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final entry = milestone;
    final faint = tokens.muted.withValues(alpha: 0.7);

    final detail = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 15,
            height: 1.2,
            fontWeight: reached ? FontWeight.w700 : FontWeight.w600,
            color: reached ? tokens.heading : faint,
            letterSpacing: -0.2,
          ),
        ),
        const SizedBox(height: 4),
        if (entry == null) ...[
          if (!reached)
            Text(
              strings.timelineWaiting,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.3,
                fontWeight: FontWeight.w500,
                color: faint,
              ),
            ),
        ] else ...[
          Text(
            '${_formatDate(context, entry.occurredAt)} · '
            '${_formatTime(context, entry.occurredAt)}',
            style: TextStyle(
              fontSize: 12.5,
              height: 1.3,
              fontWeight: FontWeight.w600,
              color: reached ? tokens.muted : faint,
            ),
          ),
          if (entry.hasOfficer) ...[
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.badge_outlined,
                  size: 14,
                  color: reached ? color : faint,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    strings.timelineHandledBy(entry.officerDesignation),
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.3,
                      fontWeight: FontWeight.w500,
                      color: reached ? tokens.muted : faint,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (entry.hasNote) ...[
            const SizedBox(height: 4),
            Text(
              entry.note!.trim(),
              style: TextStyle(
                fontSize: 13.5,
                height: 1.4,
                fontWeight: FontWeight.w500,
                color: reached ? tokens.ink : faint,
              ),
            ),
          ],
        ],
      ],
    );

    return Semantics(
      label: label,
      selected: isCurrent,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 28,
              child: Column(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: reached ? color : tokens.surface,
                      border: Border.all(
                        color: reached ? color : tokens.hairline,
                        width: isCurrent ? 2.5 : 1.8,
                      ),
                      boxShadow: isCurrent
                          ? [
                              BoxShadow(
                                color: color.withValues(alpha: 0.25),
                                spreadRadius: 3,
                              ),
                            ]
                          : null,
                    ),
                    child: entry == null
                        ? null
                        : Icon(
                            Icons.check_rounded,
                            size: 14,
                            color:
                                ThemeData.estimateBrightnessForColor(color) ==
                                    Brightness.dark
                                ? Colors.white
                                : AppColors.forest,
                          ),
                  ),
                  if (!isLast)
                    Expanded(
                      child: Container(
                        width: 2.5,
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        decoration: BoxDecoration(
                          color: reached
                              ? color.withValues(alpha: 0.45)
                              : tokens.hairline.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: isLast ? 0 : 20),
                child: detail,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _formatDate(BuildContext context, DateTime value) {
    return MaterialLocalizations.of(context).formatMediumDate(value.toLocal());
  }

  static String _formatTime(BuildContext context, DateTime value) {
    return MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(value.toLocal()),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
  }
}
