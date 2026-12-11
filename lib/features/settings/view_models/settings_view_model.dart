import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_locale.dart';
import '../../../l10n/language_controller.dart';
import '../../../models/data_export_request.dart';
import '../../../services/auth_service.dart';
import '../../../services/biometric_service.dart';
import '../../../services/data_export_service.dart';
import '../../../services/session_service.dart';
import '../../../services/staff_auth_service.dart';
import '../../../theme/theme_controller.dart';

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

/// Owns the settings screen state: device lock availability, remember-me,
/// staff session, and the privacy data export.
class SettingsViewModel extends ChangeNotifier {
  SettingsViewModel({
    this.controller,
    this.languageController,
    this.sessionService = const SessionService(),
    BiometricService? biometricService,
    DataExportService? dataExportService,
    this.authService = const AuthService(),
  }) : _biometrics = biometricService ?? BiometricService(),
       _dataExportService = dataExportService ?? DataExportService();

  final ThemeController? controller;
  final LanguageController? languageController;
  final SessionService sessionService;
  final BiometricService _biometrics;
  final DataExportService _dataExportService;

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

  BiometricAvailability? get availability => _availability;
  bool get appLockEnabled => _appLockEnabled;
  bool get rememberMe => _rememberMe;
  bool get securityLoading => _securityLoading;
  bool get securityBusy => _securityBusy;
  String? get securityError => _securityError;
  StaffSession? get staffSession => _staffSession;

  /// Whether the AI photo helper is shown in the report screen.
  bool get smartCaptureEnabled => _smartCaptureEnabled;
  bool get smartCaptureLoading => _smartCaptureLoading;

  DataExportRequest? get latestExport => _latestExport;
  String? get registeredEmail => _registeredEmail;
  bool get exportLoading => _exportLoading;
  bool get exportBusy => _exportBusy;
  String? get exportError => _exportError;

  void start() {
    loadSecurity();
    loadExportState();
    loadSmartCapture();
  }

  Future<void> loadSmartCapture() async {
    final enabled = await sessionService.loadSmartCapture();
    if (_disposed) return;
    _smartCaptureEnabled = enabled;
    _smartCaptureLoading = false;
    notifyListeners();
  }

  /// Turns the AI photo helper on or off. The report screen reads the same
  /// stored choice, so it applies the next time the wizard opens.
  Future<void> setSmartCapture(bool next) async {
    if (_smartCaptureLoading || _smartCaptureEnabled == next) return;
    _smartCaptureEnabled = next;
    notifyListeners();
    await sessionService.saveSmartCapture(next);
  }

  /// Re-reads device security and export expiry state after returning to the
  /// app.
  void onResumed() {
    if (!_securityBusy) loadSecurity();
    if (!_exportBusy) loadExportState();
  }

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

  /// Turns the device-lock checkpoint on or off. Returns the message to show,
  /// or null when the change was refused before anything happened.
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

    // Turning the lock off is also a sensitive change, so ask the phone to
    // confirm the person at the device. If the phone has no lock at all there
    // is nothing to verify, and simply clearing the preference is safe.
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

  /// Asks the backend to prepare an export in the citizen's language.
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
