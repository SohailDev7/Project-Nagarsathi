import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../models/civic_report.dart';
import '../services/report_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_outline_button.dart';
import '../widgets/ns_primary_button.dart';
import '../widgets/ns_route.dart';
import 'edit_report_screen.dart';

/// The citizen's own reports with their live status.
///
/// A report that is still `Submitted` (`reported`) can be edited or withdrawn
/// here. Once a ward moves it to Under Review or Assigned the card is
/// read-only, because the ward has accepted it.
class MyReportsScreen extends StatefulWidget {
  const MyReportsScreen({super.key, this.reportService, this.imagePicker});

  /// Overridable for tests.
  final ReportService? reportService;

  /// Overridable for tests so the picker plugin is not needed.
  final ImagePicker? imagePicker;

  @override
  State<MyReportsScreen> createState() => _MyReportsScreenState();
}

class _MyReportsScreenState extends State<MyReportsScreen> {
  late final ReportService _service;
  List<SubmittedReport> _reports = const [];
  bool _loading = true;
  bool _failed = false;
  String? _busyReportId;

  @override
  void initState() {
    super.initState();
    _service = widget.reportService ?? ReportService.instance;
    _load();
  }

  Future<void> _load() async {
    if (!_loading) setState(() => _loading = true);
    try {
      final reports = await _service.myReports();
      if (!mounted) return;
      setState(() {
        _reports = reports;
        _failed = false;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _edit(SubmittedReport report) async {
    HapticFeedback.selectionClick();
    final saved = await Navigator.of(context).push<bool>(
      NsPageRoute<bool>(
        builder: (_) => EditReportScreen(
          report: report,
          reportService: _service,
          imagePicker: widget.imagePicker,
        ),
      ),
    );
    if (saved == true && mounted) {
      _showMessage(context.l10n.reportEditSaved);
      await _load();
    }
  }

  Future<void> _withdraw(SubmittedReport report) async {
    HapticFeedback.selectionClick();
    final result = await showModalBottomSheet<({String? reason})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _WithdrawSheet(report: report),
    );
    if (result == null || !mounted) return;

    setState(() => _busyReportId = report.id);
    try {
      await _service.withdrawReport(report.id, reason: result.reason);
      if (!mounted) return;
      _showMessage(context.l10n.reportWithdrawn);
      await _load();
    } on ReportLockedException {
      if (mounted) _showMessage(context.l10n.reportLockedHint);
      await _load();
    } catch (_) {
      if (mounted) _showMessage(context.l10n.reportWithdrawFailed);
    } finally {
      if (mounted) setState(() => _busyReportId = null);
    }
  }

  void _showMessage(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);

    return Scaffold(
      body: NsBackground(
        ambientGlow: true,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 20, 4),
                child: Row(
                  children: [
                    const NsBackButton(),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.myReportsTitle,
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w900,
                              color: tokens.heading,
                              letterSpacing: -0.4,
                            ),
                          ),
                          Text(
                            strings.myReportsSubtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              height: 1.3,
                              fontWeight: FontWeight.w700,
                              color: tokens.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _load,
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(
                      parent: BouncingScrollPhysics(),
                    ),
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 430),
                        child: _buildBody(strings),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(AppStrings strings) {
    if (_loading && _reports.isEmpty) {
      return const SizedBox(
        height: 240,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_failed && _reports.isEmpty) {
      return _EmptyCard(
        title: strings.myReportsLoadFailed,
        body: '',
        icon: Icons.cloud_off_rounded,
        actionLabel: strings.retry,
        onAction: _load,
      );
    }
    if (_reports.isEmpty) {
      return _EmptyCard(
        title: strings.myReportsEmptyTitle,
        body: strings.myReportsEmptyBody,
        icon: Icons.assignment_outlined,
      );
    }

    return Column(
      children: [
        for (var index = 0; index < _reports.length; index++) ...[
          if (index > 0) const SizedBox(height: 12),
          _ReportCard(
            report: _reports[index],
            busy: _busyReportId == _reports[index].id,
            onEdit: () => _edit(_reports[index]),
            onWithdraw: () => _withdraw(_reports[index]),
          ),
        ],
      ],
    );
  }
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({
    required this.report,
    required this.busy,
    required this.onEdit,
    required this.onWithdraw,
  });

  final SubmittedReport report;
  final bool busy;
  final VoidCallback onEdit;
  final VoidCallback onWithdraw;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final (label, tone) = _statusStyle(report, strings);
    final thumbnail = report.thumbnailUrl ?? report.photoUrl;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.border, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.045),
            offset: const Offset(0, 5),
            blurRadius: 14,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: thumbnail == null
                    ? Container(
                        width: 48,
                        height: 48,
                        color: tokens.surfaceSoft,
                        child: Icon(
                          report.category.icon,
                          size: 21,
                          color: tokens.heading,
                        ),
                      )
                    : Image.network(
                        thumbnail,
                        width: 48,
                        height: 48,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Container(
                          width: 48,
                          height: 48,
                          color: tokens.surfaceSoft,
                          child: Icon(
                            report.category.icon,
                            size: 21,
                            color: tokens.heading,
                          ),
                        ),
                      ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      report.category.label(strings),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w900,
                        color: tokens.heading,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _metaLine(report, strings),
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
              const SizedBox(width: 8),
              NsChip(label: label, tone: tone, compact: true),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            report.description,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              fontWeight: FontWeight.w600,
              color: tokens.ink,
            ),
          ),
          if (report.isCancelled &&
              report.cancellationReason?.trim().isNotEmpty == true) ...[
            const SizedBox(height: 8),
            Text(
              '“${report.cancellationReason!.trim()}”',
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                fontStyle: FontStyle.italic,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
          ],
          if (report.canEditOrWithdraw) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: NsOutlineButton(
                    key: Key('report-edit-${report.id}'),
                    label: strings.reportEdit,
                    icon: Icons.edit_outlined,
                    height: 44,
                    onPressed: busy ? null : onEdit,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: NsOutlineButton(
                    key: Key('report-withdraw-${report.id}'),
                    label: strings.reportWithdraw,
                    icon: Icons.undo_rounded,
                    height: 44,
                    tone: NsOutlineTone.danger,
                    onPressed: busy ? null : onWithdraw,
                  ),
                ),
              ],
            ),
          ] else if (report.status != SubmittedReport.statusCancelled) ...[
            const SizedBox(height: 10),
            Text(
              strings.reportLockedHint,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _metaLine(SubmittedReport report, AppStrings strings) {
    final parts = <String>[
      if (report.ward != null) strings.wardLabel('${report.ward}'),
      _formatDate(report.createdAt),
      if (report.wasEdited && report.updatedAt != null)
        strings.reportEditedNote(_formatDate(report.updatedAt!)),
    ];
    return parts.join(' · ');
  }

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static String _formatDate(DateTime date) {
    final local = date.toLocal();
    return '${local.day} ${_months[local.month - 1]} ${local.year}';
  }

  static (String, NsChipTone) _statusStyle(
    SubmittedReport report,
    AppStrings strings,
  ) {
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
      SubmittedReport.statusResolved => (
        strings.reportStatusResolved,
        NsChipTone.green,
      ),
      SubmittedReport.statusCancelled => (
        strings.reportStatusCancelled,
        NsChipTone.muted,
      ),
      _ => (strings.reportStatusSubmitted, NsChipTone.sun),
    };
  }
}

class _WithdrawSheet extends StatefulWidget {
  const _WithdrawSheet({required this.report});

  final SubmittedReport report;

  @override
  State<_WithdrawSheet> createState() => _WithdrawSheetState();
}

class _WithdrawSheetState extends State<_WithdrawSheet> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final viewInsets = MediaQuery.of(context).viewInsets;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            strings.reportWithdrawTitle,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: tokens.heading,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            strings.reportWithdrawBody,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              fontWeight: FontWeight.w600,
              color: tokens.muted,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            strings.reportWithdrawReasonLabel,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.4,
              color: tokens.muted,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            key: const Key('report-withdraw-reason'),
            controller: _reason,
            maxLength: 200,
            maxLines: 3,
            minLines: 2,
            textCapitalization: TextCapitalization.sentences,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: tokens.ink,
            ),
            decoration: InputDecoration(
              hintText: strings.reportWithdrawReasonHint,
              counterStyle: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: tokens.muted,
              ),
            ),
          ),
          const SizedBox(height: 12),
          NsPrimaryButton(
            key: const Key('report-withdraw-confirm'),
            label: strings.reportWithdrawConfirm,
            icon: Icons.undo_rounded,
            onPressed: () => Navigator.of(context).pop((reason: _reason.text)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(strings.cancel),
          ),
        ],
      ),
    );
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({
    required this.title,
    required this.body,
    required this.icon,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String body;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.border, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 62,
              height: 62,
              decoration: BoxDecoration(
                color: tokens.mint,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 26, color: tokens.accentText),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w900,
              color: tokens.heading,
            ),
          ),
          if (body.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              body,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
          ],
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 16),
            NsPrimaryButton(label: actionLabel!, onPressed: onAction),
          ],
        ],
      ),
    );
  }
}
