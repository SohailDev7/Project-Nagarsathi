import 'dart:math' as math;

import 'package:crop_your_image/crop_your_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../utils/validators.dart';

/// Longest edge kept for a cropped avatar. The editor crops at the original
/// resolution, so a 12 MP photo would otherwise become a multi-megabyte PNG.
const int _avatarMaxEdge = 1024;

/// Lets the citizen choose a photo from the gallery or camera, validates it
/// (JPEG/PNG/WebP up to 5 MB) and returns the square-cropped bytes.
///
/// Returns `null` when the sheet is dismissed, the picker is cancelled or the
/// image is rejected; any problem is reported with a snack bar.
Future<Uint8List?> pickAvatarPhoto(
  BuildContext context, {
  ImagePicker? picker,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final tokens = NsColors.of(context);

  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    backgroundColor: tokens.surface,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Add a profile photo',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.4,
                color: tokens.heading,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              'JPEG, PNG or WebP · up to 5 MB',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
            const SizedBox(height: 16),
            _PhotoSourceTile(
              icon: Icons.photo_library_rounded,
              title: 'Choose from gallery',
              subtitle: 'Pick a photo you already have',
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.gallery),
            ),
            const SizedBox(height: 10),
            _PhotoSourceTile(
              icon: Icons.photo_camera_rounded,
              title: 'Take a photo',
              subtitle: 'Use your camera for a fresh shot',
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
            ),
          ],
        ),
      ),
    ),
  );
  if (source == null || !context.mounted) return null;

  try {
    final picked = await (picker ?? ImagePicker()).pickImage(source: source);
    if (picked == null || !context.mounted) return null;

    final bytes = await picked.readAsBytes();
    final fileError = Validators.validateAvatarFile(
      fileName: picked.name.isNotEmpty ? picked.name : picked.path,
      byteLength: bytes.length,
      mimeType: picked.mimeType,
    );
    if (fileError != null) {
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(fileError)));
      return null;
    }

    if (!context.mounted) return null;
    final cropped = await Navigator.of(context).push<Uint8List>(
      MaterialPageRoute<Uint8List>(
        fullscreenDialog: true,
        builder: (_) => AvatarCropPage(imageBytes: bytes),
      ),
    );
    return cropped;
  } catch (_) {
    messenger
      ..clearSnackBars()
      ..showSnackBar(
        const SnackBar(
          content: Text('Could not read that photo. Try another.'),
        ),
      );
    return null;
  }
}

/// Fullscreen square cropper shown after a photo is picked.
///
/// The circle never moves: the photo is pinched and dragged underneath it, so
/// framing a face takes one gesture instead of dragging four corner handles.
class AvatarCropPage extends StatefulWidget {
  const AvatarCropPage({super.key, required this.imageBytes});

  final Uint8List imageBytes;

  @override
  State<AvatarCropPage> createState() => _AvatarCropPageState();
}

class _AvatarCropPageState extends State<AvatarCropPage> {
  static const _pageColor = Color(0xFF081D13);
  static const _panelColor = Color(0xFF0F2C1E);

  final _cropController = CropController();
  CropStatus _status = CropStatus.nothing;
  bool _saving = false;

  /// Bumped to rebuild [Crop], which restores the centred zoom-to-cover view.
  int _resetToken = 0;

  bool get _ready => _status == CropStatus.ready;

  void _onStatusChanged(CropStatus status) {
    if (!mounted || status == _status) return;
    // `cropping` is handled by [_saving]; ignore it so the spinner stays on
    // until the result is prepared and the page pops.
    if (status == CropStatus.cropping) return;
    setState(() => _status = status);
  }

  void _crop() {
    if (!_ready || _saving) return;
    HapticFeedback.lightImpact();
    setState(() => _saving = true);
    _cropController.crop();
  }

  void _reset() {
    if (!_ready || _saving) return;
    HapticFeedback.selectionClick();
    setState(() {
      _resetToken++;
      _status = CropStatus.nothing;
    });
  }

  Future<void> _onCropped(CropResult result) async {
    switch (result) {
      case CropSuccess(:final croppedImage):
        Uint8List prepared;
        try {
          prepared = await compute(_prepareAvatarBytes, croppedImage);
        } catch (_) {
          prepared = croppedImage;
        }
        if (!mounted) return;
        Navigator.of(context).pop(prepared);
      case CropFailure():
        if (!mounted) return;
        setState(() => _saving = false);
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            const SnackBar(
              content: Text('Could not crop this photo. Try another image.'),
            ),
          );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _pageColor,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Crop(
                    key: ValueKey(_resetToken),
                    controller: _cropController,
                    image: widget.imageBytes,
                    withCircleUi: true,
                    aspectRatio: 1,
                    interactive: true,
                    fixCropRect: true,
                    baseColor: _pageColor,
                    maskColor: const Color(0xB3081D13),
                    filterQuality: FilterQuality.high,
                    scrollZoomSensitivity: 0.02,
                    cornerDotBuilder: (_, _) => const SizedBox.shrink(),
                    progressIndicator: const _PreparingIndicator(),
                    onStatusChanged: _onStatusChanged,
                    onCropped: _onCropped,
                    overlayBuilder: (_, _) =>
                        const CustomPaint(painter: _CropRingPainter()),
                  ),
                  if (_saving) const _CroppingOverlay(),
                ],
              ),
            ),
            _buildFooter(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Row(
        children: [
          _CircleIconButton(
            icon: Icons.close_rounded,
            label: 'Cancel cropping',
            onTap: _saving ? null : () => Navigator.of(context).pop(),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Adjust your photo',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.3,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Your photo appears in a circle',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.62),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          _SaveButton(
            enabled: _ready && !_saving,
            loading: _saving,
            onTap: _crop,
          ),
        ],
      ),
    );
  }

  Widget _buildFooter() {
    final canReset = _ready && !_saving;

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      decoration: BoxDecoration(
        color: _panelColor,
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Row(
            children: [
              Expanded(
                child: _GestureHint(
                  icon: Icons.pinch_rounded,
                  label: 'Pinch to zoom',
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: _GestureHint(
                  icon: Icons.open_with_rounded,
                  label: 'Drag to move',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Material(
            color: Colors.transparent,
            child: InkWell(
              key: const Key('avatar-crop-reset'),
              onTap: canReset ? _reset : null,
              borderRadius: BorderRadius.circular(14),
              child: Container(
                height: 46,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Colors.white.withValues(
                      alpha: canReset ? 0.26 : 0.10,
                    ),
                    width: 1.4,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.restart_alt_rounded,
                      size: 19,
                      color: Colors.white.withValues(
                        alpha: canReset ? 0.92 : 0.34,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Reset position',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: Colors.white.withValues(
                          alpha: canReset ? 0.92 : 0.34,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Encodes the cropped square as PNG again, capped at [_avatarMaxEdge] px so
/// the upload stays small (and the 5 MB limit is never hit by the crop).
Uint8List _prepareAvatarBytes(Uint8List croppedPng) {
  final decoded = img.decodePng(croppedPng) ?? img.decodeImage(croppedPng);
  if (decoded == null) return croppedPng;

  final longest = math.max(decoded.width, decoded.height);
  if (longest <= _avatarMaxEdge) return croppedPng;

  final scale = _avatarMaxEdge / longest;
  final resized = img.copyResize(
    decoded,
    width: math.max(1, (decoded.width * scale).round()),
    height: math.max(1, (decoded.height * scale).round()),
    interpolation: img.Interpolation.average,
  );
  return img.encodePng(resized);
}

/// A framed source option in the picker sheet.
class _PhotoSourceTile extends StatelessWidget {
  const _PhotoSourceTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          decoration: BoxDecoration(
            color: tokens.surfaceSoft,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: tokens.border, width: 1.2),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: tokens.mint,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(icon, size: 21, color: tokens.accentText),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: tokens.heading,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: tokens.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The lime "Save" pill in the crop header.
class _SaveButton extends StatelessWidget {
  const _SaveButton({
    required this.enabled,
    required this.loading,
    required this.onTap,
  });

  final bool enabled;
  final bool loading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final active = enabled || loading;

    return Semantics(
      button: true,
      enabled: enabled,
      label: 'Save cropped photo',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const Key('avatar-crop-save'),
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            decoration: BoxDecoration(
              color: active
                  ? AppColors.primary
                  : Colors.white.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (loading)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        AppColors.forest,
                      ),
                    ),
                  )
                else
                  Icon(
                    Icons.check_rounded,
                    size: 18,
                    color: active
                        ? AppColors.forest
                        : Colors.white.withValues(alpha: 0.34),
                  ),
                const SizedBox(width: 6),
                Text(
                  'Save',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w900,
                    color: active
                        ? AppColors.forest
                        : Colors.white.withValues(alpha: 0.34),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Round icon button used for closing the editor.
class _CircleIconButton extends StatelessWidget {
  const _CircleIconButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const Key('avatar-crop-cancel'),
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.08),
              border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
            ),
            child: Icon(
              icon,
              size: 20,
              color: Colors.white.withValues(alpha: 0.9),
            ),
          ),
        ),
      ),
    );
  }
}

/// One-line gesture tip shown under the editor.
class _GestureHint extends StatelessWidget {
  const _GestureHint({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: Colors.white.withValues(alpha: 0.72)),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: Colors.white.withValues(alpha: 0.72),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Thin ring drawn on the crop circle so the framing edge is obvious on both
/// bright and dark photos.
class _CropRingPainter extends CustomPainter {
  const _CropRingPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final radius = (size.shortestSide / 2) - 2;
    if (radius <= 0) return;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = Colors.white.withValues(alpha: 0.9);
    canvas.drawCircle(size.center(Offset.zero), radius, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Full-screen blocker shown while the crop is computed and downscaled.
class _CroppingOverlay extends StatelessWidget {
  const _CroppingOverlay();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.45),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 34,
              height: 34,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Cropping your photo…',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Colors.white.withValues(alpha: 0.9),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shown while the picked image is decoded and measured.
class _PreparingIndicator extends StatelessWidget {
  const _PreparingIndicator();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(
          width: 30,
          height: 30,
          child: CircularProgressIndicator(
            strokeWidth: 2.8,
            valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Preparing photo…',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: Colors.white.withValues(alpha: 0.72),
          ),
        ),
      ],
    );
  }
}
