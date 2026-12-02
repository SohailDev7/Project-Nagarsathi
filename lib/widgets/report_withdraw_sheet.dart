import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../models/civic_report.dart';
import '../theme/app_theme.dart';
import 'ns_primary_button.dart';
import 'view_models/report_withdraw_sheet_view_model.dart';

/// Asks the author to confirm withdrawing (deleting) a report before a ward
/// accepts it.
///
/// Returns `true` when confirmed, or `null` when dismissed.
Future<bool?> showReportWithdrawSheet(
  BuildContext context,
  SubmittedReport report,
) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: NsColors.of(context).surface,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => const _ReportWithdrawSheet(),
  );
}

class _ReportWithdrawSheet extends StatelessWidget {
  const _ReportWithdrawSheet();

  @override
  Widget build(BuildContext context) {
    final viewModel = ReportWithdrawSheetViewModel(strings: context.l10n);
    final tokens = NsColors.of(context);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              viewModel.title,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: tokens.heading,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              viewModel.body,
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
            const SizedBox(height: 18),
            NsPrimaryButton(
              key: const Key('report-withdraw-confirm'),
              label: viewModel.confirmLabel,
              icon: Icons.delete_outline_rounded,
              onPressed: () => Navigator.of(context).pop(true),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(viewModel.cancelLabel),
            ),
          ],
        ),
      ),
    );
  }
}
