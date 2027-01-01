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
import '../widgets/ns_shimmer.dart';
import '../widgets/report_actions_sheet.dart';
import '../widgets/report_withdraw_sheet.dart';
import 'edit_report_screen.dart';
import 'reopen_report_screen.dart';
import 'report_timeline_screen.dart';
import 'resolved_report_screen.dart';

/// The citizen's full report history: every report they filed, filtered by
/// All, Active (Submitted / In Progress), Resolved or Closed (withdrawn).
///
/// A summary strip counts the reports, a segmented control filters them, and
/// each card shows a photo thumbnail, the issue title, category, ward, status
/// chip and when it was filed. Pulling down reloads the latest status.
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
    final action = await showReportActionsSheet(
      context,
      report: fresh,
      showResolution: fresh.isResolved,
      showTimeline: true,
    );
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
      case ReportAction.reopen:
        await _reopen(context, vm, fresh);
      case ReportAction.viewResolution:
        if (fresh.isResolved) {
          await Navigator.of(context).push(
            NsPageRoute<void>(
              builder: (_) => ResolvedReportScreen(
                report: fresh,
                canReopen: fresh.canReopen,
              ),
            ),
          );
          if (context.mounted) await vm.load();
        }
      case ReportAction.viewTimeline:
        final rawTitle = fresh.description.trim();
        final title = rawTitle.isEmpty
            ? fresh.category.label(context.l10n)
            : rawTitle;
        await Navigator.of(context).push(
          NsPageRoute<void>(
            builder: (_) => ReportTimelineScreen(
              reportId: fresh.id,
              initialTitle: title,
              initialWard: fresh.ward == null ? null : 'Ward ${fresh.ward}',
              initialTrackingCode: fresh.trackingCode,
            ),
          ),
        );
        if (context.mounted) await vm.load();
      case ReportAction.details:
      case ReportAction.share:
      case ReportAction.notifyMe:
      case ReportAction.stopNotify:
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

  Future<void> _reopen(
    BuildContext context,
    MyReportsViewModel vm,
    SubmittedReport report,
  ) async {
    HapticFeedback.selectionClick();
    if (!report.canReopen) {
      _showMessage(
        context,
        report.wasReopened
            ? context.l10n.reportReopenOnceOnly
            : context.l10n.reportReopenExpired,
      );
      return;
    }
    final reopened = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => ReopenReportScreen(report: report)),
    );
    if (reopened == true && context.mounted) {
      _showMessage(context, context.l10n.reportReopened);
      await vm.load();
    }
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

  Future<void> _openTimeline(
    BuildContext context,
    MyReportsViewModel vm,
    SubmittedReport report,
  ) async {
    HapticFeedback.selectionClick();
    if (report.isResolved) {
      await Navigator.of(context).push(
        NsPageRoute<void>(
          builder: (_) =>
              ResolvedReportScreen(report: report, canReopen: report.canReopen),
        ),
      );
      await vm.load();
      return;
    }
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
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Scaffold(
      appBar: AppBar(title: Text(strings.myReports)),
      body: NsBackground(
        child: SafeArea(
          top: false,
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              final metrics = notification.metrics;
              if (notification.depth == 0 &&
                  metrics.maxScrollExtent > 0 &&
                  metrics.pixels >= metrics.maxScrollExtent - 300) {
                vm.loadMore();
              }
              return false;
            },
            child: RefreshIndicator(
              color: AppColors.primary,
              onRefresh: vm.refresh,
              child: ListView(
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 32),
                children: [
                  _SummaryCard(
                    total: vm.reports.length,
                    active: vm.activeCount,
                    resolved: vm.resolvedCount,
                    subtitle: strings.myReportsSubtitle,
                  ),
                  const SizedBox(height: 16),
                  _FilterBar(
                    selected: vm.filter,
                    onSelect: vm.setFilter,
                    animate: !reduceMotion,
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerRight,
                    child: _SortMenu(
                      selected: vm.sort,
                      onSelect: vm.setSort,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (vm.loading)
                    const _LoadingList()
                  else
                    AnimatedSwitcher(
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, 0.02),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                      ),
                      child: vm.visibleReports.isEmpty
                          ? _EmptyState(
                              key: ValueKey('empty-${vm.filter.name}'),
                              filter: vm.filter,
                            )
                          : Column(
                              key: ValueKey(
                                'list-${vm.filter.name}-${vm.sort.name}',
                              ),
                              children: [
                                for (final report in vm.visibleReports) ...[
                                  _ReportCard(
                                    report: report,
                                    busy: vm.busyReportId == report.id,
                                    onTap: () =>
                                        _openTimeline(context, vm, report),
                                    onMenu:
                                        report.canEditOrWithdraw ||
                                            report.canRestore ||
                                            report.canReopen
                                        ? () => _openMenu(context, vm, report)
                                        : null,
                                  ),
                                  const SizedBox(height: 10),
                                ],
                                if (vm.loadingMore)
                                  Padding(
                                    key: const Key('my-reports-loading-more'),
                                    padding: const EdgeInsets.only(
                                      top: 6,
                                      bottom: 4,
                                    ),
                                    child: SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Mint summary strip: three counts and a thin bar showing the share of
/// reports a ward has resolved.
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.total,
    required this.active,
    required this.resolved,
    required this.subtitle,
  });

  final int total;
  final int active;
  final int resolved;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    // The bar compares resolved reports with the reports still open, so
    // withdrawn reports do not change it.
    final open = active + resolved;
    final share = open == 0 ? 0.0 : resolved / open;

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: tokens.mint,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.hairline, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _Stat(value: total, label: strings.myReportsFilterAll),
              _StatDivider(color: tokens.heading.withValues(alpha: 0.18)),
              _Stat(value: active, label: strings.myReportsFilterActive),
              _StatDivider(color: tokens.heading.withValues(alpha: 0.18)),
              _Stat(value: resolved, label: strings.reportStatusResolved),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: SizedBox(
              height: 6,
              width: double.infinity,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (share > 0)
                    Expanded(
                      flex: (share * 1000).round(),
                      child: ColoredBox(color: tokens.accentText),
                    ),
                  if (share < 1)
                    Expanded(
                      flex: 1000 - (share * 1000).round(),
                      child: ColoredBox(
                        color: tokens.heading.withValues(alpha: 0.14),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: tokens.heading.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$value',
            maxLines: 1,
            style: TextStyle(
              fontSize: 26,
              height: 1.05,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.8,
              color: tokens.heading,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.1,
                color: tokens.heading.withValues(alpha: 0.65),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatDivider extends StatelessWidget {
  const _StatDivider({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 30,
      margin: const EdgeInsets.symmetric(horizontal: 12),
      color: color,
    );
  }
}

/// Four equal segments in one track, with a sliding pill on the selection.
class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.selected,
    required this.onSelect,
    required this.animate,
  });

  final MyReportsFilter selected;
  final ValueChanged<MyReportsFilter> onSelect;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final options = <(MyReportsFilter, String)>[
      (MyReportsFilter.all, strings.myReportsFilterAll),
      (MyReportsFilter.active, strings.myReportsFilterActive),
      (MyReportsFilter.resolved, strings.myReportsFilterResolved),
      (MyReportsFilter.closed, strings.myReportsFilterClosed),
    ];
    final index = options.indexWhere((option) => option.$1 == selected);

    return Container(
      height: 42,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.hairline, width: 1),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final segment = constraints.maxWidth / options.length;

          return Stack(
            children: [
              AnimatedPositioned(
                duration: animate
                    ? const Duration(milliseconds: 220)
                    : Duration.zero,
                curve: Curves.easeOutCubic,
                left: segment * index,
                top: 0,
                bottom: 0,
                width: segment,
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 1),
                  decoration: BoxDecoration(
                    color: tokens.heading,
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final option in options)
                    Expanded(
                      child: _Segment(
                        key: Key('my-reports-filter-${option.$1.name}'),
                        label: option.$2,
                        selected: option.$1 == selected,
                        onTap: () {
                          if (option.$1 == selected) return;
                          HapticFeedback.selectionClick();
                          onSelect(option.$1);
                        },
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Compact sort control: a pill that opens a menu with the three orders.
class _SortMenu extends StatelessWidget {
  const _SortMenu({required this.selected, required this.onSelect});

  final MyReportsSort selected;
  final ValueChanged<MyReportsSort> onSelect;

  String _label(BuildContext context, MyReportsSort sort) {
    final strings = context.l10n;
    return switch (sort) {
      MyReportsSort.newest => strings.myReportsSortNewest,
      MyReportsSort.oldest => strings.myReportsSortOldest,
      MyReportsSort.recentlyUpdated => strings.myReportsSortUpdated,
    };
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;

    return PopupMenuButton<MyReportsSort>(
      key: const Key('my-reports-sort-button'),
      tooltip: strings.myReportsSort,
      initialValue: selected,
      onSelected: (sort) {
        if (sort == selected) return;
        HapticFeedback.selectionClick();
        onSelect(sort);
      },
      color: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: tokens.hairline, width: 1),
      ),
      itemBuilder: (context) => [
        for (final sort in MyReportsSort.values)
          PopupMenuItem<MyReportsSort>(
            key: Key('my-reports-sort-${sort.name}'),
            value: sort,
            height: 42,
            child: Row(
              children: [
                Icon(
                  sort == selected
                      ? Icons.check_circle_rounded
                      : Icons.circle_outlined,
                  size: 18,
                  color: sort == selected ? tokens.accentText : tokens.muted,
                ),
                const SizedBox(width: 10),
                Text(
                  _label(context, sort),
                  style: TextStyle(
                    fontFamily: 'Geist',
                    fontSize: 13.5,
                    fontWeight: sort == selected
                        ? FontWeight.w800
                        : FontWeight.w600,
                    color: tokens.heading,
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: tokens.hairline, width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.swap_vert_rounded, size: 16, color: tokens.muted),
            const SizedBox(width: 6),
            Text(
              _label(context, selected),
              style: TextStyle(
                fontFamily: 'Geist',
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: tokens.heading,
              ),
            ),
            const SizedBox(width: 2),
            Icon(Icons.expand_more_rounded, size: 18, color: tokens.muted),
          ],
        ),
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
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

    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(11),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 180),
                  style: TextStyle(
                    fontFamily: 'Geist',
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    letterSpacing: -0.1,
                    color: selected ? tokens.surface : tokens.muted,
                  ),
                  child: Text(label, maxLines: 1),
                ),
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
    final (statusLabel, statusTone) = report.isMerged
        ? (
            report.mergedIntoCode == null
                ? 'Merged'
                : 'Merged · ${report.mergedIntoCode}',
            NsChipTone.muted,
          )
        : report.isFlaggedSpam
        ? (
            report.isDisputePending
                ? 'Hidden · dispute pending'
                : 'Hidden · flagged',
            NsChipTone.sun,
          )
        : _statusStyle(report.status, strings);

    return Material(
      key: Key('my-report-${report.id}'),
      color: tokens.surface,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tokens.hairline, width: 1),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Thumbnail(
                photo: photo,
                icon: report.category.icon,
                tokens: tokens,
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
                        height: 1.25,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.25,
                        color: tokens.heading,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.muted,
                      ),
                    ),
                    const SizedBox(height: 9),
                    Row(
                      children: [
                        NsChip(
                          label: statusLabel,
                          tone: statusTone,
                          compact: true,
                        ),
                        const Spacer(),
                        Text(
                          _relativeTime(report.createdAt),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: tokens.muted,
                          ),
                        ),
                        if (onMenu != null) ...[
                          const SizedBox(width: 4),
                          _MenuButton(busy: busy, onPressed: onMenu!),
                        ] else
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                            color: tokens.muted,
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

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({
    required this.photo,
    required this.icon,
    required this.tokens,
  });

  final String? photo;
  final IconData icon;
  final NsColors tokens;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 72,
      height: 72,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox.expand(
              child: photo == null || photo!.isEmpty
                  ? _PhotoFallback(icon: icon, tokens: tokens)
                  : Image.network(
                      photo!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          _PhotoFallback(icon: icon, tokens: tokens),
                    ),
            ),
          ),
          Positioned(
            right: -3,
            bottom: -3,
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: tokens.surface,
                shape: BoxShape.circle,
                border: Border.all(color: tokens.hairline, width: 1),
              ),
              child: Icon(icon, size: 13, color: tokens.heading),
            ),
          ),
        ],
      ),
    );
  }
}

class _PhotoFallback extends StatelessWidget {
  const _PhotoFallback({required this.icon, required this.tokens});

  final IconData icon;
  final NsColors tokens;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(color: tokens.surfaceSoft),
      child: Icon(icon, size: 24, color: tokens.heading),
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

/// Three shimmer cards that match a report row while the list loads.
class _LoadingList extends StatelessWidget {
  const _LoadingList();

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return NsShimmer(
      key: const Key('my-reports-loading'),
      child: Column(
        children: [
          for (var index = 0; index < 3; index++) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: tokens.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: tokens.hairline, width: 1),
              ),
              child: Row(
                children: [
                  const NsSkeletonBox(width: 72, height: 72, radius: 16),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Bar(widthFactor: 0.85, tokens: tokens),
                        const SizedBox(height: 8),
                        _Bar(widthFactor: 0.5, tokens: tokens),
                        const SizedBox(height: 12),
                        _Bar(widthFactor: 0.3, tokens: tokens, height: 16),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.widthFactor,
    required this.tokens,
    this.height = 10,
  });

  final double widthFactor;
  final NsColors tokens;
  final double height;

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      alignment: Alignment.centerLeft,
      widthFactor: widthFactor,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: tokens.surfaceSoft,
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({super.key, required this.filter});

  final MyReportsFilter filter;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final title = switch (filter) {
      MyReportsFilter.all => strings.myReportsEmptyTitle,
      MyReportsFilter.active => strings.myReportsFilterActive,
      MyReportsFilter.resolved => strings.myReportsFilterResolved,
      MyReportsFilter.closed => strings.myReportsFilterClosed,
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(22, 26, 22, 26),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.hairline, width: 1),
      ),
      child: Column(
        children: [
          const NsMascot(
            size: 76,
            mood: NsMascotMood.curious,
            look: Offset(0, 0.2),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: tokens.heading,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            filter == MyReportsFilter.all
                ? strings.myReportsEmptyBody
                : strings.myReportsEmpty,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.45,
              fontWeight: FontWeight.w600,
              color: tokens.muted,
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
    SubmittedReport.statusResolvedPending => (
      'Awaiting approval',
      NsChipTone.sky,
    ),
    SubmittedReport.statusResolved => (
      strings.reportStatusResolved,
      NsChipTone.green,
    ),
    SubmittedReport.statusDisputed => (
      strings.reportStatusDisputed,
      NsChipTone.sun,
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

String _relativeTime(DateTime time) {
  final diff = DateTime.now().difference(time);
  if (diff.inMinutes < 1) return 'now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m';
  if (diff.inHours < 24) return '${diff.inHours}h';
  if (diff.inDays < 7) return '${diff.inDays}d';
  return '${time.day}/${time.month}';
}
