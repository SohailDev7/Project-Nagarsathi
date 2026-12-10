import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_strings.dart';
import '../../../models/civic_report.dart';
import '../../../theme/app_theme.dart';

/// Semantic colours shared by the map layers and the controls that explain
/// them. The two strong colours follow iOS Maps: blue for where you are and
/// red for home, with neutral grey for the rest of the city.
abstract final class MapPalette {
  static const systemBlue = Color(0xFF0A84FF);
  static const systemRed = Color(0xFFFF3B30);
  static const neutral = Color(0xFF8E8E93);

  /// Dashed boundary colour. Black reads crisply on the bright basemap; dark
  /// mode flips to a light ink so the same dash stays visible at night.
  static Color wardLine(Brightness brightness) => brightness == Brightness.dark
      ? const Color(0xFFE5E5EA)
      : const Color(0xFF000000);

  /// Text and halo colours for the plain, outlined ward numbers.
  static Color labelInk(Brightness brightness) => brightness == Brightness.dark
      ? const Color(0xFFF2F2F7)
      : const Color(0xFF3A3A3C);

  static Color labelHalo(Brightness brightness) => brightness == Brightness.dark
      ? const Color(0xCC000000)
      : const Color(0xEFFFFFFF);
}

/// The full colour key for the map, for the expandable legend chip and the
/// settings sheet where there is room for it.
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
          label: strings.mapLegendHomeSame,
          child: const _Swatch(color: MapPalette.systemRed),
        ),
        const SizedBox(height: 6),
        _LegendRow(
          label: strings.mapLegendHere,
          child: const _Swatch(color: MapPalette.systemBlue),
        ),
        const SizedBox(height: 6),
        _LegendRow(
          label: strings.mapLegendOtherWards,
          child: const _DashedSwatch(),
        ),
        const SizedBox(height: 6),
        _LegendRow(
          label: strings.mapLegendDensity,
          child: const _HeatRampSwatch(),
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

class _HeatRampSwatch extends StatelessWidget {
  const _HeatRampSwatch();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 8,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: const LinearGradient(
          colors: [
            Color(0xFF38BDF8),
            Color(0xFFFBBF24),
            Color(0xFFF97316),
            Color(0xFFB91C1C),
          ],
        ),
      ),
    );
  }
}

/// A tiny dashed stroke so the “other wards” row reads as a boundary, not a
/// colour swatch.
class _DashedSwatch extends StatelessWidget {
  const _DashedSwatch();

  @override
  Widget build(BuildContext context) {
    final color = MapPalette.wardLine(Theme.of(context).brightness);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var index = 0; index < 4; index++) ...[
          if (index > 0) const SizedBox(width: 2),
          Container(
            width: 3.4,
            height: 2,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ],
      ],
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
