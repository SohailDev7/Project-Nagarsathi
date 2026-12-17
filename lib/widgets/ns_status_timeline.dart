import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../model/report_timeline.dart';
import '../model/ward_triage_decision.dart';
import '../constants/app_theme.dart';

/// Vertical stepper that shows every phase of a report in lifecycle order.
///
/// A phase that the report has reached gets a solid dot in its status colour.
/// A phase it has not reached stays faint. A phase without a recorded
/// milestone shows a short "not reached yet" line instead of a blank gap.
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
          const SizedBox(height: 20),
        ],
        for (final phase in ReportPhase.values)
          _TimelineStep(
            phase: phase,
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

  /// Status colour of [phase], kept readable in both themes.
  static Color _phaseColor(BuildContext context, ReportPhase phase) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return switch (phase) {
      ReportPhase.submitted => tokens.muted,
      ReportPhase.assigned => isDark ? const Color(0xFF6FD0FA) : AppColors.sky,
      ReportPhase.inProgress => tokens.progressOrange,
      ReportPhase.resolved => isDark ? tokens.accentBright : AppColors.primary,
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
    final accent = isRejection ? AppColors.error : AppColors.sky;
    final title = isRejection
        ? 'Report rejected by the ward office'
        : 'Moved from Ward ${timeline.reassignedFromWard}';
    final note = isRejection
        ? timeline.rejectionMessage
        : timeline.transferMessage;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                isRejection ? Icons.cancel_outlined : Icons.swap_horiz_rounded,
                size: 18,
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
            const SizedBox(height: 8),
            Text(
              'Reason: ${reason.label}',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                fontWeight: FontWeight.w800,
                color: tokens.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              reason.citizenMessage,
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
          ],
          if (note != null) ...[
            const SizedBox(height: 8),
            Text(
              note,
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: tokens.ink,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TimelineStep extends StatelessWidget {
  const _TimelineStep({
    required this.phase,
    required this.label,
    required this.milestone,
    required this.reached,
    required this.isCurrent,
    required this.isLast,
    required this.color,
  });

  final ReportPhase phase;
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
    final faint = tokens.muted.withValues(alpha: 0.62);

    final detail = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 14.5,
            height: 1.2,
            fontWeight: reached ? FontWeight.w700 : FontWeight.w800,
            color: reached ? tokens.heading : faint,
            letterSpacing: -0.2,
          ),
        ),
        const SizedBox(height: 4),
        // A reached phase without a recorded step has no detail to show; the
        // steps may be unavailable to this reader even so.
        if (entry == null) ...[
          if (!reached)
            Text(
              strings.timelineWaiting,
              style: TextStyle(
                fontSize: 12,
                height: 1.3,
                fontWeight: FontWeight.w600,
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
              fontWeight: FontWeight.w700,
              color: reached ? tokens.ink : faint,
            ),
          ),
          if (entry.hasOfficer) ...[
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.badge_outlined,
                  size: 13,
                  color: reached ? tokens.accentText : faint,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    strings.timelineHandledBy(entry.officerDesignation),
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.3,
                      fontWeight: FontWeight.w600,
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
                fontSize: 12,
                height: 1.35,
                fontWeight: FontWeight.w600,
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
              width: 24,
              child: Column(
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: reached ? color : tokens.surface,
                      border: Border.all(
                        color: reached
                            ? color
                            : tokens.border.withValues(alpha: 0.7),
                        width: 2,
                      ),
                    ),
                    child: entry == null
                        ? null
                        : Icon(
                            Icons.check_rounded,
                            size: 13,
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
                        width: 3,
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        decoration: BoxDecoration(
                          color: tokens.border.withValues(
                            alpha: reached ? 0.95 : 0.5,
                          ),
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
