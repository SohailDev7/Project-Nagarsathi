import '../repo/session_service.dart';

/// Owns the session preference writes behind the Remember me notification.
///
/// The view shows the sheet, pops the dialog and shows the confirmation.
class RememberMeViewModel {
  RememberMeViewModel({
    this.isStaff = false,
    this.staffIdentifier,
    this.isPhone = false,
    this.isSuperAdmin = false,
    this.isWorker = false,
    this.sessionService = const SessionService(),
  });

  final bool isStaff;
  final String? staffIdentifier;
  final bool isPhone;
  final bool isSuperAdmin;
  final bool isWorker;
  final SessionService sessionService;

  /// Keeps the session signed in and, for staff, saves the staff session.
  Future<void> remember() async {
    await sessionService.saveRememberMe(true);
    if (isStaff && staffIdentifier != null) {
      await sessionService.saveStaffSession(
        identifier: staffIdentifier!,
        isPhone: isPhone,
        isSuperAdmin: isSuperAdmin,
        isWorker: isWorker,
      );
    }
  }

  /// Drops the remembered session and App Lock preference.
  Future<void> dismiss() async {
    await sessionService.saveRememberMe(false);
    await sessionService.saveAppLock(false);
    if (isStaff) {
      await sessionService.clearStaffSession();
    }
  }
}
