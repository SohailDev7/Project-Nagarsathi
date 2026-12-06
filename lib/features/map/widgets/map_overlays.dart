import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_strings.dart';
import '../../../models/civic_report.dart';
import '../../../theme/app_theme.dart';

/// The full colour key for the two ward highlights, for the map settings sheet
/// where there is room for it.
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
