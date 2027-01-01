import 'package:material_ui/material_ui.dart';
import 'package:shimmer/shimmer.dart';

import '../constants/app_theme.dart';

/// Brand-tinted shimmer for loading placeholders.
///
/// Wrap a skeleton layout built from [NsSkeletonBox], [NsSkeletonLine] and the
/// card helpers in an [NsShimmer]. The sweep is soft grey with a mint tint,
/// runs one pass every 1.2 s, and works in light and dark mode. When the phone
/// has Reduce Motion on, the blocks stay still.
class NsShimmer extends StatelessWidget {
  const NsShimmer({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) return ExcludeSemantics(child: child);

    final tokens = NsColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = tokens.surfaceSoft;
    final highlight = dark
        ? Color.lerp(tokens.surfaceSoft, tokens.accentBright, 0.22)!
        : Color.lerp(const Color(0xFFFFFFFF), tokens.mint, 0.55)!;

    return ExcludeSemantics(
      child: Shimmer.fromColors(
        baseColor: base,
        highlightColor: highlight,
        period: const Duration(milliseconds: 1200),
        child: child,
      ),
    );
  }
}

/// One rounded grey placeholder block.
class NsSkeletonBox extends StatelessWidget {
  const NsSkeletonBox({
    super.key,
    this.width,
    this.height = 12,
    this.radius = 6,
    this.circle = false,
  });

  final double? width;
  final double height;
  final double radius;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: tokens.surfaceSoft,
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(radius),
      ),
    );
  }
}

/// A placeholder line of text. [widthFactor] is a share of the free width.
class NsSkeletonLine extends StatelessWidget {
  const NsSkeletonLine({
    super.key,
    this.width,
    this.widthFactor = 1,
    this.height = 11,
  });

  final double? width;
  final double widthFactor;
  final double height;

  @override
  Widget build(BuildContext context) {
    final box = NsSkeletonBox(width: width, height: height);
    if (width != null) return box;
    return FractionallySizedBox(
      alignment: Alignment.centerLeft,
      widthFactor: widthFactor,
      child: box,
    );
  }
}

/// A surface card that holds a skeleton layout. Matches the look of a real
/// card without drawing the real content.
class NsSkeletonCard extends StatelessWidget {
  const NsSkeletonCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.radius = 18,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: tokens.hairline, width: 0.75),
      ),
      child: child,
    );
  }
}

/// One grouped-list placeholder row: leading block, two text lines and an
/// optional trailing pill.
class NsSkeletonRow extends StatelessWidget {
  const NsSkeletonRow({
    super.key,
    this.leadingSize = 38,
    this.circle = false,
    this.lines = 2,
    this.trailing = true,
    this.padding = const EdgeInsets.fromLTRB(14, 12, 14, 12),
  });

  final double leadingSize;
  final bool circle;
  final int lines;
  final bool trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        children: [
          if (leadingSize > 0) ...[
            NsSkeletonBox(
              width: leadingSize,
              height: leadingSize,
              circle: circle,
              radius: leadingSize * 0.28,
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const NsSkeletonLine(widthFactor: 0.72),
                if (lines > 1) ...[
                  const SizedBox(height: 8),
                  const NsSkeletonLine(widthFactor: 0.46, height: 10),
                ],
              ],
            ),
          ),
          if (trailing) ...[
            const SizedBox(width: 10),
            const NsSkeletonBox(width: 44, height: 18, radius: 9),
          ],
        ],
      ),
    );
  }
}

/// A grouped list of [rows] skeleton rows inside one surface card.
class NsSkeletonListCard extends StatelessWidget {
  const NsSkeletonListCard({
    super.key,
    this.rows = 4,
    this.leadingSize = 38,
    this.circle = false,
    this.lines = 2,
    this.trailing = true,
  });

  final int rows;
  final double leadingSize;
  final bool circle;
  final int lines;
  final bool trailing;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return NsSkeletonCard(
      padding: EdgeInsets.zero,
      radius: 18,
      child: Column(
        children: [
          for (var index = 0; index < rows; index++) ...[
            if (index > 0)
              Divider(height: 0.75, thickness: 0.75, color: tokens.hairline),
            NsSkeletonRow(
              leadingSize: leadingSize,
              circle: circle,
              lines: lines,
              trailing: trailing,
            ),
          ],
        ],
      ),
    );
  }
}
