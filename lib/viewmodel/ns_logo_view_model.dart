/// Computes the sticker-frame geometry of the app mark.
class NsLogoViewModel {
  const NsLogoViewModel({required this.size, required this.depth});

  final double size;
  final double depth;

  double get boxHeight => size + depth;

  double get radius => size * 0.3;

  double get padding => size * 0.035;
}

/// Computes the wordmark's compact typography.
class NsBrandViewModel {
  const NsBrandViewModel({required this.compact});

  final bool compact;

  double get titleSize => compact ? 17 : 18;
}
