import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Longest edge kept for report photos. Anything larger is scaled down before
/// upload, which keeps the payload light without visible quality loss.
const int reportPhotoMaxDimension = 1600;

/// JPEG quality used for the compressed copy.
const int reportPhotoQuality = 82;

/// Returns a compressed copy of [bytes] for upload.
///
/// Photos are downscaled to [maxDimension] on their longest edge and re-encoded
/// as JPEG at [quality]. The original bytes win when they are already smaller,
/// so a small photo is never inflated by re-encoding.
Uint8List compressReportImage(
  Uint8List bytes, {
  int maxDimension = reportPhotoMaxDimension,
  int quality = reportPhotoQuality,
}) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return bytes;

  final longest = decoded.width >= decoded.height
      ? decoded.width
      : decoded.height;
  final resized = longest > maxDimension
      ? img.copyResize(
          decoded,
          width: decoded.width >= decoded.height ? maxDimension : null,
          height: decoded.height > decoded.width ? maxDimension : null,
          interpolation: img.Interpolation.average,
        )
      : decoded;

  final encoded = Uint8List.fromList(img.encodeJpg(resized, quality: quality));
  return encoded.length < bytes.length ? encoded : bytes;
}

/// Human readable size used next to attachments, e.g. "1.4 MB".
String formatMediaSize(int bytes) {
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  if (bytes >= 1024) return '${(bytes / 1024).round()} KB';
  return '$bytes B';
}
