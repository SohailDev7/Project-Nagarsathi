import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../model/civic_report.dart';
import '../constants/app_theme.dart';
import 'ns_chip.dart';

/// A choice made from a report's ⋯ menu.
enum ReportAction { details, share, edit, withdraw, restore, deleteNow }

/// Shows the author's menu for [report] in a rounded sheet.
///
/// Edit and Withdraw live here rather than on every card, so a long list of
/// reports stays calm and readable. [showDetails] and [showShare] add the
/// read-only actions used by the community feed.
Future<ReportAction?> showReportActionsSheet(
  BuildContext context, {
  required SubmittedReport report,
  bool showDetails = false,
  bool showShare = false,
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
    ),
  );
}

class _ReportActionsSheet extends StatelessWidget {
  const _ReportActionsSheet({
    required this.report,
    required this.showDetails,
    required this.showShare,
  });

  final SubmittedReport report;
  final bool showDetails;
  final bool showShare;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final editable = report.canEditOrWithdraw;
    final restorable = report.canRestore;
    final place = report.locationLabel ?? report.coordinates;
    final created = report.createdAt.toLocal();
    final dateLabel = '${created.day}/${created.month}/${created.year}';

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        child: Container(
          margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: tokens.border, width: 1.2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.5 : 0.18),
                offset: const Offset(0, 14),
                blurRadius: 34,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(27),
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(context, strings, tokens, dateLabel),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _preview(strings, tokens, place),
                        if (editable) ...[
                          const SizedBox(height: 14),
                          _ActionTile(
                            key: Key('report-edit-${report.id}'),
                            icon: Icons.edit_rounded,
                            title: strings.reportEdit,
                            subtitle: strings.reportEditHelp,
                            foreground: tokens.accentText,
                            tint: tokens.mint,
                            border: tokens.primaryStrong.withValues(
                              alpha: 0.42,
                            ),
                            onTap: () =>
                                Navigator.of(context).pop(ReportAction.edit),
                          ),
                          const SizedBox(height: 10),
                          _ActionTile(
                            key: Key('report-withdraw-${report.id}'),
                            icon: Icons.delete_sweep_rounded,
                            title: strings.reportWithdraw,
                            subtitle: strings.reportActionsWithdrawHint,
                            foreground: scheme.error,
                            tint: tokens.errorBorder.withValues(alpha: 0.08),
                            border: tokens.errorBorder.withValues(alpha: 0.45),
                            onTap: () =>
                                Navigator.of(context)
                                    .pop(ReportAction.withdraw),
                          ),
                          const SizedBox(height: 12),
                          _Footnote(
                            icon: Icons.shield_moon_outlined,
                            text: strings.myReportsSubtitle,
                          ),
                        ] else if (report.isCancelled) ...[
                          const SizedBox(height: 14),
                          if (restorable) ...[
                            _ActionTile(
                              key: Key('report-restore-${report.id}'),
                              icon: Icons.restore_rounded,
                              title: strings.reportRestore,
                              subtitle: strings.reportRestoreHint(
                                report.restoreDaysLeft,
                              ),
                              foreground: tokens.accentText,
                              tint: tokens.mint,
                              border: tokens.primaryStrong.withValues(
                                alpha: 0.42,
                              ),
                              onTap: () =>
                                  Navigator.of(context)
                                      .pop(ReportAction.restore),
                            ),
                            const SizedBox(height: 10),
                            _ActionTile(
                              key: Key('report-delete-now-${report.id}'),
                              icon: Icons.delete_forever_rounded,
                              title: strings.reportDeleteNow,
                              subtitle: strings.reportDeleteNowHint,
                              foreground: scheme.error,
                              tint: tokens.errorBorder.withValues(alpha: 0.08),
                              border: tokens.errorBorder.withValues(
                                alpha: 0.45,
                              ),
                              onTap: () =>
                                  Navigator.of(context)
                                      .pop(ReportAction.deleteNow),
                            ),
                          ] else
                            _Footnote(
                              icon: Icons.block_rounded,
                              text: strings.reportRestoreExpired,
                            ),
                        ] else if (showDetails || showShare) ...[
                          const SizedBox(height: 10),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 2,
                              vertical: 4,
                            ),
                            child: Text(
                              strings.reportLockedHint,
                              style: TextStyle(
                                fontSize: 11,
                                height: 1.4,
                                fontWeight: FontWeight.w600,
                                color: tokens.muted,
                              ),
                            ),
                          ),
                        ],
                        if (showDetails || showShare) ...[
                          const SizedBox(height: 8),
                          Container(
                            height: 1,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            color: tokens.hairline,
                          ),
                          const SizedBox(height: 4),
                          if (showDetails)
                            _MenuRow(
                              icon: Icons.visibility_outlined,
                              label: strings.feedViewDetails,
                              onTap: () =>
                                  Navigator.of(context)
                                      .pop(ReportAction.details),
                            ),
                          if (showShare)
                            _MenuRow(
                              icon: Icons.send_rounded,
                              label: strings.feedShareReport,
                              onTap: () =>
                                  Navigator.of(context).pop(ReportAction.share),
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
      ),
    );
  }

  Widget _header(
    BuildContext context,
    AppStrings strings,
    NsColors tokens,
    String dateLabel,
  ) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 10, 12, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [tokens.mint, tokens.surface],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4.5,
              decoration: BoxDecoration(
                color: tokens.border,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      tokens.primaryStrong,
                      tokens.primaryStrong.withValues(alpha: 0.72),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: tokens.primaryStrong.withValues(alpha: 0.28),
                      offset: const Offset(0, 4),
                      blurRadius: 10,
                    ),
                  ],
                ),
                child: Icon(
                  report.category.icon,
                  size: 21,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.reportActionsTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17.5,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.4,
                        color: tokens.heading,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${report.category.label(strings)} · $dateLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
              _CloseButton(onTap: () => Navigator.of(context).pop()),
            ],
          ),
        ],
      ),
    );
  }

  Widget _preview(AppStrings strings, NsColors tokens, String place) {
    final photo = report.thumbnailUrl ?? report.photoUrl;
    final (statusLabel, statusTone) = _statusStyle(strings);

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: tokens.surfaceSoft,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.hairline, width: 1.1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(13),
            child: SizedBox(
              width: 54,
              height: 54,
              child: photo == null || photo.isEmpty
                  ? _photoFallback(tokens)
                  : Image.network(
                      photo,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => _photoFallback(tokens),
                    ),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  report.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    fontWeight: FontWeight.w700,
                    color: tokens.ink,
                  ),
                ),
                const SizedBox(height: 7),
                Row(
                  children: [
                    NsChip(label: statusLabel, tone: statusTone, compact: true),
                    if (place.isNotEmpty) ...[
                      const SizedBox(width: 7),
                      Icon(
                        Icons.place_outlined,
                        size: 11,
                        color: tokens.accentText,
                      ),
                      const SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          place,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.muted,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _photoFallback(NsColors tokens) {
    return Container(
      color: tokens.mint,
      child: Icon(report.category.icon, size: 24, color: tokens.accentText),
    );
  }

  (String, NsChipTone) _statusStyle(AppStrings strings) {
    return switch (report.status) {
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
        NsChipTone.sun,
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
}

/// Big, tappable row for the two author actions.
class _ActionTile extends StatelessWidget {
  const _ActionTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.foreground,
    required this.tint,
    required this.border,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color foreground;
  final Color tint;
  final Color border;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Material(
      color: tint,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: border, width: 1.4),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      foreground.withValues(alpha: 0.2),
                      foreground.withValues(alpha: 0.08),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, size: 20, color: foreground),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.2,
                        color: tokens.heading,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: tokens.surface.withValues(alpha: 0.85),
                  shape: BoxShape.circle,
                  border: Border.all(color: border, width: 1.1),
                ),
                child: Icon(icon, size: 15, color: foreground),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Quiet row for read-only actions such as sharing or opening the detail.
class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: 19, color: tokens.muted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: tokens.heading,
                  ),
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 18, color: tokens.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Material(
      color: tokens.surface.withValues(alpha: 0.7),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 34,
          height: 34,
          child: Icon(Icons.close_rounded, size: 17, color: tokens.heading),
        ),
      ),
    );
  }
}

class _Footnote extends StatelessWidget {
  const _Footnote({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 13, color: tokens.muted),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 10.8,
              height: 1.4,
              fontWeight: FontWeight.w600,
              color: tokens.muted,
            ),
          ),
        ),
      ],
    );
  }
}
