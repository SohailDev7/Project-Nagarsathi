import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// A finished voice note on disk, ready to upload and transcribe.
class RecordedVoiceNote {
  const RecordedVoiceNote({
    required this.path,
    required this.bytes,
    required this.duration,
  });

  final String path;
  final Uint8List bytes;
  final Duration duration;
}

/// Starts and stops the citizen's voice note.
///
/// The wizard talks to this interface rather than to the plugin so widget
/// tests can supply a fake recorder and never touch the microphone.
abstract class ReportVoiceRecorder {
  Future<bool> hasPermission();

  Future<void> start();

  /// Stops the take and returns it, or null when nothing usable was recorded.
  Future<RecordedVoiceNote?> stop();

  /// Stops the take and throws it away.
  Future<void> cancel();

  Future<void> dispose();
}

/// [ReportVoiceRecorder] backed by the `record` plugin.
class RecordPackageVoiceRecorder implements ReportVoiceRecorder {
  RecordPackageVoiceRecorder({AudioRecorder? recorder})
    : _recorder = recorder ?? AudioRecorder();

  /// 16 kHz mono WAV.
  ///
  /// WAV is what Google Speech-to-Text accepts as `LINEAR16` on its synchronous
  /// endpoint, and it needs no platform codec on either Android or iOS. A full
  /// 60-second note is about 1.9 MB, which the worker and Cloudinary both take.
  static const config = RecordConfig(
    encoder: AudioEncoder.wav,
    sampleRate: 16000,
    numChannels: 1,
    echoCancel: true,
    noiseSuppress: true,
  );

  final AudioRecorder _recorder;
  String? _path;
  DateTime? _startedAt;

  @override
  Future<bool> hasPermission() => _recorder.hasPermission();

  @override
  Future<void> start() async {
    final previous = _path;
    if (previous != null) await _delete(previous);

    final directory = await getTemporaryDirectory();
    final path =
        '${directory.path}${Platform.pathSeparator}'
        'report_voice_${DateTime.now().millisecondsSinceEpoch}.wav';
    await _recorder.start(config, path: path);
    _path = path;
    _startedAt = DateTime.now();
  }

  @override
  Future<RecordedVoiceNote?> stop() async {
    final startedAt = _startedAt;
    String? path;
    try {
      path = await _recorder.stop() ?? _path;
    } catch (_) {
      path = _path;
    }
    _path = null;
    _startedAt = null;
    if (path == null || path.isEmpty) return null;

    try {
      final file = File(path);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;
      return RecordedVoiceNote(
        path: path,
        bytes: bytes,
        duration: startedAt == null
            ? Duration.zero
            : DateTime.now().difference(startedAt),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> cancel() async {
    final path = _path;
    _path = null;
    _startedAt = null;
    try {
      await _recorder.stop();
    } catch (_) {
      // The recorder may already be idle; the file still gets removed.
    }
    if (path != null) await _delete(path);
  }

  @override
  Future<void> dispose() => _recorder.dispose();

  static Future<void> _delete(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // A temp file that cannot be removed is harmless.
    }
  }
}
