import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:workmanager/workmanager.dart';

import '../constants/update_config.dart';
import '../model/app_update.dart';

/// Entry point Android calls when the background update check runs.
@pragma('vm:entry-point')
void backgroundUpdateDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    if (task != BackgroundUpdateService.taskName) return true;
    return BackgroundUpdateService.runInBackground();
  });
}

/// Snapshot of what the background job knows.
class BackgroundUpdateState {
  const BackgroundUpdateState({this.installedVersion, this.version, this.path});

  /// The version the app itself is running, written by the foreground app.
  final String? installedVersion;

  /// A version whose APK is already downloaded.
  final String? version;

  /// Absolute path of the downloaded APK, if [version] is set.
  final String? path;

  factory BackgroundUpdateState.fromJson(Map<String, dynamic> json) {
    return BackgroundUpdateState(
      installedVersion: json['installed'] as String?,
      version: json['version'] as String?,
      path: json['path'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'installed': installedVersion,
    'version': version,
    'path': path,
  };
}

/// Downloads a newer release APK while NagarSathi is closed.
///
/// Android runs the periodic task through WorkManager in a background isolate.
/// That isolate cannot rely on plugins, so the job talks to GitHub with plain
/// `http` and keeps its state in a JSON file beside the download. The next time
/// the app opens, [takeDownloadedApk] hands the finished file to the installer,
/// so the citizen skips the wait.
///
/// Everything here is best-effort: Doze, battery savers and OEM background
/// limits can delay or skip a run, which is why the foreground update dialog
/// still downloads on demand.
abstract final class BackgroundUpdateService {
  static const taskName = 'nagarsathi-background-update';
  static const uniqueName = 'nagarsathi-background-update';
  static const _stateFileName = 'nagarsathi-background-update.json';
  static const _maxApkBytes = 300 * 1024 * 1024;

  static File get _stateFile => File(
    '${Directory.systemTemp.path}${Platform.pathSeparator}$_stateFileName',
  );

  static Map<String, String> get _githubHeaders => {
    'Accept': 'application/vnd.github+json',
    'X-GitHub-Api-Version': '2022-11-28',
    'User-Agent': 'NagarSathi',
    if (UpdateConfig.proxyUrl.isEmpty && UpdateConfig.githubToken.isNotEmpty)
      'Authorization': 'Bearer ${UpdateConfig.githubToken}',
  };

  /// Registers the periodic background check. Safe to call on every launch;
  /// Android keeps the existing schedule instead of stacking duplicates.
  static Future<void> schedule() async {
    if (!Platform.isAndroid || !UpdateConfig.isConfigured) return;
    try {
      await Workmanager().initialize(backgroundUpdateDispatcher);
      await Workmanager().registerPeriodicTask(
        uniqueName,
        taskName,
        frequency: const Duration(hours: 6),
        initialDelay: const Duration(minutes: 15),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
        constraints: Constraints(
          networkType: NetworkType.connected,
          requiresBatteryNotLow: true,
        ),
      );
    } catch (error) {
      debugPrint('Background update scheduling unavailable: $error');
    }
  }

  /// Records the running version so the background isolate can compare releases
  /// without the package_info plugin. Also drops a finished download once that
  /// version is actually installed.
  static Future<void> rememberInstalledVersion() async {
    if (!Platform.isAndroid) return;
    try {
      final info = await PackageInfo.fromPlatform();
      final buildNumber = info.buildNumber.trim();
      final version = AppVersion.tryParseTag(
        buildNumber.isEmpty ? info.version : '${info.version}+$buildNumber',
      );
      if (version == null) return;

      final state = await _readState();
      var downloadedVersion = state.version;
      var downloadedPath = state.path;
      if (downloadedVersion == version.display) {
        if (downloadedPath != null) await _deleteQuietly(downloadedPath);
        downloadedVersion = null;
        downloadedPath = null;
      }

      await _writeState(
        BackgroundUpdateState(
          installedVersion: version.display,
          version: downloadedVersion,
          path: downloadedPath,
        ),
      );
    } catch (error) {
      debugPrint('Could not record the installed version: $error');
    }
  }

  /// WorkManager task body: check GitHub, download once, remember the file.
  ///
  /// Always returns true so a dead network does not make Android retry forever;
  /// the next scheduled run and the foreground dialog cover failures.
  static Future<bool> runInBackground() async {
    if (!Platform.isAndroid || !UpdateConfig.isConfigured) return true;

    final state = await _readState();
    final installed = AppVersion.tryParseTag(state.installedVersion ?? '');
    if (installed == null) return true;

    final client = http.Client();
    try {
      final response = await client
          .get(UpdateConfig.releasesApi, headers: _githubHeaders)
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        debugPrint('Background update check: HTTP ${response.statusCode}');
        return true;
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! List) return true;

      final update = selectUpdateFromReleases(
        decoded,
        installed,
        fallbackReleaseUrl: UpdateConfig.releasesUrl,
      );
      if (update == null) return true;

      if (state.version == update.version.display &&
          await _isUsableApk(state.path)) {
        return true; // already waiting for the citizen to install it
      }

      final file = await _download(client, update);
      if (file == null) return true;

      await _writeState(
        BackgroundUpdateState(
          installedVersion: state.installedVersion,
          version: update.version.display,
          path: file.path,
        ),
      );
      debugPrint('Background update: downloaded ${update.version.display}');
      return true;
    } catch (error) {
      debugPrint('Background update check failed: $error');
      return true;
    } finally {
      client.close();
    }
  }

  /// Copies a background-downloaded APK into the app's own temp directory and
  /// returns its path, or null when there is nothing ready for [update].
  static Future<String?> takeDownloadedApk(AppUpdate update) async {
    if (!Platform.isAndroid) return null;
    try {
      final state = await _readState();
      if (state.version != update.version.display) return null;

      final sourcePath = state.path;
      if (!await _isUsableApk(sourcePath)) return null;

      final directory = await getTemporaryDirectory();
      final destination = File(
        '${directory.path}${Platform.pathSeparator}'
        'nagarsathi-${update.version.display}.apk',
      );
      final source = File(sourcePath!);
      if (source.path != destination.path) {
        if (await destination.exists()) await destination.delete();
        await source.copy(destination.path);
      }
      return destination.path;
    } catch (error) {
      debugPrint('Could not reuse the background update: $error');
      return null;
    }
  }

  static Future<File?> _download(http.Client client, AppUpdate update) async {
    final target = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}'
      'nagarsathi-${update.version.display}.apk',
    );
    final part = File('${target.path}.part');
    IOSink? sink;

    try {
      if (await target.exists()) await target.delete();
      if (await part.exists()) await part.delete();

      final request = http.Request('GET', Uri.parse(update.apkUrl));
      request.headers['User-Agent'] = 'NagarSathi';
      if (UpdateConfig.githubToken.isNotEmpty &&
          update.apkUrl.contains('github')) {
        request.headers['Authorization'] = 'Bearer ${UpdateConfig.githubToken}';
      }

      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) {
        debugPrint('Background update download: HTTP ${response.statusCode}');
        return null;
      }

      sink = part.openWrite();
      var received = 0;
      await for (final chunk in response.stream) {
        received += chunk.length;
        if (received > _maxApkBytes) {
          throw const FormatException('Update file is unexpectedly large.');
        }
        sink.add(chunk);
      }
      await sink.flush();
      await sink.close();
      sink = null;

      if (!await _isUsableApk(part.path)) {
        await _deleteQuietly(part.path);
        return null;
      }
      return await part.rename(target.path);
    } catch (error) {
      debugPrint('Background update download failed: $error');
      await sink?.close();
      await _deleteQuietly(part.path);
      return null;
    }
  }

  /// A file that is big enough, exists, and starts with the APK (ZIP) magic.
  static Future<bool> _isUsableApk(String? path) async {
    if (path == null || path.isEmpty) return false;
    final file = File(path);
    try {
      if (!await file.exists() || await file.length() < 1024) return false;
      final handle = await file.open();
      try {
        final magic = await handle.read(4);
        return magic.length == 4 &&
            magic[0] == 0x50 && // P
            magic[1] == 0x4B && // K
            magic[2] == 0x03 &&
            magic[3] == 0x04;
      } finally {
        await handle.close();
      }
    } catch (_) {
      return false;
    }
  }

  static Future<BackgroundUpdateState> _readState() async {
    try {
      final file = _stateFile;
      if (!await file.exists()) return const BackgroundUpdateState();
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return const BackgroundUpdateState();
      return BackgroundUpdateState.fromJson(
        decoded.map((key, value) => MapEntry('$key', value)),
      );
    } catch (_) {
      return const BackgroundUpdateState();
    }
  }

  static Future<void> _writeState(BackgroundUpdateState state) async {
    try {
      final file = _stateFile;
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(jsonEncode(state.toJson()), flush: true);
      if (await file.exists()) await file.delete();
      await temp.rename(file.path);
    } catch (error) {
      debugPrint('Could not save the background update state: $error');
    }
  }

  static Future<void> _deleteQuietly(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Cache cleanup is best effort.
    }
  }
}
