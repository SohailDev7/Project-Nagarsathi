import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// Hybrid Apple-Civic palette and surface tokens scoped to the Report Wizard.
///
/// Light mode pairs iOS grouped neutrals with NagarSathi's calm forest-green
/// accent. Dark mode follows true Apple dark surfaces (`#000000` / `#1C1C1E`)
/// with accessible dark-mode green accents.
@immutable
class ReportWizardPalette {
  const ReportWizardPalette({
    required this.isDark,
    required this.canvas,
    required this.surface,
    required this.surfaceSecondary,
    required this.surfaceElevated,
    required this.accent,
    required this.accentButton,
    required this.accentSoft,
    required this.heading,
    required this.ink,
    required this.muted,
    required this.hairline,
    required this.destructive,
    required this.warning,
    required this.yetiCyan,
    required this.yetiIndigo,
    required this.yetiInk,
  });

  final bool isDark;
  final Color canvas;
  final Color surface;
  final Color surfaceSecondary;
  final Color surfaceElevated;

  /// Foreground accent for icons, links, and active indicators.
  final Color accent;

  /// High-contrast solid fill for primary pill buttons with white labels.
  final Color accentButton;
  final Color accentSoft;
  final Color heading;
  final Color ink;
  final Color muted;
  final Color hairline;
  final Color destructive;
  final Color warning;

  /// Yeti AI brand gradient endpoints (glacier cyan → indigo).
  final Color yetiCyan;
  final Color yetiIndigo;

  /// High-contrast Yeti accent for small text on light/dark surfaces.
  final Color yetiInk;

  LinearGradient get yetiGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [yetiCyan, yetiIndigo],
  );

  static const light = ReportWizardPalette(
    isDark: false,
    canvas: Color(0xFFF2F2F7),
    surface: Color(0xFFFFFFFF),
    surfaceSecondary: Color(0xFFEBEBF0),
    surfaceElevated: Color(0xE8FFFFFF),
    accent: Color(0xFF1E7A3E),
    accentButton: Color(0xFF1E7A3E),
    accentSoft: Color(0x1A1E7A3E),
    heading: Color(0xFF111413),
    ink: Color(0xFF1C1C1E),
    muted: Color(0xFF6E6E73),
    hairline: Color(0x1F000000),
    destructive: Color(0xFFFF3B30),
    warning: Color(0xFFE07A00),
    yetiCyan: Color(0xFF06B6D4),
    yetiIndigo: Color(0xFF4F46E5),
    yetiInk: Color(0xFF0E7490),
  );

  static const dark = ReportWizardPalette(
    isDark: true,
    canvas: Color(0xFF000000),
    surface: Color(0xFF1C1C1E),
    surfaceSecondary: Color(0xFF2C2C2E),
    surfaceElevated: Color(0xD91C1C1E),
    accent: Color(0xFF30D158),
    accentButton: Color(0xFF248A3D),
    accentSoft: Color(0x2630D158),
    heading: Color(0xFFFFFFFF),
    ink: Color(0xFFF2F2F7),
    muted: Color(0xFF8E8E93),
    hairline: Color(0x2BFFFFFF),
    destructive: Color(0xFFFF453A),
    warning: Color(0xFFFF9F0A),
    yetiCyan: Color(0xFF22D3EE),
    yetiIndigo: Color(0xFF818CF8),
    yetiInk: Color(0xFF67E8F9),
  );

  static ReportWizardPalette of(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  /// Soft desk tint for 10% icon squircles and selected category indicators.
  Color deskTint(String desk) {
    return switch (desk) {
      'roads' => isDark ? const Color(0xFFFF9F0A) : const Color(0xFFB4690E),
      'sanitation' =>
        isDark ? const Color(0xFF30D158) : const Color(0xFF1E7A3E),
      'electricity' =>
        isDark ? const Color(0xFFFFD60A) : const Color(0xFFA07800),
      'water' => isDark ? const Color(0xFF0A84FF) : const Color(0xFF0066CC),
      'drainage' => isDark ? const Color(0xFF64D2FF) : const Color(0xFF0E7C86),
      'parks' => isDark ? const Color(0xFF32D74B) : const Color(0xFF247A38),
      _ => isDark ? const Color(0xFF98989D) : const Color(0xFF636366),
    };
  }
}

/// iOS grouped inset card with a crisp 0.5px hairline border and no heavy shadow.
class WizardGroupedCard extends StatelessWidget {
  const WizardGroupedCard({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.radius = 16,
    this.color,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    return Container(
      decoration: BoxDecoration(
        color: color ?? p.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor ?? p.hairline, width: 0.75),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Translucent frosted glass container used for the floating bar and map chrome.
class WizardFrostedSurface extends StatelessWidget {
  const WizardFrostedSurface({
    super.key,
    required this.child,
    this.borderRadius = BorderRadius.zero,
    this.border,
    this.sigma = 20,
    this.fillColor,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final BoxBorder? border;
  final double sigma;
  final Color? fillColor;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: fillColor ?? p.surfaceElevated,
            borderRadius: borderRadius,
            border: border,
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Subtle Apple-style press scale wrapper for interactive cards and tiles.
class WizardPressable extends StatefulWidget {
  const WizardPressable({
    super.key,
    required this.child,
    required this.onTap,
    this.borderRadius = 16,
    this.scale = 0.982,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double borderRadius;
  final double scale;

  @override
  State<WizardPressable> createState() => _WizardPressableState();
}

class _WizardPressableState extends State<WizardPressable> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
      onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
      onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed && enabled ? widget.scale : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// Draws a clean dashed rounded border for the empty camera card and "+ Add" tile.
class DashedRRectPainter extends CustomPainter {
  const DashedRRectPainter({
    required this.color,
    this.radius = 16,
    this.strokeWidth = 1.2,
    this.dashWidth = 5,
    this.dashGap = 4,
  });

  final Color color;
  final double radius;
  final double strokeWidth;
  final double dashWidth;
  final double dashGap;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(strokeWidth / 2),
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = (distance + dashWidth).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dashWidth + dashGap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant DashedRRectPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.radius != radius ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}
