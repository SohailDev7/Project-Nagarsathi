import '../../services/session_service.dart';

/// Owns the re-lock timing rules for `AppLockGate`.
///
/// The view keeps the lifecycle observer and the route push; this view model
/// only decides whether returning to the app should ask for the device lock.
class AppLockGateViewModel {
  AppLockGateViewModel({
    this.sessionService = const SessionService(),
    this.relockAfter = const Duration(seconds: 30),
  });

  final SessionService sessionService;

  /// How long the app may stay in the background before the next resume asks
  /// for the device lock again.
  final Duration relockAfter;

  DateTime? _leftAt;

  /// Records the moment the app left the foreground.
  void onBackgrounded() {
    _leftAt ??= DateTime.now();
  }

  /// Returns true when the app stayed away long enough and both Remember me
  /// and App Lock are enabled.
  Future<bool> shouldLockOnResume() async {
    final leftAt = _leftAt;
    _leftAt = null;
    if (leftAt == null || DateTime.now().difference(leftAt) < relockAfter) {
      return false;
    }

    final rememberMe = await sessionService.loadRememberMe();
    if (!rememberMe) return false;
    return sessionService.loadAppLock();
  }
}
