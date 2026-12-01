import 'dart:async';

import 'package:flutter/services.dart';
import 'package:maplibre/maplibre.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../models/citizen_location.dart';
import '../models/civic_report.dart';
import '../models/municipality.dart';
import '../models/ward_zone.dart';
import '../services/auth_service.dart';
import '../services/report_service.dart';
import '../services/ward_zone_service.dart';
import '../theme/app_theme.dart';
import '../utils/map_styles.dart';
import '../utils/map_support.dart';
import '../widgets/ns_bottom_nav.dart';
import '../widgets/ns_chip.dart';

/// The citizen Map tab: a MapLibre map centred on the ward the citizen
/// confirmed, with a pin for every report they filed that carries a location.
///
/// Tapping a pin opens the report, so the map doubles as a way to revisit a
/// filing. The basemap follows the app theme: OpenFreeMap's colorful Bright
/// style in light mode and MapToolkit's Dark style in dark mode. MapLibre swaps
/// the style when the citizen changes theme, and the camera stays where it was,
/// so nothing on screen is lost.
class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    this.authService = const AuthService(),
    this.reportService,
    this.onOpenFeed,
    this.onOpenProfile,
  });

  final AuthService authService;

  /// Overridable for tests; the shared service is used by default.
  final ReportService? reportService;

  /// Opens the community feed after this screen pops.
  final VoidCallback? onOpenFeed;

  /// Opens the profile after this screen pops. The map is pushed from Home,
  /// which owns the profile route and its callbacks.
  final VoidCallback? onOpenProfile;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  /// Kathmandu, painted first so the map appears immediately; the saved ward
  /// replaces it as soon as Firestore replies.
  static const _fallbackCenter = Geographic(lon: 85.3240, lat: 27.7172);
  static const _wardZoom = 16.0;
  static const _reportZoom = 13.5;
  static const _fallbackZoom = 12.0;

  /// Enough pins to show what is around the citizen without loading the whole
  /// report history.
  static const _reportLimit = 50;

  MapController? _controller;
  CitizenLocation? _location;
  List<WardZone> _zones = const [];
  List<SubmittedReport> _reports = const [];
  bool _styleLoaded = false;
  bool _styleFailed = false;
  bool _centred = false;

  @override
  void initState() {
    super.initState();
    _loadLocation();
    unawaited(_loadReports());
  }

  Future<void> _loadLocation() async {
    final saved = await widget.authService.loadLocation();
    if (!mounted) return;
    setState(() => _location = saved);
    _centreOnStart();
    unawaited(_loadZones());
  }

  /// Draws the activated ward boundaries so the citizen can see the coverage
  /// the super admin published.
  Future<void> _loadZones() async {
    final municipality = Municipality.fromValue(_location?.municipality);
    final zones = await WardZoneService.instance.loadActive(municipality);
    if (!mounted) return;
    setState(() => _zones = zones);
  }

  /// The citizen's own reports that carry coordinates. Reading follows the
  /// Firestore rules, so the map shows the filings this citizen may see.
  Future<void> _loadReports() async {
    final service = widget.reportService ?? ReportService.instance;
    final reports = await service.myReports(limit: _reportLimit);
    if (!mounted) return;
    setState(() {
      _reports = [
        for (final report in reports)
          if (report.hasLocation) report,
      ];
    });
    _centreOnStart();
  }

  void _onMapCreated(MapController controller) {
    _controller = controller;
  }

  void _onStyleLoaded(StyleController style) {
    if (!_styleLoaded) {
      setState(() {
        _styleLoaded = true;
        _styleFailed = false;
      });
    }
    _centreOnStart();
  }

  void _onMapError(MapEventError error) {
    debugPrint('map ${error.kind.name} error: ${error.message}');
    // A failed tile or glyph keeps the map usable; only a style the map never
    // managed to load leaves nothing on screen to look at.
    if (error.kind != MapErrorKind.style || _styleLoaded || _styleFailed) {
      return;
    }
    if (!mounted) return;
    setState(() => _styleFailed = true);
  }

  /// Where the camera should open: the confirmed ward, otherwise the newest
  /// report that carries a location.
  ({double latitude, double longitude, double zoom})? get _startPoint {
    final location = _location;
    if (location != null) {
      return (
        latitude: location.latitude,
        longitude: location.longitude,
        zoom: _wardZoom,
      );
    }
    if (_reports.isNotEmpty) {
      final first = _reports.first;
      return (
        latitude: first.latitude!,
        longitude: first.longitude!,
        zoom: _reportZoom,
      );
    }
    return null;
  }

  /// Moves the camera to the starting point once the map is ready, without ever
  /// showing a loading state over the tiles.
  void _centreOnStart() {
    final controller = _controller;
    final point = _startPoint;
    if (!_styleLoaded || controller == null || point == null || _centred) {
      return;
    }
    _centred = true;
    controller.moveCamera(
      CameraUpdate.position(
        center: Geographic(lat: point.latitude, lon: point.longitude),
        zoom: point.zoom,
      ),
    );
  }

  /// One marker layer per category, so every pin wears the icon of the issue it
  /// reports. Tapping a pin opens that report.
  List<Layer> _reportLayers(bool isDark) {
    if (_reports.isEmpty || !mapRenderingSupported) return const [];

    final groups = <String, List<SubmittedReport>>{};
    for (final report in _reports) {
      groups.putIfAbsent(report.category.key, () => []).add(report);
    }

    final color = isDark ? AppColors.primary : AppColors.primaryDark;
    return [
      for (final entry in groups.entries)
        MarkerLayer(
          id: 'report-markers-${entry.key}',
          points: [
            for (final report in entry.value)
              Feature(
                geometry: Point(
                  Geographic(lat: report.latitude!, lon: report.longitude!),
                ),
              ),
          ],
          icon: .iconData(entry.value.first.category.icon, color: color, size: 38),
          iconAnchor: const .literal(IconAnchor.bottom),
          // Every report the citizen filed stays visible, even where pins
          // overlap.
          iconAllowOverlap: const .literal(true),
          iconIgnorePlacement: const .literal(true),
          onClick: (event) {
            final reports = entry.value;
            if (event.index < 0 || event.index >= reports.length) return;
            _openReport(reports[event.index]);
          },
        ),
    ];
  }

  void _openReport(SubmittedReport report) {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _ReportSheet(report: report),
    );
  }

  void _onNavSelected(int index) {
    switch (index) {
      case 1:
        if (widget.onOpenFeed != null) {
          final openFeed = widget.onOpenFeed!;
          Navigator.of(context).pop();
          openFeed();
        } else {
          Navigator.of(context).maybePop();
        }
      case 2:
        break;
      case 3:
        if (widget.onOpenProfile != null) {
          final openProfile = widget.onOpenProfile!;
          Navigator.of(context).pop();
          openProfile();
        } else {
          Navigator.of(context).maybePop();
        }
      default:
        Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final layers = _reportLayers(isDark);

    return Scaffold(
      // The floating nav sits over the map, so it runs to the edges.
      extendBody: true,
      bottomNavigationBar: NsBottomNav(
        activeIndex: 2,
        onSelect: _onNavSelected,
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: !mapRenderingSupported
                ? const SizedBox.shrink()
                : MapLibreMap(
                    options: MapOptions(
                      style: MapStyle.url(
                        MapStyles.forBrightness(
                          Theme.of(context).brightness,
                        ),
                      ),
                      initCamera: const CameraUpdate.position(
                        center: _fallbackCenter,
                        zoom: _fallbackZoom,
                      ),
                      minZoom: 3,
                      maxZoom: 18,
                      // Rotation and tilt add nothing here and would skew future
                      // pins, so the map stays flat and north-up.
                      movements: const MapMovements(
                        rotate: false,
                        pitch: false,
                      ),
                    ),
                    onMapCreated: _onMapCreated,
                    onStyleLoaded: _onStyleLoaded,
                    onError: _onMapError,
                    layers: [
                      if (_zones.isNotEmpty)
                        PolygonLayer(
                          polygons: [
                            for (final zone in _zones)
                              for (final polygon in zone.polygons)
                                if (polygon.isNotEmpty)
                                  Feature(
                                    geometry: Polygon.from([
                                      for (final ring in polygon)
                                        [
                                          for (final point in ring)
                                            Geographic(
                                              lon: point[1],
                                              lat: point[0],
                                            ),
                                        ],
                                    ]),
                                  ),
                          ],
                          color: const .literal(AppColors.primary),
                          opacity: const .literal(0.16),
                          outlineColor: const .literal(AppColors.primaryDark),
                        ),
                      ...layers,
                    ],
                    children: [
                      SourceAttribution(
                        // Clear of the floating nav and the screen's rounded corner.
                        padding: const EdgeInsets.only(right: 10, bottom: 96),
                        backgroundColor: Colors.black.withValues(alpha: 0.42),
                        iconColor: Colors.white,
                        textStyle: const TextStyle(
                          fontSize: 9.5,
                          height: 1.25,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
          ),
          if (_styleFailed && !_styleLoaded)
            Positioned.fill(
              child: ColoredBox(
                color: scheme.surface,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      strings.mapUnavailable,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: tokens.muted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (_reports.isNotEmpty && mapRenderingSupported)
            Positioned(
              left: 16,
              right: 16,
              bottom: 96,
              child: IgnorePointer(
                child: Center(
                  child: NsChip(
                    key: const Key('map-report-count'),
                    label: strings.myReportsTitle,
                    tone: NsChipTone.forest,
                    icon: Icons.pin_drop_rounded,
                    compact: true,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The card that opens when a report pin is tapped.
class _ReportSheet extends StatelessWidget {
  const _ReportSheet({required this.report});

  final SubmittedReport report;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final (statusLabel, statusTone) = _status(strings, report.status);
    final address = report.locationLabel?.trim() ?? '';
    final ward = report.ward;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 2, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: tokens.mint,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(
                    report.category.icon,
                    size: 21,
                    color: tokens.accentText,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        report.category.label(strings),
                        key: const Key('map-report-category'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: tokens.heading,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${strings.reportTrackingLabel} ${report.trackingCode}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: tokens.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                NsChip(label: statusLabel, tone: statusTone, compact: true),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              report.description,
              key: const Key('map-report-description'),
              style: TextStyle(
                fontSize: 13.5,
                height: 1.45,
                fontWeight: FontWeight.w600,
                color: tokens.ink,
              ),
            ),
            const SizedBox(height: 14),
            _DetailRow(
              icon: Icons.place_rounded,
              label: ward == null
                  ? (address.isEmpty
                        ? strings.reportReviewNoLocation
                        : address)
                  : (address.isEmpty
                        ? strings.wardLabel('$ward')
                        : '${strings.wardLabel('$ward')} · $address'),
            ),
            const SizedBox(height: 8),
            _DetailRow(
              key: const Key('map-report-coordinates'),
              icon: Icons.my_location_rounded,
              label: report.coordinates,
            ),
          ],
        ),
      ),
    );
  }

  static (String, NsChipTone) _status(AppStrings strings, String status) {
    return switch (status) {
      SubmittedReport.statusPending => (
        strings.reportStatusPending,
        NsChipTone.sun,
      ),
      SubmittedReport.statusUnderReview => (
        strings.reportStatusUnderReview,
        NsChipTone.sky,
      ),
      SubmittedReport.statusAssigned => (
        strings.reportStatusAssigned,
        NsChipTone.sky,
      ),
      SubmittedReport.statusResolved => (
        strings.reportStatusResolved,
        NsChipTone.green,
      ),
      SubmittedReport.statusCancelled => (
        strings.reportStatusCancelled,
        NsChipTone.muted,
      ),
      _ => (strings.reportStatusReported, NsChipTone.green),
    };
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({super.key, required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 14, color: tokens.muted),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              height: 1.4,
              fontWeight: FontWeight.w700,
              color: tokens.ink,
            ),
          ),
        ),
      ],
    );
  }
}
