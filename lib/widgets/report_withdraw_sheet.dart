import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../models/civic_report.dart';
import '../theme/app_theme.dart';
import 'ns_primary_button.dart';

/// Asks the author why they are withdrawing a report.
///
/// The reason is optional, so confirming with an empty field returns an empty
/// reason; dismissing the sheet returns null and nothing happens.
Future<({String? reason})?> showReportWithdrawSheet(
  BuildContext context,
  SubmittedReport report,
) {
  return showModalBottomSheet<({String? reason})>(
    context: context,
    isScrollControlled: true,
    backgroundColor: NsColors.of(context).surface,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => _ReportWithdrawSheet(report: report),
  );
}

class _ReportWithdrawSheet extends StatefulWidget {
  const _ReportWithdrawSheet({required this.report});

  final SubmittedReport report;

  @override
  State<_ReportWithdrawSheet> createState() => _ReportWithdrawSheetState();
}

class _ReportWithdrawSheetState extends State<_ReportWithdrawSheet> {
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
