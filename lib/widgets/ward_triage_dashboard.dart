import 'package:material_ui/material_ui.dart';

import '../features/staff/view_models/ward_triage_view_model.dart';
import '../l10n/app_strings.dart';
import '../models/civic_report.dart';
import '../theme/app_theme.dart';
import 'ns_card.dart';
import 'ns_chip.dart';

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
        final reports = viewModel.filteredReports;
        final unreadCount = viewModel.unreadCount;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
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
                      fontWeight: FontWeight.w900,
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
                    onSelected: (_) => viewModel.setPriorityFilter(null),
                  ),
                  const SizedBox(width: 6),
                  for (final p in ReportPriority.values.reversed) ...[
                    FilterChip(
                      key: Key('triage-priority-${p.key}'),
                      label: Text(p.label),
                      selected: viewModel.priorityFilter == p,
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
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: CircularProgressIndicator()),
              )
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
                    _showDetail(context, reports[i], strings);
                  },
                ),
              ],
          ],
        );
      },
    );
  }

  void _showDetail(
    BuildContext context,
    SubmittedReport initialReport,
    AppStrings strings,
  ) {
    final tokens = NsColors.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: tokens.surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) => ListenableBuilder(
        listenable: viewModel,
        builder: (context, _) {
          final report = viewModel.filteredReports.firstWhere(
            (r) => r.id == initialReport.id,
            orElse: () => initialReport,
          );
          final updating = viewModel.isUpdating(report.id);
          final statusMeta = _statusMeta(report.status);
          final nextAction = _nextTriageAction(report.status);

          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        report.category.icon,
                        size: 24,
                        color: tokens.accentText,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          report.category.label(strings),
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            color: tokens.heading,
                          ),
                        ),
                      ),
                      NsChip(
                        label: report.priority.label,
                        tone: _priorityTone(report.priority),
                        compact: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Tracking ID: ${report.trackingCode} · Ward ${report.ward ?? '-'}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.muted,
                          ),
                        ),
                      ),
                      NsChip(
                        key: const Key('triage-detail-status'),
                        label: statusMeta.label,
                        tone: statusMeta.tone,
                        compact: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    report.description,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.45,
                      fontWeight: FontWeight.w600,
                      color: tokens.ink,
                    ),
                  ),
                  if (report.photoUrls.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      key: const Key('triage-detail-photos'),
                      height: 112,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: report.photoUrls.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (context, index) => ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Image.network(
                            report.photoUrls[index],
                            width: 148,
                            height: 112,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              width: 148,
                              height: 112,
                              color: tokens.mint,
                              alignment: Alignment.center,
                              child: Icon(
                                Icons.broken_image_outlined,
                                color: tokens.muted,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Icon(
                        Icons.thumb_up_alt_rounded,
                        size: 16,
                        color: tokens.accentText,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${report.upvoteCount} citizen upvotes',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: tokens.heading,
                        ),
                      ),
                      const Spacer(),
                      if (report.locationLabel != null &&
                          report.locationLabel!.isNotEmpty)
                        Flexible(
                          child: Text(
                            report.locationLabel!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: tokens.muted,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (viewModel.actionError != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      viewModel.actionError!,
                      key: const Key('triage-action-error'),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  if (nextAction != null) ...[
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      key: nextAction.buttonKey,
                      onPressed: updating
                          ? null
                          : () async {
                              final ok = await viewModel.updateReportStatus(
                                report.id,
                                nextAction.nextStatus,
                              );
                              if (!context.mounted) return;
                              final messenger = ScaffoldMessenger.of(context);
                              messenger.clearSnackBars();
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    ok
                                        ? nextAction.successMessage
                                        : (viewModel.actionError ??
                                              'Could not update report status.'),
                                  ),
                                ),
                              );
                              if (ok && sheetContext.mounted) {
                                Navigator.of(sheetContext).pop();
                              }
                            },
                      icon: updating
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(nextAction.icon, size: 18),
                      label: Text(nextAction.label),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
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
                          color: AppColors.primary,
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
                              fontWeight: FontWeight.w900,
                              color: tokens.heading,
                            ),
                          ),
                        ),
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
                    Row(
                      children: [
                        Icon(
                          Icons.thumb_up_alt_rounded,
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
                        if (report.status != SubmittedReport.statusReported) ...[
                          const SizedBox(width: 6),
                          NsChip(
                            label: _statusMeta(report.status).label,
                            tone: _statusMeta(report.status).tone,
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

({String label, NsChipTone tone}) _statusMeta(String status) =>
    switch (status) {
      SubmittedReport.statusUnderReview => (
        label: 'Under review',
        tone: NsChipTone.sky,
      ),
      SubmittedReport.statusAssigned => (
        label: 'Assigned',
        tone: NsChipTone.sun,
      ),
      SubmittedReport.statusResolved => (
        label: 'Resolved',
        tone: NsChipTone.green,
      ),
      _ => (label: 'Reported', tone: NsChipTone.muted),
    };

({
  Key buttonKey,
  String nextStatus,
  String label,
  IconData icon,
  String successMessage,
})?
_nextTriageAction(String status) => switch (status) {
  SubmittedReport.statusReported => (
    buttonKey: const Key('triage-approve-btn'),
    nextStatus: SubmittedReport.statusUnderReview,
    label: 'Approve (Under review)',
    icon: Icons.verified_rounded,
    successMessage: 'Report approved and moved to Under review.',
  ),
  SubmittedReport.statusUnderReview => (
    buttonKey: const Key('triage-assign-btn'),
    nextStatus: SubmittedReport.statusAssigned,
    label: 'Assign to field team',
    icon: Icons.engineering_rounded,
    successMessage: 'Report assigned to field team.',
  ),
  SubmittedReport.statusAssigned => (
    buttonKey: const Key('triage-resolve-btn'),
    nextStatus: SubmittedReport.statusResolved,
    label: 'Mark resolved',
    icon: Icons.task_alt_rounded,
    successMessage: 'Report marked as resolved.',
  ),
  _ => null,
};

NsChipTone _priorityTone(ReportPriority priority) => switch (priority) {
  ReportPriority.critical => NsChipTone.sun,
  ReportPriority.high => NsChipTone.sun,
  ReportPriority.medium => NsChipTone.sky,
  ReportPriority.low => NsChipTone.green,
};
