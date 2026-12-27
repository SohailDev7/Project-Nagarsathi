import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/app_strings.dart';
import '../constants/app_theme.dart';
import '../model/report_timeline.dart';
import '../model/ward_sla.dart';
import 'ns_chip.dart';
import 'ns_ward_notice_card.dart';

/// Displays the accountable ward office, department desk, contact number,
/// standard SLA response window, live countdown + progress bar, and any formal
/// SLA extension notice on the citizen report view (US-29).
class NsWardAccountabilityCard extends StatefulWidget {
  const NsWardAccountabilityCard({
    super.key,
    required this.timeline,
    this.nowProvider,
  });

  final ReportTimeline timeline;

  /// Overridable clock for deterministic widget tests.
  final DateTime Function()? nowProvider;

  @override
  State<NsWardAccountabilityCard> createState() =>
      _NsWardAccountabilityCardState();
}

class _NsWardAccountabilityCardState extends State<NsWardAccountabilityCard> {
  Timer? _ticker;
  late DateTime _now;

  DateTime _currentTime() => (widget.nowProvider ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _now = _currentTime();
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      setState(() => _now = _currentTime());
    });
  }

  @override
  void didUpdateWidget(covariant NsWardAccountabilityCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.timeline != widget.timeline ||
        oldWidget.nowProvider != widget.nowProvider) {
      _now = _currentTime();
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _callOrCopyNumber(BuildContext context, String phone) async {
    HapticFeedback.selectionClick();
    final uri = Uri(scheme: 'tel', path: phone);
    var launched = false;
    try {
      launched = await launchUrl(uri);
    } catch (_) {
      launched = false;
    }
    if (!launched) {
      await Clipboard.setData(ClipboardData(text: phone));
      if (!context.mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(content: Text(context.l10n.slaNumberCopied)),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final summary = WardSlaSummary.fromTimeline(widget.timeline, strings);
    final remaining = summary.remainingAt(_now);
    final isOverdue = summary.isOverdueAt(_now);
    final submittedAt =
        widget.timeline.submittedAt ??
        widget.timeline.milestoneFor(ReportPhase.submitted)?.occurredAt;
    final progress = (submittedAt != null && summary.effectiveDeadline != null)
        ? computeSlaProgress(
            start: submittedAt,
            deadline: summary.effectiveDeadline!,
            now: _now,
            completed: summary.isCompleted,
          )
        : (summary.isCompleted ? 1.0 : 0.2);

    final (badgeLabel, badgeTone, badgeIcon, barColor) = _badgeMeta(
      context: context,
      summary: summary,
      isOverdue: isOverdue,
      strings: strings,
    );

    return Container(
      key: const Key('ward-accountability-card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.hairline.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.account_balance_rounded,
                size: 18,
                color: tokens.accentText,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  strings.wardAccountabilityTitle,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: tokens.heading,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              NsChip(
                key: const Key('sla-status-badge'),
                label: badgeLabel,
                icon: badgeIcon,
                tone: badgeTone,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _SlaMetric(
                  key: const Key('sla-response-window'),
                  label: strings.slaWindowLabel,
                  value: strings.slaWithinHours(summary.slaHours),
                ),
              ),
              if (!summary.isCompleted && remaining != null) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: _SlaMetric(
                    key: const Key('sla-countdown'),
                    label: summary.wardOfficeName.split(',').first,
                    value: WardSlaSummary.formatCountdown(remaining, strings),
                    alignEnd: true,
                    highlightColor: barColor,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          NsSlaProgressBar(
            progress: progress,
            color: barColor,
            height: 6,
            semanticLabel: strings.slaWindowLabel,
          ),
          const SizedBox(height: 14),
          Divider(color: tokens.hairline.withValues(alpha: 0.5), height: 1),
          const SizedBox(height: 12),
          _InfoRow(
            key: const Key('ward-office-name'),
            icon: Icons.location_city_rounded,
            label: strings.wardOfficeLabel,
            value: summary.wardOfficeName,
          ),
          const SizedBox(height: 10),
          _InfoRow(
            key: const Key('ward-department-desk'),
            icon: Icons.support_agent_rounded,
            label: strings.departmentDeskLabel,
            value: summary.departmentDesk,
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 44,
            child: Material(
              key: const Key('ward-contact-number'),
              color: tokens.mint,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                onTap: () => _callOrCopyNumber(context, summary.contactNumber),
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.call_rounded,
                        size: 17,
                        color: tokens.accentText,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          '${strings.callOffice} · ${summary.contactNumber}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.accentText,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (summary.isExtended && summary.extensionReason != null) ...[
            const SizedBox(height: 12),
            NsSlaExtensionNoticeCard(
              reason: summary.extensionReason!,
              extendedUntil: widget.timeline.slaExtendedUntil,
            ),
          ],
        ],
      ),
    );
  }

  static (String, NsChipTone, IconData, Color) _badgeMeta({
    required BuildContext context,
    required WardSlaSummary summary,
    required bool isOverdue,
    required AppStrings strings,
  }) {
    final tokens = NsColors.of(context);
    if (summary.isExtended) {
      return (
        strings.slaExtendedBadge,
        NsChipTone.sun,
        Icons.update_rounded,
        tokens.amberText,
      );
    }
    if (summary.isCompleted) {
      return (
        strings.slaCompletedBadge,
        NsChipTone.green,
        Icons.check_circle_outline_rounded,
        tokens.accentText,
      );
    }
    if (isOverdue) {
      return (
        strings.slaOverdueBadge,
        NsChipTone.sun,
        Icons.warning_amber_rounded,
        Theme.of(context).colorScheme.error,
      );
    }
    return (
      strings.slaOnTrackBadge,
      NsChipTone.sky,
      Icons.schedule_rounded,
      tokens.skyText,
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1.5),
          child: Icon(icon, size: 16, color: tokens.muted),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: tokens.muted,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                value,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.32,
                  fontWeight: FontWeight.w600,
                  color: tokens.heading,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SlaMetric extends StatelessWidget {
  const _SlaMetric({
    super.key,
    required this.label,
    required this.value,
    this.highlightColor,
    this.alignEnd = false,
  });

  final String label;
  final String value;
  final Color? highlightColor;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Column(
      crossAxisAlignment: alignEnd
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: tokens.muted,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: highlightColor ?? tokens.heading,
          ),
        ),
      ],
    );
  }
}
