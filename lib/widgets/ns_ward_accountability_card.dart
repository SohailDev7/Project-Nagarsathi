import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/app_strings.dart';
import '../constants/app_theme.dart';
import '../model/report_timeline.dart';
import '../model/ward_sla.dart';
import 'ns_card.dart';
import 'ns_chip.dart';

/// Displays the accountable ward office, department desk, contact number,
/// standard SLA response window, dynamic countdown, and any formal SLA
/// extension notice on the citizen report view (US-29).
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

    final (badgeLabel, badgeTone, badgeIcon) = _badgeMeta(
      summary: summary,
      isOverdue: isOverdue,
      strings: strings,
    );

    return NsCard(
      key: const Key('ward-accountability-card'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.account_balance_rounded,
                size: 17,
                color: tokens.accentText,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  strings.wardAccountabilityTitle,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w900,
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
          const SizedBox(height: 12),
          _InfoRow(
            key: const Key('ward-office-name'),
            icon: Icons.location_city_rounded,
            label: strings.wardOfficeLabel,
            value: summary.wardOfficeName,
          ),
          const SizedBox(height: 8),
          _InfoRow(
            key: const Key('ward-department-desk'),
            icon: Icons.support_agent_rounded,
            label: strings.departmentDeskLabel,
            value: summary.departmentDesk,
          ),
          const SizedBox(height: 8),
          _InfoRow(
            key: const Key('ward-contact-number'),
            icon: Icons.call_rounded,
            label: strings.contactOfficeLabel,
            value: summary.contactNumber,
            onTap: () => _callOrCopyNumber(context, summary.contactNumber),
          ),
          const SizedBox(height: 10),
          Divider(color: tokens.hairline, height: 1),
          const SizedBox(height: 10),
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
                    highlightColor: isOverdue
                        ? Theme.of(context).colorScheme.error
                        : (summary.isExtended
                              ? const Color(0xFFB45309)
                              : tokens.accentText),
                  ),
                ),
              ],
            ],
          ),
          if (summary.isExtended && summary.extensionReason != null) ...[
            const SizedBox(height: 10),
            Container(
              key: const Key('sla-extension-notice'),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: tokens.surfaceSoft,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: tokens.hairline, width: 1),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.slaExtensionNoticeLabel,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      color: tokens.heading,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    summary.extensionReason!,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: tokens.ink,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  static (String, NsChipTone, IconData) _badgeMeta({
    required WardSlaSummary summary,
    required bool isOverdue,
    required AppStrings strings,
  }) {
    if (summary.isExtended) {
      return (
        strings.slaExtendedBadge,
        NsChipTone.sun,
        Icons.update_rounded,
      );
    }
    if (summary.isCompleted) {
      return (
        strings.slaCompletedBadge,
        NsChipTone.green,
        Icons.check_circle_outline_rounded,
      );
    }
    if (isOverdue) {
      return (
        strings.slaOverdueBadge,
        NsChipTone.sun,
        Icons.warning_amber_rounded,
      );
    }
    return (
      strings.slaOnTrackBadge,
      NsChipTone.sky,
      Icons.schedule_rounded,
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1.5),
          child: Icon(icon, size: 15, color: tokens.muted),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: tokens.muted,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                value,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.3,
                  fontWeight: FontWeight.w800,
                  color: onTap != null ? tokens.accentText : tokens.heading,
                  decoration: onTap != null
                      ? TextDecoration.underline
                      : TextDecoration.none,
                ),
              ),
            ],
          ),
        ),
      ],
    );

    if (onTap == null) return row;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: row,
      ),
    );
  }
}

class _SlaMetric extends StatelessWidget {
  const _SlaMetric({
    super.key,
    required this.label,
    required this.value,
    this.highlightColor,
  });

  final String label;
  final String value;
  final Color? highlightColor;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: tokens.muted,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w900,
            color: highlightColor ?? tokens.heading,
          ),
        ),
      ],
    );
  }
}
