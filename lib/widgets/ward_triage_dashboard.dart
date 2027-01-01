import 'package:material_ui/material_ui.dart';

import '../viewmodel/ward_triage_view_model.dart';
import '../constants/app_strings.dart';
import '../model/civic_report.dart';
import '../view/ward_case_detail_screen.dart';
import '../constants/app_theme.dart';
import 'ns_card.dart';
import 'ns_chip.dart';
import 'ns_route.dart';
import 'ns_shimmer.dart';

/// Shimmer cards that match a triage report card while the ward reports load.
class _TriageSkeletonList extends StatelessWidget {
  const _TriageSkeletonList();

  @override
  Widget build(BuildContext context) {
    return NsShimmer(
      key: const Key('triage-loading'),
      child: Column(
        children: [
          for (var index = 0; index < 3; index++) ...[
            if (index > 0) const SizedBox(height: 10),
            const _TriageCardSkeleton(),
          ],
        ],
      ),
    );
  }
}

class _TriageCardSkeleton extends StatelessWidget {
  const _TriageCardSkeleton();

  @override
  Widget build(BuildContext context) {
    return const NsSkeletonCard(
      radius: 18,
      padding: EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              NsSkeletonBox(width: 32, height: 32, radius: 8),
              SizedBox(width: 10),
              Expanded(child: NsSkeletonLine(widthFactor: 0.55)),
              SizedBox(width: 8),
              NsSkeletonBox(width: 50, height: 20, radius: 10),
            ],
          ),
          SizedBox(height: 12),
          NsSkeletonLine(widthFactor: 0.95, height: 10),
          SizedBox(height: 6),
          NsSkeletonLine(widthFactor: 0.65, height: 10),
          SizedBox(height: 12),
          Row(
            children: [
              NsSkeletonBox(width: 64, height: 20, radius: 10),
              SizedBox(width: 6),
              NsSkeletonBox(width: 64, height: 20, radius: 10),
            ],
          ),
        ],
      ),
    );
  }
}

/// Ward Officer triage dashboard (US-21):
/// - Strictly filtered to the officer's assigned ward.
/// - Sortable by Most Recent, Priority Level, and Citizen Upvotes.
/// - Filterable by Category (Roads, Sanitation, Lighting, Water) and Urgency.
/// - Displays unread badges for newly routed reports.
class WardTriageDashboard extends StatelessWidget {
  const WardTriageDashboard({
    super.key,
    required this.viewModel,
    this.wardLabel,
  });

  final WardTriageViewModel viewModel;
  final String? wardLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;

    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) {
        final emergency = viewModel.emergencyReports;
        final disputed = viewModel.disputedReports;
        final reports = viewModel.filteredReports;
        final unreadCount = viewModel.unreadCount;
        final now = DateTime.now();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (disputed.isNotEmpty) ...[
              Container(
                key: const Key('triage-reopened-banner'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFEA580C).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: const Color(0xFFEA580C),
                    width: 1.5,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.restart_alt_rounded,
                          size: 18,
                          color: Color(0xFFEA580C),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            'Re-opened by citizens (${disputed.length})',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w900,
                              color: tokens.heading,
                            ),
                          ),
                        ),
                        const NsChip(
                          label: '24H WINDOW',
                          tone: NsChipTone.sun,
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Respond, schedule a re-inspection, or escalate within '
                      '24 hours.',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        color: tokens.muted,
                      ),
                    ),
                    const SizedBox(height: 10),
                    for (var i = 0; i < disputed.length; i++) ...[
                      if (i > 0) const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            disputed[i].isDisputeOverdueAt(now)
                                ? Icons.warning_amber_rounded
                                : Icons.schedule_rounded,
                            size: 14,
                            color: disputed[i].isDisputeOverdueAt(now)
                                ? Theme.of(context).colorScheme.error
                                : const Color(0xFFEA580C),
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              disputeCountdownLabel(disputed[i], now),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: disputed[i].isDisputeOverdueAt(now)
                                    ? Theme.of(context).colorScheme.error
                                    : const Color(0xFF9A3412),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      _TriageReportCard(
                        report: disputed[i],
                        unread: viewModel.isUnread(disputed[i].id),
                        strings: strings,
                        onTap: () {
                          viewModel.markRead(disputed[i].id);
                          Navigator.of(context).push(
                            NsPageRoute<void>(
                              builder: (_) => WardCaseDetailScreen(
                                report: disputed[i],
                                viewModel: viewModel,
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            if (emergency.isNotEmpty) ...[
              Container(
                key: const Key('triage-emergency-section'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: tokens.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: tokens.hairline,
                    width: 1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: const Color(0xFFDC2626),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.warning_amber_rounded,
                            size: 17,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Rapid-Response Emergency (${emergency.length})',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w900,
                              color: tokens.heading,
                            ),
                          ),
                        ),
                        const NsChip(
                          label: 'BYPASSED QUEUE',
                          tone: NsChipTone.sun,
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    for (var i = 0; i < emergency.length; i++) ...[
                      if (i > 0) const SizedBox(height: 8),
                      _TriageReportCard(
                        report: emergency[i],
                        unread: viewModel.isUnread(emergency[i].id),
                        strings: strings,
                        onTap: () {
                          viewModel.markRead(emergency[i].id);
                          Navigator.of(context).push(
                            NsPageRoute<void>(
                              builder: (_) => WardCaseDetailScreen(
                                report: emergency[i],
                                viewModel: viewModel,
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            Row(
              children: [
                Expanded(
                  child: Text(
                    wardLabel ??
                        (viewModel.wardNumber == null
                            ? 'Assigned ward queue'
                            : 'Ward ${viewModel.wardNumber} queue'),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: tokens.heading,
                    ),
                  ),
                ),
                if (unreadCount > 0) ...[
                  NsChip(
                    key: const Key('triage-unread-badge'),
                    label: '$unreadCount new',
                    tone: NsChipTone.sun,
                    compact: true,
                  ),
                  const SizedBox(width: 6),
                  TextButton(
                    key: const Key('triage-mark-all-read'),
                    onPressed: viewModel.markAllRead,
                    child: const Text('Mark read'),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            // Sort options
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  Text(
                    'Sort:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: tokens.muted,
                    ),
                  ),
                  const SizedBox(width: 8),
                  for (final sort in WardTriageSort.values) ...[
                    ChoiceChip(
                      key: Key('triage-sort-${sort.name}'),
                      label: Text(sort.label),
                      selected: viewModel.sort == sort,
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onSelected: (_) => viewModel.setSort(sort),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            // Category filter chips
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final cat in WardCategoryFilter.values) ...[
                    FilterChip(
                      key: Key('triage-cat-${cat.name}'),
                      label: Text(cat.label),
                      selected: viewModel.categoryFilter == cat,
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onSelected: (_) => viewModel.setCategoryFilter(cat),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 6),
            // Urgency filter chips
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  FilterChip(
                    key: const Key('triage-priority-all'),
                    label: const Text('All urgencies'),
                    selected: viewModel.priorityFilter == null,
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onSelected: (_) => viewModel.setPriorityFilter(null),
                  ),
                  const SizedBox(width: 6),
                  for (final p in ReportPriority.values.reversed) ...[
                    FilterChip(
                      key: Key('triage-priority-${p.key}'),
                      label: Text(p.label),
                      selected: viewModel.priorityFilter == p,
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onSelected: (selected) =>
                          viewModel.setPriorityFilter(selected ? p : null),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (viewModel.isLoading)
              const _TriageSkeletonList()
            else if (viewModel.error != null)
              NsCard(
                padding: const EdgeInsets.all(16),
                child: Text(
                  viewModel.error!,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: tokens.muted,
                  ),
                ),
              )
            else if (reports.isEmpty)
              NsCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Icon(Icons.inbox_rounded, size: 36, color: tokens.muted),
                    const SizedBox(height: 8),
                    Text(
                      'No matching reports in this ward',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: tokens.heading,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'New citizen reports routed to your ward will appear here automatically.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              )
            else
              for (var i = 0; i < reports.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                _TriageReportCard(
                  report: reports[i],
                  unread: viewModel.isUnread(reports[i].id),
                  strings: strings,
                  onTap: () {
                    viewModel.markRead(reports[i].id);
                    Navigator.of(context).push(
                      NsPageRoute<void>(
                        builder: (_) => WardCaseDetailScreen(
                          report: reports[i],
                          viewModel: viewModel,
                        ),
                      ),
                    );
                  },
                ),
              ],
          ],
        );
      },
    );
  }
}

/// Ward Priority tab: reports that need a quick look, re-opened reports first,
/// then High and Critical priority reports. It uses the same live ward stream
/// as the Reports tab, so a new priority report appears here on its own.
class WardPriorityDashboard extends StatelessWidget {
  const WardPriorityDashboard({super.key, required this.viewModel});

  final WardTriageViewModel viewModel;

  void _openCase(BuildContext context, SubmittedReport report) {
    viewModel.markRead(report.id);
    Navigator.of(context).push(
      NsPageRoute<void>(
        builder: (_) =>
            WardCaseDetailScreen(report: report, viewModel: viewModel),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;

    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) {
        final emergency = viewModel.emergencyReports;
        final disputed = viewModel.disputedReports;
        final high = [
          for (final report in viewModel.highPriorityReports)
            if (!report.isDisputed && !report.isEmergency) report,
        ];
        final now = DateTime.now();

        if (viewModel.isLoading) return const _TriageSkeletonList();
        if (viewModel.error != null) {
          return NsCard(
            padding: const EdgeInsets.all(16),
            child: Text(
              viewModel.error!,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: tokens.muted,
              ),
            ),
          );
        }
        if (emergency.isEmpty && disputed.isEmpty && high.isEmpty) {
          return NsCard(
            key: const Key('priority-empty'),
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Icon(Icons.bolt_rounded, size: 36, color: tokens.muted),
                const SizedBox(height: 8),
                Text(
                  'No priority reports right now',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: tokens.heading,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Re-opened reports and High or Critical reports from your '
                  'ward will appear here automatically.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.muted,
                  ),
                ),
              ],
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (emergency.isNotEmpty) ...[
              Container(
                key: const Key('priority-emergency-section'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: tokens.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: tokens.hairline,
                    width: 1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: const Color(0xFFDC2626),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.warning_amber_rounded,
                            size: 17,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Rapid-Response Emergency (${emergency.length})',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w900,
                              color: tokens.heading,
                            ),
                          ),
                        ),
                        const NsChip(
                          label: 'BYPASSED QUEUE',
                          tone: NsChipTone.sun,
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    for (var i = 0; i < emergency.length; i++) ...[
                      if (i > 0) const SizedBox(height: 8),
                      _TriageReportCard(
                        report: emergency[i],
                        unread: viewModel.isUnread(emergency[i].id),
                        strings: strings,
                        onTap: () => _openCase(context, emergency[i]),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            if (disputed.isNotEmpty) ...[
              Container(
                key: const Key('priority-reopened-section'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFEA580C).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: const Color(0xFFEA580C),
                    width: 1.5,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.restart_alt_rounded,
                          size: 18,
                          color: Color(0xFFEA580C),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            'Re-opened by citizens (${disputed.length})',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w900,
                              color: tokens.heading,
                            ),
                          ),
                        ),
                        const NsChip(
                          label: '24H WINDOW',
                          tone: NsChipTone.sun,
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    for (var i = 0; i < disputed.length; i++) ...[
                      if (i > 0) const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            disputed[i].isDisputeOverdueAt(now)
                                ? Icons.warning_amber_rounded
                                : Icons.schedule_rounded,
                            size: 14,
                            color: disputed[i].isDisputeOverdueAt(now)
                                ? Theme.of(context).colorScheme.error
                                : const Color(0xFFEA580C),
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              disputeCountdownLabel(disputed[i], now),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: disputed[i].isDisputeOverdueAt(now)
                                    ? Theme.of(context).colorScheme.error
                                    : const Color(0xFF9A3412),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      _TriageReportCard(
                        report: disputed[i],
                        unread: viewModel.isUnread(disputed[i].id),
                        strings: strings,
                        onTap: () => _openCase(context, disputed[i]),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            if (high.isNotEmpty) ...[
              Container(
                key: const Key('priority-high-section'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: tokens.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: tokens.hairline,
                    width: 1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.bolt_rounded,
                          size: 18,
                          color: Color(0xFFDC2626),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            'High and Critical priority (${high.length})',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFFDC2626),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    for (var i = 0; i < high.length; i++) ...[
                      if (i > 0) const SizedBox(height: 8),
                      _TriageReportCard(
                        report: high[i],
                        unread: viewModel.isUnread(high[i].id),
                        strings: strings,
                        onTap: () => _openCase(context, high[i]),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Countdown shown on the orange re-opened banner and on the case detail.
String disputeCountdownLabel(SubmittedReport report, DateTime now) {
  if (report.hasOfficerResponse) {
    return 'Reply sent · schedule a re-inspection or escalate';
  }
  final deadline = report.disputeDeadline;
  if (deadline == null) return 'Respond within 24 hours';
  final left = deadline.difference(now);
  if (left.isNegative) {
    final over = -left;
    return over.inHours >= 1
        ? 'Overdue by ${over.inHours}h'
        : 'Overdue by ${over.inMinutes}m';
  }
  final hours = left.inHours;
  final minutes = left.inMinutes.remainder(60);
  return hours >= 1
      ? 'Respond within ${hours}h ${minutes}m'
      : 'Respond within ${minutes}m';
}

class _TriageReportCard extends StatelessWidget {
  const _TriageReportCard({
    required this.report,
    required this.unread,
    required this.strings,
    required this.onTap,
  });

  final SubmittedReport report;
  final bool unread;
  final AppStrings strings;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key('triage-report-${report.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: NsCard(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                clipBehavior: Clip.none,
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
                  if (unread)
                    Positioned(
                      top: -3,
                      right: -3,
                      child: Container(
                        key: Key('triage-unread-dot-${report.id}'),
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primary,
                          shape: BoxShape.circle,
                          border: Border.all(color: tokens.surface, width: 1.5),
                        ),
                      ),
                    ),
                ],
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
                        const SizedBox(width: 6),
                        NsChip(
                          label: report.priority.label,
                          tone: reportPriorityTone(report.priority),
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
                    if (report.quickTags.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final tag in report.quickTags)
                            NsChip(
                              label: tag,
                              tone:
                                  (ReportQuickTag.fromValue(tag)
                                          ?.flagsHighPriority ??
                                      false)
                                  ? NsChipTone.sun
                                  : NsChipTone.muted,
                              compact: true,
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(
                          Icons.arrow_upward_rounded,
                          size: 13.5,
                          color: tokens.muted,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${report.upvoteCount}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: tokens.heading,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(
                          Icons.arrow_downward_rounded,
                          size: 13.5,
                          color: tokens.muted,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${report.downvoteCount}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: tokens.heading,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Ward ${report.ward ?? '-'} · ${report.trackingCode}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.muted,
                            ),
                          ),
                        ),
                        if (report.status !=
                            SubmittedReport.statusReported) ...[
                          const SizedBox(width: 6),
                          NsChip(
                            label: caseStatusMeta(report.status).label,
                            tone: caseStatusMeta(report.status).tone,
                            compact: true,
                          ),
                        ],
                      ],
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
}
