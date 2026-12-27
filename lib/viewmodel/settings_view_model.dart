import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_locale.dart';
import '../constants/language_controller.dart';
import '../model/data_export_request.dart';
import '../repo/auth_service.dart';
import '../repo/biometric_service.dart';
import '../repo/data_export_service.dart';
import '../repo/developer_mode_service.dart';
import '../repo/session_service.dart';
import '../repo/staff_auth_service.dart';
import '../constants/theme_controller.dart';

/// Outcome of asking for a data export.
sealed class ExportRequestResult {
  const ExportRequestResult();
}

class ExportRequested extends ExportRequestResult {
  const ExportRequested(this.email);
  final String email;
}

class ExportRequestFailed extends ExportRequestResult {
  const ExportRequestFailed(this.message);
  final String? message;
}

/// Which of the three developer test accounts to switch into.
enum DevAccountRole { citizen, staff, superAdmin }

/// Result of a developer account switch attempt.
sealed class DevSwitchResult {
  const DevSwitchResult();
}

class DevSwitchSuccess extends DevSwitchResult {
  const DevSwitchSuccess(this.role);
  final DevAccountRole role;
}

class DevSwitchFailed extends DevSwitchResult {
  const DevSwitchFailed(this.message);
  final String message;
}

/// Owns the settings screen state: device lock availability, remember-me,
/// staff session, the privacy data export, and the developer-mode panel.
class SettingsViewModel extends ChangeNotifier {
  SettingsViewModel({
    this.controller,
    this.languageController,
    this.sessionService = const SessionService(),
    BiometricService? biometricService,
    DataExportService? dataExportService,
    this.authService = const AuthService(),
    DeveloperModeService? developerModeService,
  }) : _biometrics = biometricService ?? BiometricService(),
       _dataExportService = dataExportService ?? DataExportService(),
       _devService = developerModeService ?? const DeveloperModeService();

  final ThemeController? controller;
  final LanguageController? languageController;
  final SessionService sessionService;
  final BiometricService _biometrics;
  final DataExportService _dataExportService;
  final DeveloperModeService _devService;

  /// Passed to the delete-profile screen so the citizen deletes their own
  /// profile.
  final AuthService authService;

  ThemeController get themeController => controller ?? ThemeController.instance;
  LanguageController get resolvedLanguageController =>
      languageController ?? LanguageController.instance;

  ValueListenable<AppLocale> get localeListenable => resolvedLanguageController;
  ValueListenable<ThemeMode> get themeListenable => themeController;

  BiometricAvailability? _availability;
  bool _appLockEnabled = false;
  bool _rememberMe = true;
  bool _securityLoading = true;
  bool _securityBusy = false;
  String? _securityError;
  StaffSession? _staffSession;

  bool _smartCaptureEnabled = false;
  bool _smartCaptureLoading = true;

  DataExportRequest? _latestExport;
  String? _registeredEmail;
  bool _exportLoading = true;
  bool _exportBusy = false;
  String? _exportError;

  bool _disposed = false;

  // ── Developer mode ────────────────────────────────────────────────────────

  bool _devModeEnabled = false;
  bool _devModeLoading = true;

  /// How many times the version label has been tapped in the current session.
  int _versionTapCount = 0;

  /// How many consecutive taps unlock the toggle.
  static const int devModeTapThreshold = 7;

  /// Whether the hidden toggle has been revealed by the tap count.
  bool get devModeRevealed =>
      _versionTapCount >= devModeTapThreshold || _devModeEnabled;

  /// Taps remaining before the toggle appears. 0 once revealed.
  int get devModeTapsRemaining =>
      (devModeTapThreshold - _versionTapCount).clamp(0, devModeTapThreshold);

  bool get devModeEnabled => _devModeEnabled;
  bool get devModeLoading => _devModeLoading;

  DevCredentials? _devCredentials;
  bool _devSwitchBusy = false;
  String? _devSwitchError;

  DevCredentials? get devCredentials => _devCredentials;
  bool get devSwitchBusy => _devSwitchBusy;
  String? get devSwitchError => _devSwitchError;

  // ── Role helpers ──────────────────────────────────────────────────────────

  /// True when the signed-in user is a ward staff member (not super admin).
  bool get isStaff =>
      _staffSession != null && !(_staffSession?.isSuperAdmin ?? false);

  /// True when the signed-in user is a super admin.
  bool get isSuperAdmin => _staffSession?.isSuperAdmin ?? false;

  /// True when the signed-in user is a plain citizen.
  bool get isCitizen => _staffSession == null;

  // ── Existing public getters ───────────────────────────────────────────────

  BiometricAvailability? get availability => _availability;
  bool get appLockEnabled => _appLockEnabled;
  bool get rememberMe => _rememberMe;
  bool get securityLoading => _securityLoading;
  bool get securityBusy => _securityBusy;
  String? get securityError => _securityError;
  StaffSession? get staffSession => _staffSession;

  bool get smartCaptureEnabled => _smartCaptureEnabled;
  bool get smartCaptureLoading => _smartCaptureLoading;

  DataExportRequest? get latestExport => _latestExport;
  String? get registeredEmail => _registeredEmail;
  bool get exportLoading => _exportLoading;
  bool get exportBusy => _exportBusy;
  String? get exportError => _exportError;

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  void start() {
    loadSecurity();
    loadExportState();
    loadSmartCapture();
    _loadDevMode();
  }

  Future<void> _loadDevMode() async {
    final enabled = await _devService.load();
    if (_disposed) return;
    _devModeEnabled = enabled;
    _devModeLoading = false;
    if (enabled) await _loadDevCredentials();
    notifyListeners();
  }

  Future<void> _loadDevCredentials() async {
    _devCredentials = await DeveloperModeService.loadCredentials();
    if (!_disposed) notifyListeners();
  }

  // ── Version tap counter ───────────────────────────────────────────────────

  /// Call this each time the user taps the app-version row.
  ///
  /// Returns taps still needed, or 0 when the toggle has just been unlocked.
  int recordVersionTap() {
    if (devModeRevealed) return 0;
    _versionTapCount++;
    notifyListeners();
    return devModeTapsRemaining;
  }

  // ── Developer mode toggle ─────────────────────────────────────────────────

  Future<void> setDevMode(bool next) async {
    if (!devModeRevealed && next) return;
    _devModeEnabled = next;
    notifyListeners();
    await _devService.save(next);
    if (next && _devCredentials == null) await _loadDevCredentials();
  }

  // ── Developer account switch ──────────────────────────────────────────────

  /// Switches to one of the three developer test accounts using real Firebase
  /// Auth. The previous session is preserved in memory; only the Firebase Auth
  /// session and stored StaffSession are replaced.
  Future<DevSwitchResult> switchDevAccount(DevAccountRole role) async {
    if (_devSwitchBusy) return const DevSwitchFailed('Already switching.');
    final creds = _devCredentials;
    if (creds == null) {
      return const DevSwitchFailed(
        'dev_credentials.json not found. Create it at the project root.',
      );
    }

    _devSwitchBusy = true;
    _devSwitchError = null;
    notifyListeners();

    try {
      switch (role) {
        case DevAccountRole.citizen:
          await const AuthService().signOut();
          await const SessionService().clearStaffSession();
          await _fbSignIn(creds.citizen.email, creds.citizen.password);
          _staffSession = null;

        case DevAccountRole.staff:
          final session = await const StaffAuthService().signInWithEmail(
            email: creds.staff.email,
            password: creds.staff.password,
          );
          await const SessionService().saveStaffSession(
            identifier: creds.staff.email,
            isPhone: false,
            isSuperAdmin: false,
          );
          _staffSession = session;

        case DevAccountRole.superAdmin:
          final session = await const StaffAuthService().signInWithEmail(
            email: creds.superAdmin.email,
            password: creds.superAdmin.password,
          );
          await const SessionService().saveStaffSession(
            identifier: creds.superAdmin.email,
            isPhone: false,
            isSuperAdmin: true,
          );
          _staffSession = session;
      }

      if (_disposed) return DevSwitchSuccess(role);
      _devSwitchBusy = false;
      notifyListeners();
      return DevSwitchSuccess(role);
    } on AuthFailure catch (e) {
      if (_disposed) return DevSwitchFailed(e.message);
      _devSwitchBusy = false;
      _devSwitchError = e.message;
      notifyListeners();
      return DevSwitchFailed(e.message);
    } catch (e) {
      final msg = 'Switch failed: $e';
      if (_disposed) return DevSwitchFailed(msg);
      _devSwitchBusy = false;
      _devSwitchError = msg;
      notifyListeners();
      return DevSwitchFailed(msg);
    }
  }

  /// Direct Firebase Auth sign-in used only for the dev citizen path (bypasses
  /// the central worker that the production sign-in flow requires).
  static Future<void> _fbSignIn(String email, String password) async {
    try {
      await fb.FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email.trim().toLowerCase(),
        password: password,
      );
    } on fb.FirebaseAuthException catch (e) {
      throw AuthFailure(AuthService.friendlyMessage(e));
    }
  }

  // ── Smart Capture ─────────────────────────────────────────────────────────

  Future<void> loadSmartCapture() async {
    final enabled = await sessionService.loadSmartCapture();
    if (_disposed) return;
    _smartCaptureEnabled = enabled;
    _smartCaptureLoading = false;
    notifyListeners();
  }

  Future<void> setSmartCapture(bool next) async {
    if (_smartCaptureLoading || _smartCaptureEnabled == next) return;
    _smartCaptureEnabled = next;
    notifyListeners();
    await sessionService.saveSmartCapture(next);
  }

  void onResumed() {
    if (!_securityBusy) loadSecurity();
    if (!_exportBusy) loadExportState();
  }

  // ── Security ──────────────────────────────────────────────────────────────

  Future<void> loadSecurity() async {
    final availabilityFuture = _biometrics.availability();
    final appLockFuture = sessionService.loadAppLock();
    final rememberFuture = sessionService.loadRememberMe();
    final staffSessionFuture = sessionService.loadStaffSession();

    final availability = await availabilityFuture;
    final appLock = await appLockFuture;
    final rememberMe = await rememberFuture;
    final staffSession = await staffSessionFuture;
    if (_disposed) return;

    _availability = availability;
    _appLockEnabled = appLock;
    _rememberMe = rememberMe;
    _staffSession = staffSession;
    _securityLoading = false;
    notifyListeners();
  }

  Future<String?> setAppLock(bool next) async {
    if (_securityBusy) return null;

    final availability = _availability;
    if (next && !_rememberMe) {
      return 'Turn on Remember me first: sign in again and choose Remember me.';
    }
    if (next && (availability == null || !availability.isSupported)) {
      return 'Add a fingerprint, face scan, or screen lock PIN in your phone '
          'settings first.';
    }

    _securityBusy = true;
    _securityError = null;
    notifyListeners();

    if (availability != null && availability.isSupported) {
      final outcome = await _biometrics.authenticate(
        reason: next
            ? 'Turn on app lock for NagarSathi'
            : 'Turn off app lock for NagarSathi',
      );
      if (!outcome.success) {
        _securityBusy = false;
        _securityError = outcome.message;
        notifyListeners();
        return outcome.message ?? 'Could not verify it is you.';
      }
    }

    await sessionService.saveAppLock(next);
    if (_disposed) return null;
    _securityBusy = false;
    _appLockEnabled = next;
    notifyListeners();
    return next
        ? 'App lock is on. NagarSathi will ask for your device lock when it '
              'reopens.'
        : 'App lock is off. Remember me will open this device directly.';
  }

  // ── Export ────────────────────────────────────────────────────────────────

  Future<void> loadExportState() async {
    final latestFuture = _dataExportService.loadLatestExport();
    final emailFuture = _dataExportService.resolveRegisteredEmail();

    final latest = await latestFuture;
    final email = await emailFuture;
    if (_disposed) return;

    _latestExport = latest;
    _registeredEmail = email;
    _exportLoading = false;
    notifyListeners();
  }

  Future<ExportRequestResult> requestDataExport(String localeCode) async {
    if (_exportBusy) return const ExportRequestFailed(null);
    _exportBusy = true;
    _exportError = null;
    notifyListeners();

    try {
      final exportRequest = await _dataExportService.requestExport(
        locale: localeCode,
      );
      if (_disposed) return ExportRequested(exportRequest.email);
      _exportBusy = false;
      _latestExport = exportRequest;
      _registeredEmail = exportRequest.email;
      notifyListeners();
      return ExportRequested(exportRequest.email);
    } on DataExportFailure catch (error) {
      if (_disposed) return ExportRequestFailed(error.message);
      _exportBusy = false;
      _exportError = error.message;
      notifyListeners();
      return ExportRequestFailed(error.message);
    } catch (_) {
      if (_disposed) return const ExportRequestFailed(null);
      _exportBusy = false;
      notifyListeners();
      return const ExportRequestFailed(null);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
