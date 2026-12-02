import 'package:material_ui/material_ui.dart';

/// Pre-computes the stagger fractions used by the entrance animation.
///
/// The [AnimationController] and its tweens stay in the view because they are
/// bound to a [TickerProvider].
class NsEntranceViewModel {
  NsEntranceViewModel({
    required this.delay,
    required this.duration,
    required this.offset,
    required this.scale,
  });

  final Duration delay;
  final Duration duration;
  final Offset offset;
  final double scale;

  Duration get totalDuration => delay + duration;

  double get delayFraction {
    final totalMs = totalDuration.inMilliseconds < 1
        ? 1
        : totalDuration.inMilliseconds;
    return (delay.inMilliseconds / totalMs).clamp(0.0, 0.95);
  }

  double get opacityEnd =>
      (delayFraction + (1.0 - delayFraction) * 0.65).clamp(0.0, 1.0);

  /// The tiny starting nudge: 2% horizontally and 0.2% vertically.
  Offset get slideBegin =>
      Offset(offset.dx * 0.02, offset.dy * 0.002);
}
