import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Raised when Cloudinary rejects an upload or cannot be reached.
class CloudinaryException implements Exception {
  const CloudinaryException(this.message);

  final String message;

  @override
  String toString() => 'CloudinaryException: $message';
}

/// A report photo that was uploaded to Cloudinary.
///
/// [url] is the full-size delivery URL (capped at 1600 px wide) and
/// [thumbnailUrl] the same asset cropped for feed cards, so a report never
/// downloads the original. [publicId] is kept so the photo can be deleted by
/// the trusted backend later.
class CloudinaryPhoto {
  const CloudinaryPhoto({
    required this.url,
    required this.thumbnailUrl,
    required this.publicId,
  });

  final String url;
  final String thumbnailUrl;
  final String publicId;
}

/// A report video that was uploaded to Cloudinary.
///
/// Videos are stored on the CDN exactly like photos, so a report document only
/// ever carries URLs.
class CloudinaryVideo {
  const CloudinaryVideo({required this.url, required this.publicId});

  final String url;
  final String publicId;
}

/// A report voice note that was uploaded to Cloudinary.
///
/// Audio is stored through Cloudinary's video endpoint, which is the one that
/// serves playable media URLs.
class CloudinaryVoiceNote {
  const CloudinaryVoiceNote({required this.url, required this.publicId});

  final String url;
  final String publicId;
}

/// Uploads citizen images to Cloudinary and returns delivery URLs.
///
/// Two unsigned upload presets keep each upload path separate:
///
/// * `nagarsathi-avatars` (asset folder `nagarsathi/avatars`) for profile
///   photos, returned as 400×400 face-cropped squares.
/// * `nagarsathi-reports` (asset folder `nagarsathi/reports`) for report
///   photos, returned at up to 1600 px wide plus a card thumbnail.
///
/// Both can be overridden with `--dart-define`:
///
/// ```text
/// flutter run --dart-define=CLOUDINARY_CLOUD_NAME=your-cloud \
///             --dart-define=CLOUDINARY_UPLOAD_PRESET=nagarsathi-avatars \
///             --dart-define=CLOUDINARY_REPORTS_UPLOAD_PRESET=nagarsathi-reports
/// ```
///
/// Uploading from a mobile client must stay unsigned: an API secret can never
/// ship in the app bundle. When a preset is missing that path simply reports
/// itself as unconfigured instead of failing at runtime.
class CloudinaryService {
  CloudinaryService({
    String? cloudName,
    String? uploadPreset,
    String? reportUploadPreset,
    this.client,
  }) : cloudName = (cloudName ?? defaultCloudName).trim(),
       uploadPreset = (uploadPreset ?? defaultUploadPreset).trim(),
       reportUploadPreset = (reportUploadPreset ?? defaultReportUploadPreset)
           .trim();

  static const defaultCloudName = String.fromEnvironment(
    'CLOUDINARY_CLOUD_NAME',
    defaultValue: 'dci0jcm2v',
  );

  static const defaultUploadPreset = String.fromEnvironment(
    'CLOUDINARY_UPLOAD_PRESET',
    defaultValue: 'nagarsathi-avatars',
  );

  static const defaultReportUploadPreset = String.fromEnvironment(
    'CLOUDINARY_REPORTS_UPLOAD_PRESET',
    defaultValue: 'nagarsathi-reports',
  );

  /// Cloudinary folder that keeps every citizen avatar together.
  static const avatarFolder = 'nagarsathi/avatars';

  /// Cloudinary folder that report photos land in (set on the reports preset).
  static const reportFolder = 'nagarsathi/reports';

  /// Downscales and compresses the stored avatar when it is delivered.
  static const avatarTransformation = 'c_fill,w_400,h_400,q_auto,f_auto';

  /// Keeps the whole report photo but caps the delivered width at 1600 px.
  static const reportTransformation = 'c_limit,w_1600,q_auto,f_auto';

  /// Card-sized crop of a report photo for feeds and lists.
  static const reportThumbnailTransformation =
      'c_fill,w_480,h_320,q_auto,f_auto';

  /// Clips are re-encoded on delivery; mp4 stays the source of truth.
  static const reportVideoTransformation = 'q_auto';

  /// Voice notes keep their WAV source and are delivered as-is.
  static const reportVoiceTransformation = 'q_auto';

  static final CloudinaryService instance = CloudinaryService();

  final String cloudName;
  final String uploadPreset;
  final String reportUploadPreset;

  /// Overridable for tests; production uses a short-lived [http.Client].
  final http.Client? client;

  bool get isConfigured => cloudName.isNotEmpty && uploadPreset.isNotEmpty;

  bool get isReportUploadConfigured =>
      cloudName.isNotEmpty && reportUploadPreset.isNotEmpty;

  /// Uploads a profile photo and returns the 400×400 delivery URL.
  ///
  /// Throws [CloudinaryException] when the upload fails; callers keep the
  /// device copy so the citizen still sees their new photo.
  Future<String> uploadAvatar(Uint8List bytes, {required String uid}) async {
    final upload = await _upload(
      bytes,
      preset: uploadPreset,
      folder: avatarFolder,
      publicIdPrefix: 'avatar_${_safeId(uid)}',
      filename: 'avatar.png',
      configured: isConfigured,
    );
    return _deliver(upload, avatarTransformation);
  }

  /// Uploads one report photo and returns its full and thumbnail URLs.
  ///
  /// [reportId] groups the photos of a single report through the public ID, so
  /// the trusted backend can find and delete them later. Photos are delivered
  /// through Cloudinary transformations, so the report stores URLs only.
  Future<CloudinaryPhoto> uploadReportPhoto(
    Uint8List bytes, {
    required String reportId,
  }) async {
    final upload = await _upload(
      bytes,
      preset: reportUploadPreset,
      publicIdPrefix: 'report_${_safeId(reportId)}',
      filename: 'report.png',
      configured: isReportUploadConfigured,
    );
    return CloudinaryPhoto(
      url: _deliver(upload, reportTransformation),
      thumbnailUrl: _deliver(upload, reportThumbnailTransformation),
      publicId: upload.publicId,
    );
  }

  /// Uploads the short clip attached to a report.
  ///
  /// Videos take the same unsigned preset but go to Cloudinary's video
  /// endpoint, which is what makes the returned URL playable.
  Future<CloudinaryVideo> uploadReportVideo(
    Uint8List bytes, {
    required String reportId,
  }) async {
    final upload = await _upload(
      bytes,
      preset: reportUploadPreset,
      publicIdPrefix: 'report_${_safeId(reportId)}',
      filename: 'report.mp4',
      configured: isReportUploadConfigured,
      resourceType: 'video',
      timeout: const Duration(seconds: 180),
    );
    return CloudinaryVideo(
      url: _deliver(upload, reportVideoTransformation, resourceType: 'video'),
      publicId: upload.publicId,
    );
  }

  /// Uploads the citizen's voice note.
  ///
  /// Audio takes the same unsigned preset as photos but goes to Cloudinary's
  /// video endpoint with a `.wav` filename, so the report can store a plain
  /// playback URL like it does for photos and clips.
  Future<CloudinaryVoiceNote> uploadReportVoiceNote(
    Uint8List bytes, {
    required String reportId,
  }) async {
    final upload = await _upload(
      bytes,
      preset: reportUploadPreset,
      publicIdPrefix: 'report_${_safeId(reportId)}',
      filename: 'report.wav',
      configured: isReportUploadConfigured,
      resourceType: 'video',
      timeout: const Duration(seconds: 180),
    );
    return CloudinaryVoiceNote(
      url: _deliver(
        upload,
        reportVoiceTransformation,
        resourceType: 'video',
      ),
      publicId: upload.publicId,
    );
  }

  /// Adds the avatar transformation to a Cloudinary `secure_url` so the app
  /// never downloads the original full-size upload.
  static String avatarDeliveryUrl(String secureUrl) {
    const marker = '/image/upload/';
    final index = secureUrl.indexOf(marker);
    if (index < 0) return secureUrl;
    final head = secureUrl.substring(0, index + marker.length);
    final tail = secureUrl.substring(index + marker.length);
    if (tail.startsWith(avatarTransformation)) return secureUrl;
    return '$head$avatarTransformation/$tail';
  }

  Future<_UploadResult> _upload(
    Uint8List bytes, {
    required String preset,
    required String publicIdPrefix,
    required String filename,
    required bool configured,
    String? folder,
    String resourceType = 'image',
    Duration timeout = const Duration(seconds: 45),
  }) async {
    if (!configured) {
      throw const CloudinaryException('Cloudinary is not configured.');
    }

    final uri = Uri.https(
      'api.cloudinary.com',
      '/v1_1/$cloudName/$resourceType/upload',
    );
    final request = http.MultipartRequest('POST', uri)
      ..fields['upload_preset'] = preset
      ..fields['public_id'] =
          '${publicIdPrefix}_${DateTime.now().millisecondsSinceEpoch}';
    if (folder != null) {
      request.fields['folder'] = folder;
    }
    request.files.add(
      http.MultipartFile.fromBytes('file', bytes, filename: filename),
    );

    final httpClient = client ?? http.Client();
    try {
      final response = await httpClient.send(request).timeout(timeout);
      final body = await response.stream.bytesToString();
      if (response.statusCode != 200) {
        throw CloudinaryException(
          _errorMessage(body) ?? 'Upload failed (${response.statusCode}).',
        );
      }
      final result = _UploadResult.fromBody(
        body,
        fallbackFormat: resourceType == 'video' ? 'mp4' : 'jpg',
      );
      if (result == null) {
        throw const CloudinaryException(
          'Cloudinary did not return an image URL.',
        );
      }
      return result;
    } on CloudinaryException {
      rethrow;
    } catch (_) {
      throw const CloudinaryException('Could not reach Cloudinary.');
    } finally {
      if (client == null) httpClient.close();
    }
  }

  String _deliver(
    _UploadResult upload,
    String transformation, {
    String resourceType = 'image',
  }) {
    final version = upload.version == null ? '' : 'v${upload.version}/';
    return 'https://res.cloudinary.com/$cloudName/$resourceType/upload/'
        '$transformation/$version${upload.publicId}.${upload.format}';
  }

  static String _safeId(String value) {
    final cleaned = value.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
    return cleaned.isEmpty ? 'citizen' : cleaned;
  }

  static String? _errorMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['error'] is Map) {
        final message = (decoded['error'] as Map)['message'];
        if (message is String && message.trim().isNotEmpty) {
          return message.trim();
        }
      }
    } catch (_) {}
    return null;
  }
}

/// The fields of a successful Cloudinary upload the app needs afterwards.
class _UploadResult {
  const _UploadResult({
    required this.publicId,
    required this.format,
    this.version,
  });

  final String publicId;
  final String format;
  final String? version;

  static _UploadResult? fromBody(String body, {String fallbackFormat = 'jpg'}) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map) return null;
      final publicId = decoded['public_id'];
      final secureUrl = decoded['secure_url'];
      if (publicId is! String || publicId.isEmpty) return null;
      if (secureUrl is! String || secureUrl.isEmpty) return null;
      final format = decoded['format'];
      final version = decoded['version'];
      return _UploadResult(
        publicId: publicId,
        format: format is String && format.isNotEmpty ? format : fallbackFormat,
        version: version is num ? version.toInt().toString() : null,
      );
    } catch (_) {
      return null;
    }
  }
}
