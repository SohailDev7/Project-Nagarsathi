import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';
import '../viewmodel/ns_logo_view_model.dart';

/// NagarSathi app mark with a chunky sticker-style frame.
class NsLogo extends StatelessWidget {
  const NsLogo({super.key, this.size = 48, this.depth = 3});

  final double size;
  final double depth;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = NsColors.of(context);
    final viewModel = NsLogoViewModel(size: size, depth: depth);

    return Container(
      width: size,
      height: viewModel.boxHeight,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(viewModel.radius),
        boxShadow: [
          if (depth > 0)
            BoxShadow(
              color: tokens.primaryStrong.withValues(alpha: 0.28),
              offset: Offset(0, depth),
              blurRadius: 0,
            ),
        ],
      ),
      child: Container(
        padding: EdgeInsets.all(viewModel.padding),
        decoration: BoxDecoration(
          // The mark artwork ships with a white plate, so the sticker frame
          // stays white in both themes instead of picking up the dark surface.
          color: Colors.white,
          borderRadius: BorderRadius.circular(viewModel.radius),
          border: Border.all(
            color: scheme.primary.withValues(alpha: 0.55),
            width: 2,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Image.asset(
          'assets/icon/icon.png',
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          semanticLabel: 'NagarSathi',
        ),
      ),
    );
  }
}

/// Logo plus the NagarSathi wordmark.
class NsBrand extends StatelessWidget {
  const NsBrand({super.key, this.logoSize = 44, this.compact = false});

  final double logoSize;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final viewModel = NsBrandViewModel(compact: compact);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        NsLogo(size: logoSize),
        const SizedBox(width: 12),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'NagarSathi',
              style: TextStyle(
                fontSize: viewModel.titleSize,
                height: 1.05,
                fontWeight: FontWeight.w900,
                color: tokens.heading,
                letterSpacing: -0.5,
              ),
            ),
            if (!compact) ...[
              const SizedBox(height: 3),
              Text(
                'YOUR CITY, BY YOUR SIDE',
                maxLines: 1,
                style: TextStyle(
                  fontSize: 8,
                  fontWeight: FontWeight.w900,
                  color: tokens.accentText,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
