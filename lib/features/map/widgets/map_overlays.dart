import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_strings.dart';
import '../../../models/civic_report.dart';
import '../../../theme/app_theme.dart';

/// The one thing about the map that needs explaining while the camera is far
/// out: the warm patches are reports. A single line, so it costs the map
/// almost nothing, and it can be put away for good.
class MapLegendChip extends StatelessWidget {
  const MapLegendChip({super.key, required this.onDismiss});

  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      key: const Key('map-legend'),
      padding: const EdgeInsets.fromLTRB(9, 4, 3, 4),
      decoration: BoxDecoration(
        color: tokens.surface.withValues(alpha: isDark ? 0.88 : 0.94),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: tokens.border.withValues(alpha: 0.7),
          width: 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.1),
            offset: const Offset(0, 4),
            blurRadius: 12,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 14,
            height: 14,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [Color(0xFFD4380D), Color(0x00F2733F)],
              ),
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              strings.mapLegendHeat,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                height: 1.1,
                fontWeight: FontWeight.w800,
                color: tokens.ink,
              ),
            ),
          ),
          IconButton(
            onPressed: onDismiss,
            icon: const Icon(Icons.close_rounded, size: 13),
            color: tokens.muted,
            tooltip: strings.mapLegendDismiss,
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
          ),
        ],
      ),
    );
  }
}

/// The full colour key, for the map settings sheet where there is room for it.
class MapLegendLines extends StatelessWidget {
  const MapLegendLines({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _LegendRow(
          label: strings.mapLegendHeat,
          child: Container(
            width: 20,
            height: 12,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [Color(0xFFD4380D), Color(0x00F2733F)],
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        _LegendRow(
          label: strings.mapLegendMine,
          child: const _Swatch(color: AppColors.sun),
        ),
        const SizedBox(height: 6),
        _LegendRow(
          label: strings.mapLegendHere,
          child: const _Swatch(color: AppColors.sky),
        ),
      ],
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({required this.child, required this.label});

  final Widget child;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Row(
      children: [
        SizedBox(width: 22, child: Center(child: child)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              height: 1.2,
              fontWeight: FontWeight.w700,
              color: tokens.ink,
            ),
          ),
        ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(3),
      ),
    );
  }
}

/// A ward's report count, drawn on the ward while the camera is too far out
/// for pins.
class MapWardCountLabel extends StatelessWidget {
  const MapWardCountLabel({
    super.key,
    required this.count,
    required this.ward,
    required this.onTap,
  });

  final int count;
  final int ward;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Semantics(
      button: true,
      label: '$ward: ${strings.mapReportsInWard(count)}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: tokens.surface.withValues(alpha: isDark ? 0.88 : 0.94),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: AppColors.primaryDeep.withValues(alpha: 0.55),
              width: 1.1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.12),
                offset: const Offset(0, 3),
                blurRadius: 8,
              ),
            ],
          ),
          child: Text(
            '$count',
            style: TextStyle(
              fontSize: 11,
              height: 1.05,
              fontWeight: FontWeight.w900,
              color: tokens.heading,
            ),
          ),
        ),
      ),
    );
  }
}

/// Pin colours by report status, so the map reads at a glance.
abstract final class MapStatusColors {
  static Color of(String status) => switch (status) {
    SubmittedReport.statusResolved => const Color(0xFF2E9E5B),
    SubmittedReport.statusUnderReview ||
    SubmittedReport.statusAssigned => const Color(0xFF1F7FC4),
    SubmittedReport.statusCancelled => const Color(0xFF8A8A8A),
    _ => const Color(0xFFE0930A),
  };
}

/// Formats a distance the way the map's cards show it.
abstract final class MapDistance {
  static String format(double? meters, AppStrings strings) {
    if (meters == null) return '';
    if (meters < 950) return strings.mapAway('${meters.round()} m');
    return strings.mapAway('${(meters / 1000).toStringAsFixed(1)} km');
  }
}
