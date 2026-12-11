import '../constants/app_strings.dart';

/// What the citizen chose on the withdraw-report sheet.
enum ReportWithdrawChoice {
  /// Dismissed without confirming anything.
  dismissed,

  /// Withdraw now: the report leaves the feed and stays restorable from
  /// My reports for 10 days.
  withdraw,

  /// Skip the withdrawal period: the report, its photos and clips are
  /// permanently deleted right away.
  deleteNow,
}

/// Copy for the withdraw-report confirmation sheet.
///
/// The sheet is a pure confirmation step, so the model only exposes the
/// localised labels and leaves navigation to the view.
class ReportWithdrawSheetViewModel {
  const ReportWithdrawSheetViewModel({required this.strings});

  final AppStrings strings;

  String get title => strings.reportWithdrawTitle;

  String get body => strings.reportWithdrawBody;

  String get confirmLabel => strings.reportWithdrawConfirm;

  String get deleteNowLabel => strings.reportDeleteNow;

  String get deleteNowHint => strings.reportDeleteNowHint;

  String get cancelLabel => strings.cancel;
}
