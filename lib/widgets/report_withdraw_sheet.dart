import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../model/civic_report.dart';
import '../constants/app_theme.dart';
import 'ns_primary_button.dart';
import '../viewmodel/report_withdraw_sheet_view_model.dart';

export '../viewmodel/report_withdraw_sheet_view_model.dart'
    show ReportWithdrawChoice;

/// Asks the author to choose how to take a report down before a ward accepts
/// it: withdraw it (hidden from the community feed, restorable for 10 days
/// from My reports) or delete it permanently right now.
///
/// Returns the choice, or [ReportWithdrawChoice.dismissed] when the sheet is
/// dismissed without confirming.
Future<ReportWithdrawChoice> showReportWithdrawSheet(
  BuildContext context,
  SubmittedReport report,
) async {
  return await showModalBottomSheet<ReportWithdrawChoice>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    builder: (_) => _ReportWithdrawSheet(report: report),
  ) ??
      ReportWithdrawChoice.dismissed;
}

class _ReportWithdrawSheet extends StatelessWidget {
  const _ReportWithdrawSheet({required this.report});

  final SubmittedReport report;

  @override
  Widget build(BuildContext context) {
    final viewModel = ReportWithdrawSheetViewModel(strings: context.l10n);
    final strings = viewModel.strings;
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SafeArea(
      top: false,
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
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        tokens.errorBorder.withValues(
                          alpha: isDark ? 0.2 : 0.13,
                        ),
                        tokens.surface,
                      ],
                    ),
                  ),
                  child: Column(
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
                      const SizedBox(height: 16),
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Color.lerp(scheme.error, Colors.white, 0.12)!,
                              scheme.error,
                            ],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: scheme.error.withValues(alpha: 0.32),
                              offset: const Offset(0, 6),
                              blurRadius: 16,
                            ),
                          ],
                        ),
                        child: Icon(
                          Icons.delete_outline_rounded,
                          size: 26,
                          color: scheme.onError,
                        ),
                      ),
                      const SizedBox(height: 13),
                      Text(
                        strings.reportWithdrawTitle,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 19,
                          height: 1.2,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.5,
                          color: tokens.heading,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        strings.reportWithdrawBody,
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
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: tokens.surfaceSoft,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: tokens.hairline,
                            width: 1.1,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: tokens.mint,
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Icon(
                                report.category.icon,
                                size: 18,
                                color: tokens.accentText,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    report.category.label(strings),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w900,
                                      color: tokens.heading,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    report.description,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      NsPrimaryButton(
                        key: const Key('report-withdraw-confirm'),
                        label: viewModel.confirmLabel,
                        icon: Icons.shield_moon_rounded,
                        height: 50,
                        color: scheme.error,
                        borderColor: scheme.error,
                        foregroundColor: scheme.onError,
                        gradientColors: [
                          Color.lerp(scheme.error, Colors.white, 0.1)!,
                          scheme.error,
                        ],
                        onPressed: () => Navigator.of(
                          context,
                        ).pop(ReportWithdrawChoice.withdraw),
                      ),
                      const SizedBox(height: 10),
                      // The permanent option sits below the reversible one,
                      // separated, so it never gets tapped by accident.
                      OutlinedButton.icon(
                        key: const Key('report-delete-now'),
                        icon: Icon(
                          Icons.delete_forever_rounded,
                          size: 19,
                          color: scheme.error,
                        ),
                        label: Text(
                          viewModel.deleteNowLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: scheme.error,
                          side: BorderSide(
                            color: scheme.error.withValues(alpha: 0.55),
                            width: 1.3,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 13),
                        ),
                        onPressed: () => Navigator.of(
                          context,
                        ).pop(ReportWithdrawChoice.deleteNow),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        viewModel.deleteNowHint,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 10.8,
                          height: 1.4,
                          fontWeight: FontWeight.w600,
                          color: tokens.muted,
                        ),
                      ),
                      const SizedBox(height: 2),
                      TextButton(
                        onPressed: () => Navigator.of(
                          context,
                        ).pop(ReportWithdrawChoice.dismissed),
                        style: TextButton.styleFrom(
                          foregroundColor: tokens.heading,
                          padding: const EdgeInsets.symmetric(vertical: 10),
                        ),
                        child: Text(
                          viewModel.cancelLabel,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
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
    );
  }
}
