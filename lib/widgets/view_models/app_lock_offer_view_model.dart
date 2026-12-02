import '../../services/biometric_service.dart';
import '../../services/session_service.dart';

/// Result of offering App Lock after the citizen chose Remember me.
class AppLockOfferOutcome {
  const AppLockOfferOutcome({required this.enabled, this.message});

  final bool enabled;

  /// Message to show in a snackbar, or null when there is nothing to say.
  final String? message;
}

/// Decides whether the App Lock offer applies and turns the preference on
/// after the phone's own lock confirms the owner.
///
/// The view only renders the sheet, runs the snackbars and returns the result.
class AppLockOfferViewModel {
  AppLockOfferViewModel({
    this.isStaff = false,
    this.sessionService = const SessionService(),
    BiometricService? biometricService,
  }) : _biometrics = biometricService ?? BiometricService();

  final bool isStaff;
  final SessionService sessionService;
  final BiometricService _biometrics;

  BiometricAvailability? _availability;

  BiometricAvailability? get availability => _availability;

  /// Checks the device and the saved preferences. Returns true when the offer
  /// sheet should be shown.
  Future<bool> prepare() async {
    final availability = await _biometrics.availability();
    _availability = availability;
    if (!availability.isSupported) return false;

    final remembered = await sessionService.loadRememberMe();
    if (!remembered) return false;
    return !await sessionService.loadAppLock();
  }

  /// Asks the device to confirm the owner, then saves App Lock. Nothing is
  /// saved when verification fails.
  Future<AppLockOfferOutcome> enable() async {
    final availability = _availability;
    if (availability == null || !availability.isSupported) {
      return const AppLockOfferOutcome(enabled: false);
    }

    final outcome = await _biometrics.authenticate(
      reason: isStaff
          ? 'Turn on app lock for the staff workspace'
          : 'Turn on app lock for NagarSathi',
    );
    if (!outcome.success) {
      return AppLockOfferOutcome(
        enabled: false,
        message:
            outcome.message ??
            'App lock was not turned on. You can try again in Settings.',
      );
    }

    await sessionService.saveAppLock(true);
    return AppLockOfferOutcome(
      enabled: true,
      message:
          'App lock is on. NagarSathi will ask for '
          '${availability.methodSummary.toLowerCase()} next time.',
    );
  }
}
