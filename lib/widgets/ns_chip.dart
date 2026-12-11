import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';
import '../viewmodel/ns_chip_view_model.dart';

export '../viewmodel/ns_chip_view_model.dart' show NsChipTone;

/// Small, extra-bold pill used for status and context labels.
class NsChip extends StatelessWidget {
  const NsChip({
    super.key,
    required this.label,
    this.icon,
    this.tone = NsChipTone.green,
    this.compact = false,
  });

  final String label;
  final IconData? icon;
  final NsChipTone tone;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final viewModel = NsChipViewModel(tone: tone, compact: compact);
    final (:background, :foreground, :border) = viewModel.resolve(
      tokens: tokens,
      scheme: scheme,
      isDark: isDark,
    );

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: viewModel.horizontalPadding,
        vertical: viewModel.verticalPadding,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: border, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: viewModel.iconSize, color: foreground),
            SizedBox(width: viewModel.iconGap),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: viewModel.fontSize,
              fontWeight: FontWeight.w700,
              color: foreground,
              letterSpacing: 0.2,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}
