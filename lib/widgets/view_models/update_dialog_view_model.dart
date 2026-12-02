import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/app_update.dart';
import '../../services/update_service.dart';

/// How an "update now" attempt ended, so the view knows whether to pop.
enum UpdateDownloadOutcome { installed, cancelled, failed, busy }

/// Owns the update sheet's download/install state and wording.
///
/// The press-and-hold animation and the route pop stay in the view.
class UpdateDialogViewModel extends ChangeNotifier {
  UpdateDialogViewModel({required this.update, required this.service});

  final AppUpdate update;
  final UpdateService service;

  bool _downloading = false;
  double _progress = 0;
  String? _error;
  String? _apkPath;
  bool _installerOpened = false;
  bool _readyFromBackground = false;
  bool _disposed = false;

  bool get downloading => _downloading;
  double get progress => _progress;
  String? get error => _error;
  bool get installerOpened => _installerOpened;
  bool get readyFromBackground => _readyFromBackground;

  /// Required updates cannot be dismissed, so no hold gesture is offered.
  bool get canHoldToCancel => !update.isPriority;

  String get notes {
    final cleaned = update.notes
        .replaceAll(RegExp(r'^#+\s*', multiLine: true), '')
        .replaceAll('**', '')
        .trim();
    return cleaned.isEmpty
        ? 'Bug fixes and performance improvements.'
        : cleaned;
  }

  String get sizeLabel {
    final size = update.sizeLabel;
    return size.isEmpty ? 'the latest version' : size;
  }

  /// Uses an APK the periodic background job already downloaded, so the
  /// citizen goes straight to the installer.
  void start() {
    unawaited(_reuseBackgroundDownload());
  }

  Future<void> _reuseBackgroundDownload() async {
    final path = await service.downloadedApkFor(update);
    if (_disposed || path == null) return;
    _apkPath = path;
    _readyFromBackground = true;
    _notify();
  }

  Future<UpdateDownloadOutcome> updateNow() async {
    if (_downloading) return UpdateDownloadOutcome.busy;
    _downloading = true;
    _progress = 0;
    _error = null;
    _installerOpened = false;
    _notify();

    try {
      var path = _apkPath;
      if (path == null) {
        path = await service.downloadApk(
          update,
          onProgress: (progress) {
            if (_disposed) return;
            _progress = progress;
            _notify();
          },
        );
        if (_disposed) return UpdateDownloadOutcome.cancelled;
        _apkPath = path;
      }

      await service.installApk(path);
      if (_disposed) return UpdateDownloadOutcome.cancelled;

      _downloading = false;
      _installerOpened = true;
      _notify();
      return UpdateDownloadOutcome.installed;
    } on UpdateCancelled {
      if (_disposed) return UpdateDownloadOutcome.cancelled;
      _downloading = false;
      _progress = 0;
      _notify();
      return UpdateDownloadOutcome.cancelled;
    } catch (error) {
      if (_disposed) return UpdateDownloadOutcome.failed;
      _downloading = false;
      _error = error.toString();
      _notify();
      return UpdateDownloadOutcome.failed;
    }
  }

  Future<void> openInstaller() async {
    final path = _apkPath;
    if (path == null) return;
    try {
      await service.installApk(path);
      if (_disposed) return;
      _installerOpened = true;
      _error = null;
      _notify();
    } catch (error) {
      if (_disposed) return;
      _installerOpened = false;
      _error = error.toString();
      _notify();
    }
  }

  Future<void> later() async {
    await service.snooze(update);
  }

  Future<void> openReleasePage() async {
    try {
      await service.openReleasePage(update);
    } catch (error) {
      if (_disposed) return;
      _error = error.toString();
      _notify();
    }
  }

  void cancelDownload() {
    if (_downloading) service.cancelDownload();
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
