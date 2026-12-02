import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';

/// Resolves the card's themed defaults.
class NsCardViewModel {
  const NsCardViewModel({
    this.color,
    this.borderColor,
    this.shadowColor,
    this.depth = NsTokens.cardDepth,
  });

  final Color? color;
  final Color? borderColor;
  final Color? shadowColor;
  final double depth;

  Color resolveColor(NsColors tokens) => color ?? tokens.surface;

  Color resolveBorderColor(NsColors tokens) =>
      borderColor ?? tokens.border;

  List<BoxShadow> resolveShadows(NsColors tokens) => [
    if (depth > 0)
      BoxShadow(
        color: shadowColor ?? tokens.shadow,
        offset: Offset(0, depth),
        blurRadius: 0,
      ),
  ];
}
