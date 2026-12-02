import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crop_your_image/crop_your_image.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Longest edge kept for a cropped avatar. The editor crops at the original
/// resolution, so a 12 MP photo would otherwise become a multi-megabyte PNG.
const int avatarMaxEdge = 1024;

/// Drives the crop editor's readiness and busy state.
///
/// The [CropController] and route navigation stay in the view.
class AvatarCropViewModel extends ChangeNotifier {
  CropStatus _status = CropStatus.nothing;
  bool _saving = false;
  int _resetToken = 0;

  CropStatus get status => _status;

  bool get ready => _status == CropStatus.ready;

  bool get saving => _saving;

  /// Bumped to rebuild [Crop], which restores the centred zoom-to-cover view.
  int get resetToken => _resetToken;

  void onStatusChanged(CropStatus status) {
    if (status == _status) return;
    // `cropping` is handled by [beginCrop]; ignore it so the spinner stays on
    // until the result is prepared and the page pops.
    if (status == CropStatus.cropping) return;
    _status = status;
    notifyListeners();
  }

  bool beginCrop() {
    if (!ready || _saving) return false;
    _saving = true;
    notifyListeners();
    return true;
  }

  bool reset() {
    if (!ready || _saving) return false;
    _resetToken++;
    _status = CropStatus.nothing;
    notifyListeners();
    return true;
  }

  void failCrop() {
    if (!_saving) return;
    _saving = false;
    notifyListeners();
  }
}

/// Encodes the cropped square as PNG again, capped at [avatarMaxEdge] px so
/// the upload stays small (and the 5 MB limit is never hit by the crop).
Uint8List prepareAvatarBytes(Uint8List croppedPng) {
  final decoded = img.decodePng(croppedPng) ?? img.decodeImage(croppedPng);
  if (decoded == null) return croppedPng;

  final longest = math.max(decoded.width, decoded.height);
  if (longest <= avatarMaxEdge) return croppedPng;

  final scale = avatarMaxEdge / longest;
  final resized = img.copyResize(
    decoded,
    width: math.max(1, (decoded.width * scale).round()),
    height: math.max(1, (decoded.height * scale).round()),
    interpolation: img.Interpolation.average,
  );
  return img.encodePng(resized);
}
