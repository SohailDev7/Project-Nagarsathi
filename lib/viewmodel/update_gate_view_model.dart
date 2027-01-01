import 'dart:async';

import 'package:flutter/foundation.dart';

import '../model/app_update.dart';
import '../repo/background_update_service.dart';
import '../repo/emergency_alert_service.dart';
import '../repo/release_notification_service.dart';
import '../repo/report_notification_service.dart';
import '../repo/shorebird_service.dart';
import '../repo/update_service.dart';

/// Owns the startup and resume update checks, including release-notification
/// setup and the pending prompt state.
///
/// The view keeps the lifecycle observer and shows the dialog/snackbar; it
/// takes whatever this view model publishes through [takePendingUpdate] and
/// [takePatchNotice].
class UpdateGateViewModel extends ChangeNotifier {
  UpdateGateViewModel({
    UpdateService? service,
    ReleaseNotificationService? releaseNotifications,
  }) : service = service ?? UpdateService(),
       _releaseNotifications =
           releaseNotifications ?? ReleaseNotificationService.instance;

  final UpdateService service;
  final ReleaseNotificationService _releaseNotifications;

  Timer? _startupDelay;
  bool _busy = false;
  bool _disposed = false;
  AppUpdate? _pendingUpdate;
  String? _patchNotice;

  /// Deferred update & push-notification setup so initial route transitions
  /// never contend with network/storage startup work.
  void start() {
    // Report and release push listeners must be ready before the first
    // foreground message can arrive, not after the splash delay.
    unawaited(_initReleaseNotifications());
    _startupDelay = Timer(const Duration(milliseconds: 900), () {
      if (_disposed) return;
      unawaited(_runChecks());
    });

    // Keeps a downloaded APK ready for the next update prompt and schedules the
    // periodic check that downloads while the app is closed. Both are no-ops
    // outside Android and when GitHub releases are not configured.
    unawaited(BackgroundUpdateService.rememberInstalledVersion());
    unawaited(BackgroundUpdateService.schedule());
  }

  /// Runs a lighter check when the app comes back to the foreground.
  void onResumed() {
    unawaited(_runChecks(checkPatch: false));
  }

  /// Returns the update the view should prompt for, if any.
  AppUpdate? takePendingUpdate() {
    final update = _pendingUpdate;
    _pendingUpdate = null;
    return update;
  }

  /// Returns the patch snackbar text, if any.
  String? takePatchNotice() {
    final notice = _patchNotice;
    _patchNotice = null;
    return notice;
  }

  Future<void> _initReleaseNotifications() async {
    await _releaseNotifications.initialize(
      onUpdateNotificationTap: () {
        if (_disposed) return;
        unawaited(
          _runChecks(checkPatch: false, force: true, forcePrompt: true),
        );
      },
      onForegroundReleasePush: () async {
        if (_disposed) return;
        await _runChecks(checkPatch: false, force: true);
      },
      onReportNotificationTap: (payload) {
        ReportNotificationCoordinator.instance.handleTap(payload);
      },
    );
    // US-38: emergency responder alerts listen on the same global FCM stream.
    await EmergencyAlertService.instance.initialize();
  }

  Future<void> _runChecks({
    bool checkPatch = true,
    bool force = false,
    bool forcePrompt = false,
  }) async {
    if (_busy) return;
    _busy = true;

    try {
      if (checkPatch) {
        final patch = await ShorebirdService.syncPatch();
        if (!_disposed) _announcePatch(patch);
      }

      final update = await service.checkForUpdate(force: force);
      if (_disposed || update == null) return;

      final shouldPrompt = forcePrompt || await service.shouldPrompt(update);
      // Every new release lands in the bell and gets one system notification.
      // When a dialog opens right away the banner is skipped so the citizen
      // does not see two alerts at once; a snoozed release still gets a banner.
      await _releaseNotifications.notifyIfNewRelease(
        update,
        showBanner: !shouldPrompt,
      );
      if (!shouldPrompt || _disposed) return;

      _pendingUpdate = update;
      _notify();
    } catch (error) {
      debugPrint('Update check failed: $error');
    } finally {
      _busy = false;
    }
  }

  void _announcePatch(PatchUpdateResult result) {
    final message = switch (result) {
      PatchUpdateResult.downloaded =>
        'A code update was downloaded. It will apply the next time '
            'NagarSathi starts.',
      PatchUpdateResult.restartRequired =>
        'A code update is ready. Restart NagarSathi to apply it.',
      _ => null,
    };
    if (message == null) return;

    _patchNotice = message;
    _notify();
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _startupDelay?.cancel();
    unawaited(_releaseNotifications.dispose());
    unawaited(EmergencyAlertService.instance.dispose());
    service.dispose();
    super.dispose();
  }
}
