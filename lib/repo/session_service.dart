import 'package:shared_preferences/shared_preferences.dart';

import '../model/municipality.dart';
import 'staff_auth_service.dart';

/// Remembers whether the user (citizen, staff, or admin) chose to stay
/// signed in on this device.
///
/// Firebase Auth already keeps its own session; this preference decides whether
/// the app is allowed to reuse that session on the next launch. It defaults to
/// `true` so a fresh install behaves like Google's apps: sign in once and stay
/// signed in until you explicitly sign out.
class SessionService {
  const SessionService();

  static const rememberKey = 'remember_me';
  static const appLockKey = 'app_lock_enabled';
  static const staffIdentifierKey = 'staff_identifier';
  static const staffIsPhoneKey = 'staff_is_phone';
  static const staffIsSuperAdminKey = 'staff_is_super_admin';
  static const staffMunicipalityKey = 'staff_municipality';
  static const locationPromptedKey = 'location_prompted';
  static const smartCaptureKey = 'smart_capture_enabled';

  /// Returns the saved choice, or `true` when nothing has been stored yet.
  Future<bool> loadRememberMe() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(rememberKey) ?? true;
    } catch (_) {
      // Storage unavailable (tests, first run, plugin failure): stay signed in.
      return true;
    }
  }

  /// Persists the choice. Failures are non-fatal; the in-memory choice still
  /// applies to the current session.
  Future<void> saveRememberMe(bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(rememberKey, value);
    } catch (_) {
      // Best effort only.
    }
  }

  /// Whether the citizen/staff chose to unlock the saved session with the
  /// phone's biometrics or screen lock. Off unless explicitly enabled.
  Future<bool> loadAppLock() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(appLockKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Persists the app-lock choice. Disabling is best-effort, like the other
  /// preferences here.
  Future<void> saveAppLock(bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(appLockKey, value);
    } catch (_) {
      // Best effort only.
    }
  }

  /// Whether the citizen turned on the AI photo helper in the report screen.
  /// Off unless explicitly enabled, so the section stays out of the way.
  Future<bool> loadSmartCapture() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(smartCaptureKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Persists the Smart Capture choice. Best effort only.
  Future<void> saveSmartCapture(bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(smartCaptureKey, value);
    } catch (_) {
      // Best effort only.
    }
  }

  /// Whether the automatic ward detection already ran once on this install.
  /// After that the citizen starts it by tapping the location pill, so people
  /// who declined are not asked on every launch.
  Future<bool> loadLocationPrompted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(locationPromptedKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> saveLocationPrompted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(locationPromptedKey, true);
    } catch (_) {
      // Best effort only.
    }
  }

  /// Loads the persisted staff session if staff was remembered.
  Future<StaffSession?> loadStaffSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final identifier = prefs.getString(staffIdentifierKey);
      if (identifier == null || identifier.isEmpty) return null;
      final isPhone = prefs.getBool(staffIsPhoneKey) ?? false;
      final isSuperAdmin = prefs.getBool(staffIsSuperAdminKey) ?? false;
      final municipalityCode = prefs.getString(staffMunicipalityKey) ?? '';
      Municipality? municipality;
      for (final value in Municipality.values) {
        if (value.code == municipalityCode) municipality = value;
      }
      return StaffSession(
        identifier: identifier,
        isPhone: isPhone,
        isSuperAdmin: isSuperAdmin,
        municipality: municipality,
      );
    } catch (_) {
      return null;
    }
  }

  /// Persists staff session details when staff/admin enables Remember Me.
  Future<void> saveStaffSession({
    required String identifier,
    required bool isPhone,
    bool isSuperAdmin = false,
    Municipality? municipality,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(staffIdentifierKey, identifier);
      await prefs.setBool(staffIsPhoneKey, isPhone);
      await prefs.setBool(staffIsSuperAdminKey, isSuperAdmin);
      if (municipality != null) {
        await prefs.setString(staffMunicipalityKey, municipality.code);
      } else {
        await prefs.remove(staffMunicipalityKey);
      }
    } catch (_) {
      // Best effort only.
    }
  }

  /// Clears stored staff session details.
  Future<void> clearStaffSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(staffIdentifierKey);
      await prefs.remove(staffIsPhoneKey);
      await prefs.remove(staffIsSuperAdminKey);
      await prefs.remove(staffMunicipalityKey);
      await prefs.remove('staff_is_worker');
    } catch (_) {
      // Best effort only.
    }
  }
}
