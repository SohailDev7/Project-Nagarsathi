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

  static const pendingEmergencyPrefix = 'pending_emergency_report_id_';
  static const pendingEmergencyGlobalKey = 'pending_emergency_report_id';
  static const pendingEmergencyPayloadPrefix = 'pending_emergency_payload_';
  static const pendingEmergencyPayloadGlobalKey = 'pending_emergency_payload';
  static const pendingEmergencyResponderUidGlobalKey =
      'pending_emergency_responder_uid';
  static const lastResponderUidKey = 'last_responder_uid';

  /// Persists a pending emergency report id for one responder uid.
  Future<void> savePendingEmergencyReportId(String uid, String reportId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$pendingEmergencyPrefix$uid', reportId);
    } catch (_) {
      // Best effort only.
    }
  }

  /// Reads the pending emergency report id for one responder uid.
  Future<String?> loadPendingEmergencyReportId(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString('$pendingEmergencyPrefix$uid');
    } catch (_) {
      return null;
    }
  }

  /// Persists the full emergency alert payload JSON for one responder uid so
  /// an app restart restores the alert's title, body and coordinates.
  Future<void> savePendingEmergencyPayload(String uid, String payload) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$pendingEmergencyPayloadPrefix$uid', payload);
    } catch (_) {
      // Best effort only.
    }
  }

  /// Reads the stored emergency alert payload JSON for one responder uid.
  Future<String?> loadPendingEmergencyPayload(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString('$pendingEmergencyPayloadPrefix$uid');
    } catch (_) {
      return null;
    }
  }

  /// Removes the pending emergency report id and payload for one responder
  /// uid.
  Future<void> clearPendingEmergencyReportId(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('$pendingEmergencyPrefix$uid');
      await prefs.remove('$pendingEmergencyPayloadPrefix$uid');
    } catch (_) {
      // Best effort only.
    }
  }

  /// Persists a pending emergency report id for the next responder to claim
  /// (used before the responder uid is known, e.g. cold start).
  Future<void> savePendingEmergencyReportIdGlobal(String reportId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(pendingEmergencyGlobalKey, reportId);
    } catch (_) {
      // Best effort only.
    }
  }

  Future<String?> loadPendingEmergencyReportIdGlobal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(pendingEmergencyGlobalKey);
    } catch (_) {
      return null;
    }
  }

  /// Persists the full emergency alert payload JSON before the responder uid
  /// is known.
  Future<void> savePendingEmergencyPayloadGlobal(String payload) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(pendingEmergencyPayloadGlobalKey, payload);
    } catch (_) {
      // Best effort only.
    }
  }

  Future<String?> loadPendingEmergencyPayloadGlobal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(pendingEmergencyPayloadGlobalKey);
    } catch (_) {
      return null;
    }
  }

  Future<void> clearPendingEmergencyReportIdGlobal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(pendingEmergencyGlobalKey);
      await prefs.remove(pendingEmergencyPayloadGlobalKey);
    } catch (_) {
      // Best effort only.
    }
  }

  /// Persists the responder uid that a logged-out notification is intended
  /// for, so a later sign-in can restore the alert only for that account.
  Future<void> savePendingEmergencyResponderUidGlobal(String uid) async {
    final value = uid.trim();
    if (value.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(pendingEmergencyResponderUidGlobalKey, value);
    } catch (_) {
      // Best effort only.
    }
  }

  Future<String?> loadPendingEmergencyResponderUidGlobal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(pendingEmergencyResponderUidGlobalKey);
    } catch (_) {
      return null;
    }
  }

  Future<void> clearPendingEmergencyResponderUidGlobal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(pendingEmergencyResponderUidGlobalKey);
    } catch (_) {
      // Best effort only.
    }
  }

  /// Remembers the last responder account that registered this device, even
  /// after that account signs out, so an emergency that arrives while logged
  /// out can be associated with the intended responder.
  Future<void> saveLastResponderUid(String uid) async {
    final value = uid.trim();
    if (value.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(lastResponderUidKey, value);
    } catch (_) {
      // Best effort only.
    }
  }

  Future<String?> loadLastResponderUid() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(lastResponderUidKey);
    } catch (_) {
      return null;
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
