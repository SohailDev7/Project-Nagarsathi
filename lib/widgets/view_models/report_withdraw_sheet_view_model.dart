import '../../l10n/app_strings.dart';

/// Copy for the withdraw-report confirmation sheet.
///
/// The sheet is pure confirmation, so the model only exposes the localised
/// labels and leaves navigation to the view.
class ReportWithdrawSheetViewModel {
  const ReportWithdrawSheetViewModel({required this.strings});

  final AppStrings strings;

  String get title => strings.reportWithdrawTitle;

  String get body => strings.reportWithdrawBody;

  String get confirmLabel => strings.reportWithdrawConfirm;

  String get cancelLabel => strings.cancel;
}
