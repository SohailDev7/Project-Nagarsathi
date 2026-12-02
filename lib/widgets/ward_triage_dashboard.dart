import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../models/civic_report.dart';
import '../services/ward_triage_service.dart';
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
    required this.controller,
    this.wardLabel,
  });

  final WardTriageController controller;
  final String? wardLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final reports = controller.filteredReports;
        final unreadCount = controller.unreadCount;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    wardLabel ??
                        (controller.wardNumber == null
                            ? 'Assigned ward queue'
                            : 'Ward ${controller.wardNumber} queue'),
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
                    onPressed: controller.markAllRead,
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
                      selected: controller.sort == sort,
                      onSelected: (_) => controller.setSort(sort),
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
                      selected: controller.categoryFilter == cat,
                      onSelected: (_) => controller.setCategoryFilter(cat),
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
                    selected: controller.priorityFilter == null,
                    onSelected: (_) => controller.setPriorityFilter(null),
                  ),
                  const SizedBox(width: 6),
                  for (final p in ReportPriority.values.reversed) ...[
                    FilterChip(
                      key: Key('triage-priority-${p.key}'),
                      label: Text(p.label),
                      selected: controller.priorityFilter == p,
                      onSelected: (selected) =>
                          controller.setPriorityFilter(selected ? p : null),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (controller.isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (controller.error != null)
              NsCard(
                padding: const EdgeInsets.all(16),
                child: Text(
                  controller.error!,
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
                    Icon(
                      Icons.inbox_rounded,
                      size: 36,
                      color: tokens.muted,
                    ),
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
                  unread: controller.isUnread(reports[i].id),
                  strings: strings,
                  onTap: () {
                    controller.markRead(reports[i].id);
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
    SubmittedReport report,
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
      builder: (_) => SafeArea(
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
              Text(
                'Tracking ID: ${report.trackingCode} · Ward ${report.ward ?? '-'}',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.muted,
                ),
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
            ],
          ),
        ),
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

NsChipTone _priorityTone(ReportPriority priority) => switch (priority) {
  ReportPriority.critical => NsChipTone.sun,
  ReportPriority.high => NsChipTone.sun,
  ReportPriority.medium => NsChipTone.sky,
  ReportPriority.low => NsChipTone.green,
};
