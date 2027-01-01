import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../constants/app_theme.dart';
import '../model/civic_report.dart';

/// A choice made from a report's ⋯ menu.
enum ReportAction {
  details,
  share,
  viewResolution,
  viewTimeline,
  edit,
  withdraw,
  restore,
  deleteNow,
  reopen,
  notifyMe,
  stopNotify,
}

/// Shows the owner's menu for [report] in a clean rounded sheet.
///
/// The sheet keeps only short rows: one row per action, with a quiet header
/// that names the report. Dangerous actions (Withdraw) sit at the bottom in
/// the error colour, away from the read-only rows.
Future<ReportAction?> showReportActionsSheet(
  BuildContext context, {
  required SubmittedReport report,
  bool showDetails = false,
  bool showShare = false,
  bool showResolution = false,
  bool showTimeline = false,
  bool showNotify = false,
  bool isWatching = false,
  bool isMine = true,
}) {
  return showModalBottomSheet<ReportAction>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.42),
    builder: (_) => _ReportActionsSheet(
      report: report,
      showDetails: showDetails,
      showShare: showShare,
      showResolution: showResolution,
      showTimeline: showTimeline,
      showNotify: showNotify,
      isWatching: isWatching,
      isMine: isMine,
    ),
  );
}

class _ReportActionsSheet extends StatelessWidget {
  const _ReportActionsSheet({
    required this.report,
    required this.showDetails,
    required this.showShare,
    required this.showResolution,
    required this.showTimeline,
    required this.showNotify,
    required this.isWatching,
    required this.isMine,
  });

  final SubmittedReport report;
  final bool showDetails;
  final bool showShare;
  final bool showResolution;
  final bool showTimeline;
  final bool showNotify;
  final bool isWatching;
  final bool isMine;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final editable = isMine && report.canEditOrWithdraw;
    final reopenable = isMine && report.canReopen;
    final restorable = isMine && report.canRestore;
    final expired = isMine && report.isRestoreExpired;

    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: tokens.hairline, width: 1),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(context, strings, tokens),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (showResolution)
                        _SheetAction(
                          key: Key('report-view-resolution-${report.id}'),
                          icon: Icons.compare_rounded,
                          label: 'View resolution · Before & After',
                          color: tokens.accentText,
                          onTap: () => Navigator.of(
                            context,
                          ).pop(ReportAction.viewResolution),
                        ),
                      if (showTimeline)
                        _SheetAction(
                          key: Key('report-view-timeline-${report.id}'),
                          icon: Icons.timeline_rounded,
                          label: strings.viewFullTimeline,
                          color: tokens.heading,
                          onTap: () => Navigator.of(
                            context,
                          ).pop(ReportAction.viewTimeline),
                        ),
                      if (showNotify)
                        _SheetAction(
                          key: Key('report-notify-${report.id}'),
                          icon: isWatching
                              ? Icons.notifications_off_outlined
                              : Icons.notifications_active_outlined,
                          label: isWatching
                              ? strings.reportNotifyStop
                              : strings.reportNotifyMe,
                          color: isWatching
                              ? tokens.muted
                              : tokens.accentText,
                          onTap: () => Navigator.of(context).pop(
                            isWatching
                                ? ReportAction.stopNotify
                                : ReportAction.notifyMe,
                          ),
                        ),
                      if (showDetails)
                        _SheetAction(
                          key: Key('report-details-${report.id}'),
                          icon: Icons.visibility_outlined,
                          label: strings.feedViewDetails,
                          color: tokens.heading,
                          onTap: () =>
                              Navigator.of(context).pop(ReportAction.details),
                        ),
                      if (showShare)
                        _SheetAction(
                          key: Key('report-share-${report.id}'),
                          icon: Icons.send_rounded,
                          label: strings.feedShareReport,
                          color: tokens.heading,
                          onTap: () =>
                              Navigator.of(context).pop(ReportAction.share),
                        ),
                      if (reopenable)
                        _SheetAction(
                          key: Key('report-reopen-${report.id}'),
                          icon: Icons.restart_alt_rounded,
                          label: strings.reportReopen,
                          color: tokens.amberText,
                          onTap: () =>
                              Navigator.of(context).pop(ReportAction.reopen),
                        ),
                      if (editable) ...[
                        _SheetDivider(tokens: tokens),
                        _SheetAction(
                          key: Key('report-edit-${report.id}'),
                          icon: Icons.edit_outlined,
                          label: strings.reportEdit,
                          color: tokens.heading,
                          onTap: () =>
                              Navigator.of(context).pop(ReportAction.edit),
                        ),
                        _SheetAction(
                          key: Key('report-withdraw-${report.id}'),
                          icon: Icons.delete_outline_rounded,
                          label: strings.reportWithdraw,
                          color: scheme.error,
                          onTap: () =>
                              Navigator.of(context).pop(ReportAction.withdraw),
                        ),
                      ],
                      if (restorable) ...[
                        _SheetDivider(tokens: tokens),
                        _SheetAction(
                          key: Key('report-restore-${report.id}'),
                          icon: Icons.restore_rounded,
                          label: strings.reportRestore,
                          color: tokens.accentText,
                          onTap: () =>
                              Navigator.of(context).pop(ReportAction.restore),
                        ),
                        _SheetAction(
                          key: Key('report-delete-now-${report.id}'),
                          icon: Icons.delete_forever_rounded,
                          label: strings.reportDeleteNow,
                          color: scheme.error,
                          onTap: () =>
                              Navigator.of(context).pop(ReportAction.deleteNow),
                        ),
                      ] else if (expired) ...[
                        _SheetDivider(tokens: tokens),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                          child: Row(
                            children: [
                              Icon(
                                Icons.block_rounded,
                                size: 16,
                                color: tokens.muted,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  strings.reportRestoreExpired,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    height: 1.4,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.muted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(
    BuildContext context,
    AppStrings strings,
    NsColors tokens,
  ) {
    final created = report.createdAt.toLocal();
    final dateLabel = '${created.day}/${created.month}/${created.year}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 5,
              decoration: BoxDecoration(
                color: tokens.hairline,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: tokens.mint,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  report.category.icon,
                  size: 19,
                  color: tokens.accentText,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.reportActionsTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: tokens.heading,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${report.category.label(strings)} · $dateLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One quiet row in the owner's action sheet.
class _SheetAction extends StatelessWidget {
  const _SheetAction({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            child: Row(
              children: [
                Icon(icon, size: 20, color: color),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: color,
                    ),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: tokens.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SheetDivider extends StatelessWidget {
  const _SheetDivider({required this.tokens});

  final NsColors tokens;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 1,
      margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
      color: tokens.hairline.withValues(alpha: 0.6),
    );
  }
}
