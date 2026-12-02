import 'dart:math' as math;

/// Computes the responsive column metrics used by the auth shell.
class NsAuthScaffoldViewModel {
  const NsAuthScaffoldViewModel({this.maxWidth = 430});

  final double maxWidth;

  double horizontalPadding(double availableWidth) =>
      availableWidth < 380 ? 16 : 22;

  double contentWidth({
    required double availableWidth,
    required double horizontal,
  }) => math.min(maxWidth, math.max(0, availableWidth - horizontal * 2));

  double centeredMinHeight(double bodyMaxHeight) =>
      math.max(0, bodyMaxHeight - 34);
}
