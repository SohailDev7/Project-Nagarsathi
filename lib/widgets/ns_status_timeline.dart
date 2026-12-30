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

    const firstCycle = [
      ReportPhase.submitted,
      ReportPhase.assigned,
      ReportPhase.inProgress,
      ReportPhase.resolved,
    ];
    final reopened = timeline.hasReopenHistory;
    final reopenedMilestone = timeline.milestoneFor(
      ReportPhase.reopened,
      cycle: 2,
    );
    final reinspectedMilestone = timeline.milestoneFor(
      ReportPhase.reinspected,
      cycle: 2,
    );
    final resolvedAgain = timeline.milestoneFor(ReportPhase.resolved, cycle: 2);
    final resolvedAgainReached =
        resolvedAgain != null ||
        (reopened && timeline.currentPhase == ReportPhase.resolved);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (timeline.hasRejection || timeline.wasReassigned) ...[
          _DecisionNote(timeline: timeline),
          const SizedBox(height: 18),
        ],
        for (var i = 0; i < firstCycle.length; i++) ...[
          _TimelineStep(
            key: Key('timeline-step-${firstCycle[i].key}-1'),
            label: _phaseLabel(strings, firstCycle[i]),
            milestone: timeline.milestoneFor(firstCycle[i], cycle: 1),
            reached:
                timeline.isReached(firstCycle[i]) ||
                timeline.milestoneFor(firstCycle[i], cycle: 1) != null,
            isCurrent:
                !reopened && firstCycle[i] == timeline.currentPhase,
            isLast: i == firstCycle.length - 1,
            color: _phaseColor(context, firstCycle[i]),
          ),
        ],
        if (reopened) ...[
          _ReopenDivider(label: strings.timelineReopenedSection),
          _TimelineStep(
            key: const Key('timeline-step-reopened-2'),
            label: _phaseLabel(strings, ReportPhase.reopened),
            milestone: reopenedMilestone,
            reached: true,
            isCurrent:
                timeline.currentPhase == ReportPhase.reopened,
            isLast: false,
            color: _phaseColor(context, ReportPhase.reopened),
          ),
          _TimelineStep(
            key: const Key('timeline-step-reinspected-2'),
            label: _phaseLabel(strings, ReportPhase.reinspected),
            milestone: reinspectedMilestone,
            reached:
                reinspectedMilestone != null ||
                timeline.currentPhase == ReportPhase.reinspected,
            isCurrent: timeline.currentPhase == ReportPhase.reinspected,
            isLast: false,
            color: _phaseColor(context, ReportPhase.reinspected),
          ),
          _TimelineStep(
            key: const Key('timeline-step-resolved-2'),
            label: strings.phaseResolvedAgain,
            milestone: resolvedAgain,
            reached: resolvedAgainReached,
            isCurrent:
                resolvedAgainReached &&
                timeline.currentPhase == ReportPhase.resolved,
            isLast: true,
            color: _phaseColor(context, ReportPhase.resolved),
          ),
        ],
      ],
    );
  }

  static String _phaseLabel(AppStrings strings, ReportPhase phase) {
    return switch (phase) {
      ReportPhase.submitted => strings.phaseSubmitted,
      ReportPhase.assigned => strings.phaseAssigned,
      ReportPhase.inProgress => strings.phaseInProgress,
      ReportPhase.resolved => strings.phaseResolved,
      ReportPhase.reopened => strings.phaseReopened,
      ReportPhase.reinspected => strings.phaseReinspected,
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
      ReportPhase.reopened => tokens.amberText,
      ReportPhase.reinspected => tokens.skyText,
    };
  }
}

class _ReopenDivider extends StatelessWidget {
  const _ReopenDivider({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Padding(
      key: const Key('timeline-reopened-divider'),
      padding: const EdgeInsets.only(top: 2, bottom: 18),
      child: Row(
        children: [
          Expanded(
            child: Divider(
              height: 1,
              thickness: 1,
              color: tokens.hairline,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.restart_alt_rounded,
                  size: 15,
                  color: tokens.amberText,
                ),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: tokens.amberText,
                    letterSpacing: -0.1,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Divider(
              height: 1,
              thickness: 1,
              color: tokens.hairline,
            ),
          ),
        ],
      ),
    );
  }
}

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
    super.key,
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
