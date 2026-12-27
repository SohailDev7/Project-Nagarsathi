import 'dart:async';

import 'package:flutter/foundation.dart';

import '../model/app_update.dart';
import '../repo/update_service.dart';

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

  static const _defaultNote = 'Bug fixes and performance improvements.';

  String get notes {
    final cleaned = update.notes
        .replaceAll(RegExp(r'^#+\s*', multiLine: true), '')
        .replaceAll('**', '')
        .trim();
    return cleaned.isEmpty ? _defaultNote : cleaned;
  }

  /// One swipeable card per highlight from the release notes.
  ///
  /// Reads the "What's new" section when GitHub release notes have one,
  /// otherwise keeps the bullet list and drops download/build boilerplate.
  List<String> get whatsNewPages {
    final raw = update.notes
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    final lines = raw.split('\n').map((line) => line.trim()).toList();
    if (lines.every((line) => line.isEmpty)) return const [_defaultNote];

    final headingPattern = RegExp(
      r"^(what[\u2019']?s\s+new|whats\s+new|highlights|new in this version)$",
      caseSensitive: false,
    );
    final boilerplatePattern = RegExp(
      r'^(downloads?|builds?|installation|install|notes)$',
      caseSensitive: false,
    );
    final bulletPattern = RegExp(r'^[-*\u2022]\s*');

    String clean(String line) => line
        .replaceFirst(RegExp(r'^#+\s*'), '')
        .replaceFirst(bulletPattern, '')
        .replaceAll('**', '')
        .replaceAll('__', '')
        .replaceAll('`', '')
        .trim();

    String label(String line) =>
        clean(line).toLowerCase().replaceAll(RegExp(r'[:\s]+$'), '');

    var inWhatsNew = false;
    var skippingBoilerplate = false;
    var sawHeading = false;
    final collected = <String>[];
    final fallbackBullets = <String>[];
    final fallbackLines = <String>[];

    for (final line in lines) {
      if (line.isEmpty) continue;
      final heading = headingPattern.hasMatch(label(line));
      final boilerplate = boilerplatePattern.hasMatch(label(line));
      final isMarkdownHeading = RegExp(r'^#+\s*').hasMatch(line);

      if (heading) {
        sawHeading = true;
        inWhatsNew = true;
        skippingBoilerplate = false;
        continue;
      }
      if (boilerplate || isMarkdownHeading) {
        if (inWhatsNew) inWhatsNew = false;
        skippingBoilerplate = boilerplate;
        continue;
      }
      if (inWhatsNew) {
        final isBullet = bulletPattern.hasMatch(line);
        // A plain line after the bullets starts the next section.
        if (!isBullet && collected.isNotEmpty) {
          inWhatsNew = false;
          continue;
        }
        final text = clean(line);
        if (text.isNotEmpty) collected.add(text);
        continue;
      }
      if (skippingBoilerplate) continue;
      final lower = clean(line).toLowerCase();
      if (lower.startsWith('nagarsathi v')) continue;
      if (bulletPattern.hasMatch(line)) {
        final text = clean(line);
        if (text.isNotEmpty) fallbackBullets.add(text);
      } else {
        final text = clean(line);
        if (text.isNotEmpty) fallbackLines.add(text);
      }
    }

    final result = sawHeading
        ? collected
        : (fallbackBullets.isNotEmpty ? fallbackBullets : fallbackLines);
    return result.isEmpty ? const [_defaultNote] : result;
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
