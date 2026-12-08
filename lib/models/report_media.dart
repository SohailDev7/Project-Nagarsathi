import 'dart:convert';
import 'dart:typed_data';

/// Whether an attachment is a still photo, a short video clip, or the citizen's
/// spoken description.
enum ReportMediaKind { photo, video, voice }

/// One attachment on a report.
///
/// Photos keep their (compressed) bytes so the preview strip and the review
/// step can draw them without touching the file system. Videos are referenced
/// by the temp file path the picker returned, because a 20 MB clip has no
/// business sitting in the saved draft.
class ReportMedia {
  const ReportMedia({
    required this.kind,
    required this.name,
    this.bytes,
    this.path,
    this.durationSeconds,
  });

  final ReportMediaKind kind;
  final String name;

  /// Bytes of a photo. Null for videos.
  final Uint8List? bytes;

  /// Local file path of a video. Null for photos.
  final String? path;

  final int? durationSeconds;

  bool get isPhoto => kind == ReportMediaKind.photo;

  bool get isVideo => kind == ReportMediaKind.video;

  bool get isVoice => kind == ReportMediaKind.voice;

  int get byteSize => bytes?.length ?? 0;

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'name': name,
    if (bytes != null) 'photo': base64Encode(bytes!),
    if (path != null) 'path': path,
    if (durationSeconds != null) 'duration': durationSeconds,
  };

  static ReportMedia? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['name'] is String ? raw['name'] as String : '';
    final kind = raw['kind'] == ReportMediaKind.video.name
        ? ReportMediaKind.video
        : raw['kind'] == ReportMediaKind.voice.name
        ? ReportMediaKind.voice
        : null;
    if (kind != null) {
      final path = raw['path'] is String ? raw['path'] as String : '';
      if (path.isEmpty) return null;
      final duration = raw['duration'];
      return ReportMedia(
        kind: kind,
        name: name.isEmpty ? path.split(RegExp(r'[\\/]')).last : name,
        path: path,
        durationSeconds: duration is num ? duration.toInt() : null,
      );
    }

    final bytes = decodeBase64(raw['photo']);
    if (bytes == null) return null;
    return ReportMedia(kind: ReportMediaKind.photo, name: name, bytes: bytes);
  }

  /// Decodes a base64 payload stored in a draft or in the offline queue.
  static Uint8List? decodeBase64(Object? value) {
    if (value is! String || value.isEmpty) return null;
    try {
      final bytes = base64Decode(value);
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }
}

/// Attachment rules for one report: up to five photos, one short video, and one
/// voice note.
abstract final class ReportMediaPolicy {
  static const maxPhotos = 5;

  /// Longest video the wizard accepts.
  static const maxVideoSeconds = 15;

  static const maxVideoBytes = 20 * 1024 * 1024;

  /// Longest voice note, matching the speech service's synchronous limit.
  static const maxVoiceSeconds = 60;

  /// Ceiling for one 16 kHz WAV note (a full minute is about 1.9 MB).
  static const maxVoiceBytes = 4 * 1024 * 1024;

  /// Ceiling for one *compressed* photo.
  static const maxPhotoBytes = 5 * 1024 * 1024;

  static int photoCount(Iterable<ReportMedia> media) =>
      media.where((item) => item.isPhoto).length;

  static int videoCount(Iterable<ReportMedia> media) =>
      media.where((item) => item.isVideo).length;

  static bool canAddPhoto(Iterable<ReportMedia> media) =>
      photoCount(media) < maxPhotos;

  static bool canAddVideo(Iterable<ReportMedia> media) => videoCount(media) < 1;

  static int voiceCount(Iterable<ReportMedia> media) =>
      media.where((item) => item.isVoice).length;

  static bool canAddVoiceNote(Iterable<ReportMedia> media) =>
      voiceCount(media) < 1;

  /// The report's single voice note, when one is attached.
  static ReportMedia? voiceNote(Iterable<ReportMedia> media) {
    for (final item in media) {
      if (item.isVoice) return item;
    }
    return null;
  }

  static bool photoFits(int bytes) => bytes <= maxPhotoBytes;

  static bool videoFits(int bytes) => bytes <= maxVideoBytes;

  static bool voiceFits(int bytes) => bytes <= maxVoiceBytes;
}
