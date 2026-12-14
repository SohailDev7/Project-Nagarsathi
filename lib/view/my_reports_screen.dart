import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../constants/app_strings.dart';
import '../constants/app_theme.dart';
import '../model/civic_report.dart';
import '../repo/report_service.dart';
import '../viewmodel/my_reports_view_model.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_mascot.dart';
import '../widgets/ns_route.dart';
import '../widgets/report_actions_sheet.dart';
import '../widgets/report_withdraw_sheet.dart';
import 'edit_report_screen.dart';
import 'report_timeline_screen.dart';

/// The citizen's full report history: every report they filed, filtered by
/// All, Active (Submitted / In Progress) or Resolved/Closed (withdrawn too).
///
/// Each card shows a photo thumbnail, the issue title, category, ward and the
/// live status chip. Pulling down reloads the latest status from the server.
class MyReportsScreen extends StatelessWidget {
  const MyReportsScreen({super.key, this.service});

  /// Overridable for tests so the screen never contacts Firestore.
  final ReportService? service;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<MyReportsViewModel>(
      create: (_) => MyReportsViewModel(service: service)..load(),
      child: const _MyReportsView(),
    );
  }
}

class _MyReportsView extends StatelessWidget {
  const _MyReportsView();

  void _showMessage(BuildContext context, String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _editReport(
    BuildContext context,
    MyReportsViewModel vm,
    SubmittedReport report,
  ) async {
    HapticFeedback.selectionClick();
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => EditReportScreen(report: report)),
    );
    if (saved == true && context.mounted) {
      _showMessage(context, context.l10n.reportEditSaved);
      await vm.load();
    }
  }

  Future<void> _openMenu(
    BuildContext context,
    MyReportsViewModel vm,
    SubmittedReport report,
  ) async {
    HapticFeedback.selectionClick();
    final fresh = await ReportService.instance.fetchReport(report.id) ?? report;
    if (!context.mounted) return;
    final action = await showReportActionsSheet(context, report: fresh);
    if (!context.mounted || action == null) return;

    switch (action) {
      case ReportAction.edit:
        await _editReport(context, vm, fresh);
      case ReportAction.withdraw:
        await _withdraw(context, vm, fresh);
      case ReportAction.restore:
        await _restore(context, vm, fresh);
      case ReportAction.deleteNow:
        await _deleteNow(context, vm, fresh);
      case ReportAction.details:
      case ReportAction.share:
        break;
    }
  }

  Future<void> _withdraw(
    BuildContext context,
    MyReportsViewModel vm,
    SubmittedReport report,
  ) async {
    HapticFeedback.selectionClick();
    if (!report.canEditOrWithdraw) {
      _showMessage(context, context.l10n.reportLockedHint);
      return;
    }
    final choice = await showReportWithdrawSheet(context, report);
    if (choice != ReportWithdrawChoice.withdraw &&
        choice != ReportWithdrawChoice.deleteNow) {
      return;
    }
    if (!context.mounted) return;

    if (choice == ReportWithdrawChoice.deleteNow) {
      await _deleteNow(context, vm, report);
      return;
    }

    final status = await vm.withdraw(report);
    if (!context.mounted) return;
    _showMessage(context, switch (status) {
      MyReportsResult.done => context.l10n.reportWithdrawn,
      MyReportsResult.locked => context.l10n.reportLockedHint,
      MyReportsResult.failed => context.l10n.reportWithdrawFailed,
    });
  }

  Future<void> _restore(
    BuildContext context,
    MyReportsViewModel vm,
    SubmittedReport report,
  ) async {
    HapticFeedback.selectionClick();
    final status = await vm.restore(report);
    if (!context.mounted) return;
    _showMessage(context, switch (status) {
      MyReportsResult.done => context.l10n.reportRestored,
      MyReportsResult.locked => context.l10n.reportLockedHint,
      MyReportsResult.failed => context.l10n.reportRestoreFailed,
    });
  }

  Future<void> _deleteNow(
    BuildContext context,
    MyReportsViewModel vm,
    SubmittedReport report,
  ) async {
    HapticFeedback.selectionClick();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.l10n.reportDeleteNow),
        content: Text(context.l10n.reportDeleteNowHint),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(context.l10n.reportDeleteNow),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final status = await vm.delete(report);
    if (!context.mounted) return;
    _showMessage(context, switch (status) {
      MyReportsResult.done => context.l10n.reportDeleted,
      MyReportsResult.locked => context.l10n.reportLockedHint,
      MyReportsResult.failed => context.l10n.reportDeleteFailed,
    });
  }

  void _openTimeline(BuildContext context, SubmittedReport report) {
    HapticFeedback.selectionClick();
    final rawTitle = report.description.trim();
    final title = rawTitle.isEmpty
        ? report.category.label(context.l10n)
        : rawTitle;
    final ward = report.ward;
    Navigator.of(context).push(
      NsPageRoute<void>(
        builder: (_) => ReportTimelineScreen(
          reportId: report.id,
          initialTitle: title,
          initialWard: ward == null ? null : 'Ward $ward',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final vm = context.watch<MyReportsViewModel>();

    return Scaffold(
      appBar: AppBar(title: Text(strings.myReports)),
      body: NsBackground(
        child: SafeArea(
          top: false,
          child: RefreshIndicator(
            color: AppColors.primary,
            onRefresh: vm.load,
            child: ListView(
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                _FilterBar(selected: vm.filter, onSelect: vm.setFilter),
                const SizedBox(height: 14),
                if (vm.loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (vm.visibleReports.isEmpty)
                  _EmptyState(filter: vm.filter)
                else
                  for (final report in vm.visibleReports) ...[
                    _ReportCard(
                      report: report,
                      busy: vm.busyReportId == report.id,
                      onTap: () => _openTimeline(context, report),
                      onMenu: report.canEditOrWithdraw || report.canRestore
                          ? () => _openMenu(context, vm, report)
                          : null,
                    ),
                    const SizedBox(height: 10),
                  ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.selected, required this.onSelect});

  final MyReportsFilter selected;
  final ValueChanged<MyReportsFilter> onSelect;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final options = <(MyReportsFilter, String)>[
      (MyReportsFilter.all, strings.myReportsFilterAll),
      (MyReportsFilter.active, strings.myReportsFilterActive),
      (MyReportsFilter.resolved, strings.myReportsFilterResolved),
      (MyReportsFilter.closed, strings.myReportsFilterClosed),
    ];

    return Row(
      children: [
        for (var index = 0; index < options.length; index++) ...[
          if (index > 0) const SizedBox(width: 6),
          Expanded(
            child: _FilterTab(
              key: Key('my-reports-filter-${options[index].$1.name}'),
              label: options[index].$2,
              selected: selected == options[index].$1,
              onTap: () {
                HapticFeedback.selectionClick();
                onSelect(options[index].$1);
              },
            ),
          ),
        ],
      ],
    );
  }
}

class _FilterTab extends StatelessWidget {
  const _FilterTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? tokens.heading : tokens.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: tokens.hairline, width: 1),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: selected ? tokens.background : tokens.ink,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({
    required this.report,
    required this.busy,
    required this.onTap,
    required this.onMenu,
  });

  final SubmittedReport report;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback? onMenu;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final photo = report.thumbnailUrl ?? report.photoUrl;
    final description = report.description.trim();
    final title = description.isEmpty
        ? report.category.label(strings)
        : description;
    final place = report.ward == null ? null : 'Ward ${report.ward}';
    final meta = [report.category.label(strings), ?place].join(' · ');
    final (statusLabel, statusTone) = _statusStyle(report.status, strings);

    return Material(
      key: Key('my-report-${report.id}'),
      color: tokens.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: tokens.hairline, width: 1),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 62,
                  height: 62,
                  child: photo == null || photo.isEmpty
                      ? _PhotoFallback(icon: report.category.icon)
                      : Image.network(
                          photo,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              _PhotoFallback(icon: report.category.icon),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                        color: tokens.heading,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: tokens.muted,
                      ),
                    ),
                    const SizedBox(height: 7),
                    NsChip(label: statusLabel, tone: statusTone, compact: true),
                  ],
                ),
              ),
              if (onMenu != null)
                _MenuButton(busy: busy, onPressed: onMenu!)
              else
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: tokens.muted,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PhotoFallback extends StatelessWidget {
  const _PhotoFallback({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return DecoratedBox(
      decoration: BoxDecoration(color: tokens.surfaceSoft),
      child: Icon(icon, size: 22, color: tokens.heading),
    );
  }
}

class _MenuButton extends StatelessWidget {
  const _MenuButton({required this.busy, required this.onPressed});

  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Material(
      color: Colors.transparent,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: busy ? null : onPressed,
        child: SizedBox(
          width: 32,
          height: 32,
          child: busy
              ? Padding(
                  padding: const EdgeInsets.all(9),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: tokens.accentText,
                  ),
                )
              : Icon(Icons.more_horiz_rounded, size: 19, color: tokens.muted),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.filter});

  final MyReportsFilter filter;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.hairline, width: 1),
      ),
      child: Row(
        children: [
          const NsMascot(
            size: 46,
            mood: NsMascotMood.curious,
            look: Offset(0, 0.2),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  filter == MyReportsFilter.all
                      ? strings.profileActivityEmptyTitle
                      : strings.myReportsEmpty,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                    color: tokens.heading,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  strings.profileActivityEmptyBody,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    fontWeight: FontWeight.w500,
                    color: tokens.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

(String, NsChipTone) _statusStyle(String status, AppStrings strings) {
  return switch (status) {
    SubmittedReport.statusPending => (
      strings.reportStatusPending,
      NsChipTone.muted,
    ),
    SubmittedReport.statusUnderReview => (
      strings.reportStatusUnderReview,
      NsChipTone.sky,
    ),
    SubmittedReport.statusAssigned => (
      strings.reportStatusAssigned,
      NsChipTone.sky,
    ),
    SubmittedReport.statusAccepted => (
      strings.reportStatusAccepted,
      NsChipTone.green,
    ),
    SubmittedReport.statusResolved => (
      strings.reportStatusResolved,
      NsChipTone.green,
    ),
    SubmittedReport.statusRejected => (
      strings.reportStatusRejected,
      NsChipTone.sun,
    ),
    SubmittedReport.statusCancelled => (
      strings.reportStatusCancelled,
      NsChipTone.muted,
    ),
    _ => (strings.reportStatusSubmitted, NsChipTone.sun),
  };
}
