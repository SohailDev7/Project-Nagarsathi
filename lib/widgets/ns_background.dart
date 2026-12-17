import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';
import '../viewmodel/ns_background_view_model.dart';

/// Calm civic backdrop: warm cream paper (or deep forest in dark mode) with an
/// optional lightweight radial glow at the top behind Sathi.
///
/// Uses a single GPU-friendly [RadialGradient] without blur filters so
/// scrolling and transitions stay locked at 60/120fps.
class NsBackground extends StatelessWidget {
  const NsBackground({
    super.key,
    required this.child,
    this.staff = false,
    this.ambientGlow = false,
  });

  final Widget child;
  final bool staff;
  final bool ambientGlow;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final viewModel = NsBackgroundViewModel(
      staff: staff,
      ambientGlow: ambientGlow,
    );
    final palette = viewModel.resolve(tokens: tokens, isDark: isDark);
    // Flat iOS grouped canvas: no radial glow, in either theme.
    return ColoredBox(color: palette.baseColor, child: child);
  }
}
