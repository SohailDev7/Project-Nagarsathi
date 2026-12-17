import 'package:flutter/foundation.dart';

import '../repo/account_switcher_service.dart';
import '../repo/auth_service.dart';
import '../repo/biometric_service.dart';
import '../repo/session_service.dart';
import '../repo/staff_auth_service.dart';

/// Owns the app-lock checkpoint: device capability checks, the biometric
/// prompt, and signing the saved session out.
///
/// Navigation after an unlock or sign-out stays in the view.
class AppLockViewModel extends ChangeNotifier {
  AppLockViewModel({
    required this.isStaff,
    BiometricService? biometricService,
    this.sessionService = const SessionService(),
  }) : _biometrics = biometricService ?? BiometricService();

  final bool isStaff;
  final SessionService sessionService;
  final BiometricService _biometrics;

  BiometricAvailability? _availability;
  bool _checking = true;
  bool _authenticating = false;
  bool _signingOut = false;
  String? _message;
  bool _disposed = false;

  BiometricAvailability? get availability => _availability;
  bool get checking => _checking;
  bool get authenticating => _authenticating;
  bool get signingOut => _signingOut;
  String? get message => _message;
  bool get supported => _availability?.isSupported ?? false;

  /// Re-checks the device after the citizen returns from phone settings.
  Future<void> refreshAvailability() async {
    final availability = await _biometrics.availability();
    if (_disposed) return;
    _availability = availability;
    if (availability.isSupported) _message = null;
    notifyListeners();
  }

  /// Reads the device's unlock methods. The view starts the automatic prompt
  /// once this returns.
  Future<void> prepare() async {
    final availability = await _biometrics.availability();
    if (_disposed) return;
    _availability = availability;
    _checking = false;
    notifyListeners();
  }

  /// Asks the device to confirm the owner. Returns true when unlocked.
  Future<bool> unlock() async {
    if (_authenticating || _signingOut) return false;
    final availability = _availability;
    if (availability == null || !availability.isSupported) return false;

    _authenticating = true;
    _message = null;
    notifyListeners();

    final outcome = await _biometrics.authenticate(
      reason: isStaff
          ? 'Unlock the NagarSathi staff workspace'
          : 'Unlock NagarSathi',
    );
    if (_disposed) return false;

    if (outcome.success) {
      _authenticating = false;
      notifyListeners();
      return true;
    }

    _authenticating = false;
    _message = outcome.message;
    notifyListeners();
    return false;
  }

  /// Drops the remembered session on this phone.
  Future<void> signOut() async {
    if (_signingOut) return;
    _signingOut = true;
    notifyListeners();

    await sessionService.saveRememberMe(false);
    await sessionService.saveAppLock(false);
    await AccountSwitcherService.instance.clearAll();

    if (isStaff) {
      await StaffAuthService.signOut();
      await sessionService.clearStaffSession();
    } else {
      await const AuthService().signOut();
      await sessionService.clearStaffSession();
    }
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
