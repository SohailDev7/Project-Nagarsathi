import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:maplibre/maplibre.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_strings.dart';
import '../../models/municipality.dart';
import '../../models/ward_zone.dart';
import '../../services/ward_zone_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/boundary_parser.dart';
import '../../utils/geo_polygon.dart';
import '../../utils/map_support.dart';
import '../../widgets/ns_back_button.dart';
import '../../widgets/ns_background.dart';
import '../../widgets/ns_card.dart';
import '../../widgets/ns_chip.dart';
import '../../widgets/ns_outline_button.dart';
import '../../widgets/ns_primary_button.dart';
import '../../widgets/ns_segmented_control.dart';

/// Super-admin console: municipal ward boundaries.
///
/// A super admin uploads a GeoJSON or KML file per municipality, reviews the
/// validation report (overlaps, gaps and malformed rings block activation),
/// and activates the set. Citizens resolve their ward from these boundaries as
/// soon as activation commits, and the Map tab draws them.
class WardZoneManagementScreen extends StatefulWidget {
  const WardZoneManagementScreen({
    super.key,
    this.service,
    this.initialMunicipality = Municipality.kmc,
  });

  static const routeName = '/admin/ward-zones';

  final WardZoneService? service;
  final Municipality initialMunicipality;

  @override
  State<WardZoneManagementScreen> createState() =>
      _WardZoneManagementScreenState();
}

class _WardZoneManagementScreenState extends State<WardZoneManagementScreen> {
  late final WardZoneService _service;
  late Municipality _municipality;

  List<WardZone> _activeZones = const [];
  int _version = 0;
  bool _loading = true;

  List<WardZone>? _parsedZones;
  String _fileName = '';
  BoundaryValidation? _validation;
  int? _selectedWard;
  bool _busy = false;
  String? _message;
  bool _messageIsError = false;

  final GlobalKey _mapSectionKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? WardZoneService.instance;
    _municipality = widget.initialMunicipality;
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait<Object>([
        _service.loadAll(_municipality),
        _service.currentVersion(_municipality),
      ]);
      if (!mounted) return;
      setState(() {
        _activeZones = [
          for (final zone in results[0] as List<WardZone>)
            if (zone.active) zone,
        ];
        _version = results[1] as int;
      });
    } catch (_) {
      // Offline: keep whatever is already on screen.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _switchMunicipality(int index) async {
    if (index == Municipality.values.indexOf(_municipality)) return;
    setState(() {
      _municipality = Municipality.values[index];
      _activeZones = const [];
      _parsedZones = null;
      _validation = null;
      _selectedWard = null;
      _fileName = '';
      _message = null;
      _loading = true;
    });
    await _load();
  }

  Future<void> _pickFile() async {
    final strings = context.l10n;
    setState(() {
      _message = null;
      _messageIsError = false;
    });
    PlatformFile? file;
    try {
      file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['geojson', 'json', 'kml'],
      );
    } catch (_) {
      _showMessage(strings.wardZoneFileError, isError: true);
      return;
    }
    if (file == null) return;
    final picked = file;

    Uint8List bytes;
    try {
      bytes = await picked.readAsBytes();
    } catch (_) {
      // Some platforms expose the file only through its path.
      final path = picked.path;
      if (path == null) {
        _showMessage(strings.wardZoneFileError, isError: true);
        return;
      }
      bytes = await File(path).readAsBytes();
    }
    if (bytes.isEmpty) {
      _showMessage(strings.wardZoneFileError, isError: true);
      return;
    }

    final parsed = BoundaryParser.parse(
      utf8.decode(bytes, allowMalformed: true),
      fileName: picked.name,
      municipality: _municipality,
    );
    if (!parsed.isUsable) {
      setState(() {
        _parsedZones = null;
        _selectedWard = null;
        _validation = BoundaryValidation(
          municipality: _municipality,
          zoneCount: 0,
          issues: [
            for (final error in {...parsed.errors, ...parsed.warnings})
              BoundaryIssue(error),
          ],
        );
        _fileName = picked.name;
      });
      return;
    }

    setState(() {
      _parsedZones = parsed.zones;
      _fileName = picked.name;
      _selectedWard = null;
      _validation = null;
      _busy = true;
    });

    final validation = await _service.validate(
      municipality: _municipality,
      zones: parsed.zones,
    );
    if (!mounted) return;
    setState(() {
      _validation = BoundaryValidation(
        municipality: _municipality,
        zoneCount: validation.zoneCount,
        issues: [
          for (final warning in parsed.warnings)
            BoundaryIssue(warning, blocking: false),
          ...validation.issues,
        ],
      );
      _busy = false;
    });
  }

  Future<void> _activate() async {
    final zones = _parsedZones;
    final validation = _validation;
    if (zones == null || validation == null) return;
    final strings = context.l10n;
    setState(() => _busy = true);
    try {
      final version = await _service.activate(
        municipality: _municipality,
        zones: zones,
        sourceFileName: _fileName,
        validation: validation,
      );
      if (!mounted) return;
      setState(() {
        _version = version;
        _parsedZones = null;
        _selectedWard = null;
        _fileName = '';
        _validation = null;
      });
      _showMessage(strings.wardZoneActivated(version));
      await _load();
    } on WardZoneException catch (error) {
      _showMessage(error.message, isError: true);
    } catch (_) {
      _showMessage(strings.wardZoneValidationFailed, isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clear() async {
    final strings = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.wardZoneClear),
        content: Text(strings.wardZoneClearConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(strings.confirm),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      await _service.clear(_municipality);
      if (!mounted) return;
      setState(() {
        _activeZones = const [];
        _selectedWard = null;
      });
      _showMessage(strings.wardZoneCleared);
      await _load();
    } catch (_) {
      _showMessage(strings.wardZoneValidationFailed, isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _messageIsError = isError;
    });
  }

  void _selectWard(int? ward, {bool toggle = false, bool scrollToMap = false}) {
    setState(() {
      _selectedWard = (toggle && _selectedWard == ward) ? null : ward;
    });
    if (scrollToMap) {
      final ctx = _mapSectionKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          alignment: 0.08,
        );
      }
    }
  }

  Future<void> _openFullscreenMap(List<WardZone> zones) async {
    final result = await Navigator.of(context).push<int?>(
      MaterialPageRoute(
        builder: (_) => _FullscreenZoneMapScreen(
          municipality: _municipality,
          zones: zones,
          initialSelectedWard: _selectedWard,
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _selectedWard = result);
  }

  List<WardZone> get _previewZones => _parsedZones ?? _activeZones;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final zones = _previewZones;

    return Scaffold(
      body: NsBackground(
        staff: true,
        ambientGlow: true,
        child: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            children: [
              Row(
                children: [
                  const NsBackButton(),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      strings.wardZonesTitle,
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        color: tokens.heading,
                        letterSpacing: -0.5,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                strings.wardZonesSubtitle,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                  color: tokens.muted,
                ),
              ),
              const SizedBox(height: 16),
              NsSegmentedControl(
                segments: [for (final item in Municipality.values) item.code],
                selectedIndex: Municipality.values.indexOf(_municipality),
                onChanged: _switchMunicipality,
              ),
              const SizedBox(height: 16),
              NsCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _municipality.name,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                              color: tokens.heading,
                            ),
                          ),
                        ),
                        NsChip(
                          label: _loading
                              ? '…'
                              : strings.wardZoneActiveSummary(
                                  _version,
                                  _activeZones.length,
                                ),
                          compact: true,
                          tone: _activeZones.isEmpty
                              ? NsChipTone.sun
                              : NsChipTone.green,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    NsOutlineButton(
                      label: strings.wardZoneUpload,
                      icon: Icons.upload_file_rounded,
                      onPressed: _busy ? null : _pickFile,
                    ),
                    if (_fileName.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            Icons.description_outlined,
                            size: 15,
                            color: tokens.muted,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _fileName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: tokens.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (_activeZones.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      NsOutlineButton(
                        label: strings.wardZoneClear,
                        icon: Icons.layers_clear_rounded,
                        tone: NsOutlineTone.danger,
                        onPressed: _busy ? null : _clear,
                      ),
                    ],
                  ],
                ),
              ),
              if (_message != null) ...[
                const SizedBox(height: 12),
                NsCard(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Icon(
                        _messageIsError
                            ? Icons.error_outline_rounded
                            : Icons.check_circle_outline_rounded,
                        size: 18,
                        color: _messageIsError
                            ? Theme.of(context).colorScheme.error
                            : AppColors.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _message!,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
                            fontWeight: FontWeight.w700,
                            color: tokens.heading,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_busy) ...[
                const SizedBox(height: 16),
                const Center(
                  child: SizedBox(
                    width: 26,
                    height: 26,
                    child: CircularProgressIndicator(strokeWidth: 2.6),
                  ),
                ),
              ],
              if (_validation != null) ...[
                const SizedBox(height: 16),
                _ValidationCard(validation: _validation!),
                if (_validation!.canActivate) ...[
                  const SizedBox(height: 12),
                  NsPrimaryButton(
                    label: strings.wardZoneActivate,
                    icon: Icons.public_rounded,
                    isLoading: _busy,
                    onPressed: _busy ? null : _activate,
                  ),
                ],
              ],
              if (zones.isNotEmpty) ...[
                const SizedBox(height: 18),
                Container(
                  key: _mapSectionKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              strings.wardZoneMapTitle,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                                color: tokens.heading,
                              ),
                            ),
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () => _openFullscreenMap(zones),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.mint,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: tokens.border),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.open_in_full_rounded,
                                    size: 13,
                                    color: tokens.accentText,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    strings.wardZoneFullscreen,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: tokens.accentText,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        strings.wardZoneInspectHint,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: tokens.muted,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _WardChipBar(
                        zones: zones,
                        selectedWard: _selectedWard,
                        onSelectWard: (ward) => _selectWard(
                          ward,
                          toggle: ward != null,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: tokens.border,
                            width: NsTokens.borderWidth,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: SizedBox(
                            height: 310,
                            child: _WardBoundaryMap(
                              zones: zones,
                              selectedWard: _selectedWard,
                              onSelectWard: (ward) => _selectWard(ward),
                              onToggleFullscreen: () =>
                                  _openFullscreenMap(zones),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  '${strings.wardZoneListTitle} (${zones.length})',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    color: tokens.heading,
                  ),
                ),
                const SizedBox(height: 8),
                for (final zone in zones) ...[
                  _ZoneRow(
                    zone: zone,
                    selected: zone.ward == _selectedWard,
                    onTap: () => _selectWard(
                      zone.ward,
                      toggle: true,
                      scrollToMap: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ] else if (!_loading && _parsedZones == null) ...[
                const SizedBox(height: 20),
                Text(
                  strings.wardZoneNone,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.muted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _WardChipBar extends StatelessWidget {
  const _WardChipBar({
    required this.zones,
    required this.selectedWard,
    required this.onSelectWard,
  });

  final List<WardZone> zones;
  final int? selectedWard;
  final ValueChanged<int?> onSelectWard;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: zones.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final isAll = index == 0;
          final ward = isAll ? null : zones[index - 1].ward;
          final active = ward == selectedWard;
          return GestureDetector(
            onTap: () => onSelectWard(ward),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active ? AppColors.primary : tokens.surface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: active ? AppColors.primaryDark : tokens.border,
                  width: 1.5,
                ),
              ),
              child: Text(
                isAll ? strings.wardZoneAllWards : 'W$ward',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: active ? Colors.white : tokens.heading,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _WardBoundaryMap extends StatefulWidget {
  const _WardBoundaryMap({
    required this.zones,
    required this.selectedWard,
    required this.onSelectWard,
    this.onToggleFullscreen,
    this.isFullscreen = false,
  });

  final List<WardZone> zones;
  final int? selectedWard;
  final ValueChanged<int?> onSelectWard;
  final VoidCallback? onToggleFullscreen;
  final bool isFullscreen;

  @override
  State<_WardBoundaryMap> createState() => _WardBoundaryMapState();
}

class _WardBoundaryMapState extends State<_WardBoundaryMap> {
  static const _lightStyleUrl = 'https://tiles.openfreemap.org/styles/bright';
  static const _darkStyleUrl = 'https://styles.maptoolkit.org/dark.json';

  MapController? _controller;
  bool _styleLoaded = false;

  WardZone? get _selectedZone {
    final target = widget.selectedWard;
    if (target == null) return null;
    for (final zone in widget.zones) {
      if (zone.ward == target) return zone;
    }
    return null;
  }

  List<double> _targetBounds() {
    final selected = _selectedZone;
    if (selected != null && selected.polygons.isNotEmpty) {
      return selected.bbox;
    }
    final allPolygons = <List<List<List<double>>>>[
      for (final zone in widget.zones) ...zone.polygons,
    ];
    if (allPolygons.isEmpty) return const [27.6, 85.2, 27.8, 85.4];
    return bboxOfPolygons(allPolygons);
  }

  CameraUpdate _cameraUpdateForBounds(List<double> box) {
    final south = box[0];
    final west = box[1];
    final north = box[2];
    final east = box[3];
    if ((north - south).abs() < 1e-6 || (east - west).abs() < 1e-6) {
      return CameraUpdate.position(
        center: Geographic(lon: (west + east) / 2, lat: (south + north) / 2),
        zoom: 15,
      );
    }
    return CameraUpdate.bounds(
      GeoBox(west: west, south: south, east: east, north: north),
      padding: EdgeInsets.all(widget.isFullscreen ? 48 : 28),
      maxZoom: _selectedZone != null ? 16.5 : 15.0,
    );
  }

  Future<void> _fitCamera({bool animate = true}) async {
    final controller = _controller;
    if (controller == null || !_styleLoaded) return;
    final update = _cameraUpdateForBounds(_targetBounds());
    if (animate) {
      await controller.animateCamera(
        update,
        animation: const CameraAnimation.ease(
          duration: Duration(milliseconds: 380),
        ),
      );
    } else {
      await controller.moveCamera(update);
    }
  }

  Future<void> _zoomBy(double delta) async {
    final controller = _controller;
    if (controller == null || !_styleLoaded) return;
    final current = controller.getCamera();
    final nextZoom = (current.zoom + delta).clamp(8.0, 18.0);
    await controller.animateCamera(
      CameraUpdate.position(center: current.center, zoom: nextZoom),
      animation: const CameraAnimation.ease(
        duration: Duration(milliseconds: 200),
      ),
    );
  }

  void _stepWard(int delta) {
    if (widget.zones.isEmpty) return;
    final current = _selectedZone;
    if (current == null) {
      widget.onSelectWard(widget.zones.first.ward);
      return;
    }
    final idx = widget.zones.indexWhere((z) => z.ward == current.ward);
    if (idx < 0) return;
    final nextIdx = (idx + delta) % widget.zones.length;
    widget.onSelectWard(widget.zones[nextIdx < 0 ? widget.zones.length - 1 : nextIdx].ward);
  }

  @override
  void didUpdateWidget(covariant _WardBoundaryMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedWard != widget.selectedWard ||
        oldWidget.zones != widget.zones) {
      _fitCamera();
    }
  }

  Geographic _zoneLabelPoint(WardZone zone) {
    final box = zone.bbox;
    if (zone.polygons.isEmpty || zone.polygons.first.isEmpty) {
      return Geographic(
        lon: (box[1] + box[3]) / 2,
        lat: (box[0] + box[2]) / 2,
      );
    }
    // Use the largest polygon's outer ring centroid when it lies inside.
    var best = zone.polygons.first;
    var bestArea = -1.0;
    for (final polygon in zone.polygons) {
      if (polygon.isEmpty) continue;
      final area = ringAreaSqKm(polygon.first);
      if (area > bestArea) {
        bestArea = area;
        best = polygon;
      }
    }
    final ring = best.first;
    var latSum = 0.0;
    var lngSum = 0.0;
    for (final point in ring) {
      latSum += point[0];
      lngSum += point[1];
    }
    final cLat = latSum / ring.length;
    final cLng = lngSum / ring.length;
    if (pointInPolygon(cLat, cLng, best)) {
      return Geographic(lon: cLng, lat: cLat);
    }
    final polyBox = bboxOfPolygons([best]);
    for (var r = 1; r < 5; r++) {
      for (var c = 1; c < 5; c++) {
        final lat = polyBox[0] + (polyBox[2] - polyBox[0]) * r / 5;
        final lng = polyBox[1] + (polyBox[3] - polyBox[1]) * c / 5;
        if (pointInPolygon(lat, lng, best)) {
          return Geographic(lon: lng, lat: lat);
        }
      }
    }
    return Geographic(
      lon: (polyBox[1] + polyBox[3]) / 2,
      lat: (polyBox[0] + polyBox[2]) / 2,
    );
  }

  List<Feature<Polygon>> _polygonFeatures(Iterable<WardZone> zones) {
    final features = <Feature<Polygon>>[];
    for (final zone in zones) {
      for (final polygon in zone.polygons) {
        if (polygon.isEmpty) continue;
        features.add(
          Feature(
            geometry: Polygon.from([
              for (final ring in polygon)
                [
                  for (final point in ring)
                    Geographic(lon: point[1], lat: point[0]),
                ],
            ]),
          ),
        );
      }
    }
    return features;
  }

  List<Feature<LineString>> _outlineFeatures(WardZone zone) {
    final features = <Feature<LineString>>[];
    for (final polygon in zone.polygons) {
      for (final ring in polygon) {
        if (ring.length < 2) continue;
        features.add(
          Feature(
            geometry: LineString.from([
              for (final point in ring)
                Geographic(lon: point[1], lat: point[0]),
            ]),
          ),
        );
      }
    }
    return features;
  }

  void _handleMapTap(MapEventClick event) {
    final lat = event.point.lat;
    final lng = event.point.lon;
    for (final zone in widget.zones) {
      if (zone.contains(lat, lng)) {
        widget.onSelectWard(zone.ward);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selected = _selectedZone;

    if (!mapRenderingSupported) {
      return ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: Center(
          child: Text(
            selected == null
                ? '${widget.zones.length} wards'
                : selected.label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: tokens.muted,
            ),
          ),
        ),
      );
    }

    final unselectedZones = selected == null
        ? widget.zones
        : [
            for (final zone in widget.zones)
              if (zone.ward != selected.ward) zone,
          ];
    final basePolygons = _polygonFeatures(unselectedZones);
    final selectedPolygons = selected == null
        ? const <Feature<Polygon>>[]
        : _polygonFeatures([selected]);
    final selectedOutlines = selected == null
        ? const <Feature<LineString>>[]
        : _outlineFeatures(selected);

    final initialBox = _targetBounds();
    final initialCenter = Geographic(
      lon: (initialBox[1] + initialBox[3]) / 2,
      lat: (initialBox[0] + initialBox[2]) / 2,
    );

    return Stack(
      children: [
        MapLibreMap(
          // Claim drag/pinch gestures so scouting on the map never scrolls the
          // surrounding ListView.
          gestureRecognizers: const {
            Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
          },
          options: MapOptions(
            style: MapStyle.url(isDark ? _darkStyleUrl : _lightStyleUrl),
            initCamera: CameraUpdate.position(center: initialCenter, zoom: 11.4),
            minZoom: 8,
            maxZoom: 18,
            movements: const MapMovements(rotate: false, pitch: false),
          ),
          onMapCreated: (controller) => _controller = controller,
          onStyleLoaded: (_) {
            _styleLoaded = true;
            _fitCamera(animate: false);
          },
          onClick: _handleMapTap,
          layers: [
            if (basePolygons.isNotEmpty)
              PolygonLayer(
                id: 'ward-zones-base',
                polygons: basePolygons,
                color: const .literal(AppColors.primary),
                opacity: .literal(selected == null ? 0.16 : 0.08),
                outlineColor: const .literal(AppColors.primaryDark),
              ),
            if (selectedPolygons.isNotEmpty)
              PolygonLayer(
                id: 'ward-zones-selected',
                polygons: selectedPolygons,
                color: const .literal(AppColors.sun),
                opacity: const .literal(0.28),
                outlineColor: const .literal(AppColors.primaryDark),
              ),
            if (selectedOutlines.isNotEmpty)
              PolylineLayer(
                id: 'ward-zones-selected-outline',
                polylines: selectedOutlines,
                color: .literal(isDark ? AppColors.sun : AppColors.primaryDark),
                width: const .literal(3.2),
              ),
          ],
          children: [
            WidgetLayer(
              markers: [
                for (final zone in widget.zones)
                  Marker(
                    point: _zoneLabelPoint(zone),
                    size: zone.ward == selected?.ward
                        ? const Size(38, 26)
                        : const Size(28, 22),
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: zone.ward == selected?.ward
                              ? AppColors.primaryDark
                              : (isDark
                                    ? Colors.black.withValues(alpha: 0.72)
                                    : Colors.white.withValues(alpha: 0.88)),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: zone.ward == selected?.ward
                                ? Colors.white
                                : AppColors.primaryDark.withValues(alpha: 0.65),
                            width: zone.ward == selected?.ward ? 1.5 : 1,
                          ),
                        ),
                        child: Text(
                          '${zone.ward}',
                          style: TextStyle(
                            fontSize: zone.ward == selected?.ward ? 11 : 9.5,
                            fontWeight: FontWeight.w900,
                            height: 1.05,
                            color: zone.ward == selected?.ward
                                ? Colors.white
                                : (isDark ? Colors.white : AppColors.primaryDark),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            SourceAttribution(
              padding: const EdgeInsets.only(right: 8, bottom: 8),
              backgroundColor: Colors.black.withValues(alpha: 0.4),
              iconColor: Colors.white,
              textStyle: const TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ],
        ),
        Positioned(
          top: 10,
          left: 10,
          child: _MapPillButton(
            icon: Icons.fit_screen_rounded,
            label: strings.wardZoneFitAll,
            onTap: () {
              if (widget.selectedWard != null) {
                widget.onSelectWard(null);
              } else {
                _fitCamera();
              }
            },
          ),
        ),
        Positioned(
          top: 10,
          right: 10,
          child: Column(
            children: [
              if (widget.onToggleFullscreen != null) ...[
                _MapIconButton(
                  icon: widget.isFullscreen
                      ? Icons.close_fullscreen_rounded
                      : Icons.open_in_full_rounded,
                  tooltip: strings.wardZoneFullscreen,
                  onTap: widget.onToggleFullscreen!,
                ),
                const SizedBox(height: 6),
              ],
              _MapIconButton(
                icon: Icons.add_rounded,
                onTap: () => _zoomBy(1),
              ),
              const SizedBox(height: 6),
              _MapIconButton(
                icon: Icons.remove_rounded,
                onTap: () => _zoomBy(-1),
              ),
            ],
          ),
        ),
        if (selected != null)
          Positioned(
            left: 10,
            bottom: 10,
            right: 110,
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: tokens.surface.withValues(alpha: 0.94),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: tokens.border, width: 1.5),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GestureDetector(
                      onTap: () => _stepWard(-1),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Icon(
                          Icons.chevron_left_rounded,
                          size: 18,
                          color: tokens.heading,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            selected.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                              color: tokens.heading,
                            ),
                          ),
                          Text(
                            '${strings.wardZoneArea(selected.areaSqKm.toStringAsFixed(2))} · '
                            '${strings.wardZonePoints(selected.pointCount)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    GestureDetector(
                      onTap: () => _stepWard(1),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                          color: tokens.heading,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _MapPillButton extends StatelessWidget {
  const _MapPillButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Material(
      color: tokens.surface.withValues(alpha: 0.94),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(color: tokens.border, width: 1.5),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: tokens.heading),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: tokens.heading,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MapIconButton extends StatelessWidget {
  const _MapIconButton({
    required this.icon,
    required this.onTap,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final button = Material(
      color: tokens.surface.withValues(alpha: 0.94),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: tokens.border, width: 1.5),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(
          width: 34,
          height: 34,
          child: Icon(icon, size: 18, color: tokens.heading),
        ),
      ),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}

class _FullscreenZoneMapScreen extends StatefulWidget {
  const _FullscreenZoneMapScreen({
    required this.municipality,
    required this.zones,
    required this.initialSelectedWard,
  });

  final Municipality municipality;
  final List<WardZone> zones;
  final int? initialSelectedWard;

  @override
  State<_FullscreenZoneMapScreen> createState() =>
      _FullscreenZoneMapScreenState();
}

class _FullscreenZoneMapScreenState extends State<_FullscreenZoneMapScreen> {
  late int? _selectedWard = widget.initialSelectedWard;

  void _close() => Navigator.of(context).pop(_selectedWard);

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                child: Row(
                  children: [
                    _MapIconButton(
                      icon: Icons.arrow_back_rounded,
                      onTap: _close,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        widget.municipality.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: tokens.heading,
                        ),
                      ),
                    ),
                    NsChip(
                      label: '${widget.zones.length}',
                      compact: true,
                      tone: NsChipTone.green,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: _WardChipBar(
                  zones: widget.zones,
                  selectedWard: _selectedWard,
                  onSelectWard: (ward) => setState(() {
                    _selectedWard = (ward != null && _selectedWard == ward)
                        ? null
                        : ward;
                  }),
                ),
              ),
              Expanded(
                child: _WardBoundaryMap(
                  zones: widget.zones,
                  selectedWard: _selectedWard,
                  isFullscreen: true,
                  onSelectWard: (ward) => setState(() => _selectedWard = ward),
                  onToggleFullscreen: _close,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ValidationCard extends StatelessWidget {
  const _ValidationCard({required this.validation});

  final BoundaryValidation validation;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final errors = validation.blockers;
    final warnings = validation.warnings;
    final ready = validation.canActivate;

    return NsCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                ready ? Icons.verified_rounded : Icons.warning_amber_rounded,
                size: 18,
                color: ready
                    ? AppColors.primary
                    : Theme.of(context).colorScheme.error,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  ready ? strings.wardZoneReady : strings.wardZoneIssues,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: tokens.heading,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            strings.wardZoneReadyBody(validation.zoneCount),
            style: TextStyle(
              fontSize: 12,
              height: 1.4,
              fontWeight: FontWeight.w600,
              color: tokens.muted,
            ),
          ),
          for (final issue in errors) ...[
            const SizedBox(height: 8),
            _IssueLine(message: issue.message, blocking: true),
          ],
          for (final warning in warnings.take(6)) ...[
            const SizedBox(height: 8),
            _IssueLine(message: warning.message, blocking: false),
          ],
          if (warnings.length > 6) ...[
            const SizedBox(height: 6),
            Text(
              '+${warnings.length - 6}',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: tokens.muted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _IssueLine extends StatelessWidget {
  const _IssueLine({required this.message, required this.blocking});

  final String message;
  final bool blocking;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(
            blocking ? Icons.close_rounded : Icons.info_outline_rounded,
            size: 14,
            color: blocking
                ? Theme.of(context).colorScheme.error
                : tokens.muted,
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            message,
            style: TextStyle(
              fontSize: 11.8,
              height: 1.45,
              fontWeight: FontWeight.w600,
              color: blocking ? tokens.heading : tokens.muted,
            ),
          ),
        ),
      ],
    );
  }
}

class _ZoneRow extends StatelessWidget {
  const _ZoneRow({
    required this.zone,
    required this.selected,
    required this.onTap,
  });

  final WardZone zone;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    return GestureDetector(
      onTap: onTap,
      child: NsCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        radius: 18,
        depth: 3,
        color: selected ? tokens.mint.withValues(alpha: 0.55) : null,
        borderColor: selected ? AppColors.primary : null,
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? AppColors.primary : tokens.mint,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '${zone.ward}',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                  color: selected ? Colors.white : tokens.accentText,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          zone.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: tokens.heading,
                          ),
                        ),
                      ),
                      if (selected) ...[
                        const SizedBox(width: 6),
                        NsChip(
                          label: strings.wardZoneInspecting,
                          compact: true,
                          tone: NsChipTone.green,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${strings.wardZoneArea(zone.areaSqKm.toStringAsFixed(2))} · '
                    '${strings.wardZonePoints(zone.pointCount)} · '
                    '${strings.wardZoneRings(zone.polygons.length)}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              Icons.center_focus_strong_rounded,
              size: 18,
              color: selected ? AppColors.primaryDark : tokens.muted,
            ),
          ],
        ),
      ),
    );
  }
}
