import 'package:maplibre/maplibre.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../constants/app_strings.dart';
import '../repo/location_service.dart';
import '../constants/map_styles.dart';
import '../constants/map_support.dart';
import 'report_wizard_palette.dart';
import '../viewmodel/report_location_picker_view_model.dart';

/// Lets the citizen mark exactly where the problem is on a map.
///
/// The pin is fixed in the middle of the map, so the spot is whatever sits
/// under it: dragging the map moves the spot, and each time the map settles
/// [onChanged] reports the coordinates at the pin. The search bar above the map
/// finds a landmark by name and jumps there, the way a maps app does, and the
/// button on the right recentres on the phone's own fix.
///
/// Hosts without a MapLibre platform (widget tests, unsupported platforms) get
/// a plain card with the coordinates instead of a blank hole, so the wizard
/// keeps working and the coordinates it already has are never lost.
class NsReportLocationPicker extends StatelessWidget {
  const NsReportLocationPicker({
    super.key,
    required this.latitude,
    required this.longitude,
    required this.onChanged,
    this.onPlaceSelected,
    this.height = 220,
    this.locationService = const LocationService(),
  });

  /// Spot currently marked, or null while nothing is pinned yet.
  final double? latitude;
  final double? longitude;

  /// Called with the spot under the pin whenever the map settles elsewhere.
  final ValueChanged<({double latitude, double longitude})> onChanged;

  /// Called with the name of a place picked from the search results, so the
  /// report can keep the landmark the citizen looked for.
  final ValueChanged<String>? onPlaceSelected;

  /// Fixed height, or null to fill whatever space the parent gives this widget.
  final double? height;

  /// Overridable for tests so the location plugin is not needed.
  final LocationService locationService;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<ReportLocationPickerViewModel>(
      create: (_) =>
          ReportLocationPickerViewModel(locationService: locationService),
      child: _ReportLocationPickerView(
        latitude: latitude,
        longitude: longitude,
        onChanged: onChanged,
        onPlaceSelected: onPlaceSelected,
        height: height,
      ),
    );
  }
}

class _ReportLocationPickerView extends StatefulWidget {
  const _ReportLocationPickerView({
    required this.latitude,
    required this.longitude,
    required this.onChanged,
    required this.onPlaceSelected,
    required this.height,
  });

  final double? latitude;
  final double? longitude;
  final ValueChanged<({double latitude, double longitude})> onChanged;
  final ValueChanged<String>? onPlaceSelected;
  final double? height;

  @override
  State<_ReportLocationPickerView> createState() =>
      _ReportLocationPickerViewState();
}

class _ReportLocationPickerViewState extends State<_ReportLocationPickerView> {
  /// Kathmandu, shown until the citizen pins a spot of their own.
  static const _fallback = Geographic(lon: 85.3240, lat: 27.7172);
  static const _zoom = 16.5;
  static const _coordinateTolerance = 1e-7;

  MapController? _controller;
  bool _styleLoaded = false;

  /// True when the map style could not load, as happens with no internet.
  bool _styleFailed = false;

  /// Bumped by "Try again" so the map is built anew and reloads its style.
  int _mapAttempt = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<ReportLocationPickerViewModel>().refreshLandmarks(
        widget.latitude,
        widget.longitude,
      );
    });
  }

  @override
  void didUpdateWidget(_ReportLocationPickerView original) {
    super.didUpdateWidget(original);
    if (original.latitude != widget.latitude ||
        original.longitude != widget.longitude) {
      _syncCamera();
      context.read<ReportLocationPickerViewModel>().refreshLandmarks(
        widget.latitude,
        widget.longitude,
      );
    }
  }

  void _onMapCreated(MapController controller) {
    _controller = controller;
  }

  void _onStyleLoaded(StyleController style) {
    if (!_styleLoaded && mounted) {
      setState(() {
        _styleLoaded = true;
        _styleFailed = false;
      });
    }
    _syncCamera();
  }

  /// A failed tile or glyph keeps the map usable; a style the map never loaded
  /// leaves a blank hole, so the picker shows an offline card instead.
  void _onMapError(MapEventError error) {
    if (error.kind != MapErrorKind.style || _styleLoaded || _styleFailed) {
      return;
    }
    if (mounted) setState(() => _styleFailed = true);
  }

  void _retryMap() {
    setState(() {
      _styleLoaded = false;
      _styleFailed = false;
      _mapAttempt += 1;
    });
  }

  /// Keeps the pin on the spot the wizard holds, without fighting a drag: a
  /// drag already reported its own coordinates back, so the camera and the
  /// widget agree and nothing moves.
  void _syncCamera() {
    final controller = _controller;
    final lat = widget.latitude;
    final lon = widget.longitude;
    if (!_styleLoaded || controller == null || lat == null || lon == null) {
      return;
    }
    final camera = controller.camera;
    if (camera != null &&
        (camera.center.lat - lat).abs() < _coordinateTolerance &&
        (camera.center.lon - lon).abs() < _coordinateTolerance) {
      return;
    }
    controller.moveCamera(
      CameraUpdate.position(
        center: Geographic(lat: lat, lon: lon),
        zoom: camera?.zoom ?? _zoom,
      ),
    );
  }

  void _onCameraMoveEnd(MapEventCameraMoveEnd event) {
    final center = event.camera.center;
    if (center.lat == widget.latitude && center.lon == widget.longitude) return;
    widget.onChanged((latitude: center.lat, longitude: center.lon));
  }

  Future<void> _useCurrentLocation(
    ReportLocationPickerViewModel viewModel,
  ) async {
    final fix = await viewModel.useCurrentLocation();
    if (!mounted) return;

    if (fix == null) {
      final messenger = ScaffoldMessenger.of(context);
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(content: Text(context.l10n.reportLocationFailed)),
      );
      return;
    }
    _controller?.moveCamera(
      CameraUpdate.position(
        center: Geographic(lat: fix.latitude, lon: fix.longitude),
        zoom: _zoom,
      ),
    );
    widget.onChanged(fix);
  }

  /// Jumps the map to the chosen place and keeps its name for the report.
  void _selectResult(
    ReportLocationPickerViewModel viewModel,
    MapSearchResult result,
  ) {
    final chosen = viewModel.selectResult(result);
    _controller?.moveCamera(
      CameraUpdate.position(
        center: Geographic(lat: chosen.latitude, lon: chosen.longitude),
        zoom: _zoom,
      ),
    );
    widget.onChanged((latitude: chosen.latitude, longitude: chosen.longitude));
    widget.onPlaceSelected?.call(chosen.label);
  }

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    final viewModel = context.watch<ReportLocationPickerViewModel>();
    final coordinates = viewModel.coordinatesFor(
      widget.latitude,
      widget.longitude,
    );
    final card = Stack(
      children: [
        Positioned.fill(
          child: mapRenderingSupported
              ? (_styleFailed
                    ? _buildOfflineCard(context, p, coordinates)
                    : _buildMap(context, viewModel))
              : _buildStaticCard(context, p, coordinates),
        ),
        if (mapRenderingSupported && !_styleFailed) ...[
          // The pin sits fixed; the map slides underneath it.
          Positioned.fill(
            child: IgnorePointer(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 24),
                  child: Transform.scale(
                    scaleX: 0.95,
                    child: Icon(
                      Icons.location_on_rounded,
                      size: 46,
                      color: p.accentButton,
                      shadows: const [
                        Shadow(
                          color: Colors.black38,
                          blurRadius: 10,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (coordinates != null)
            Positioned(
              left: 12,
              bottom: 12,
              child: _buildCoordinatesChip(context, p, coordinates),
            ),
        ],
        Positioned(
          right: 12,
          top: 62,
          child: _buildMapControlsCapsule(context, p, viewModel),
        ),
        _buildSearch(context, p, viewModel),
      ],
    );

    final mapFrame = ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: card,
    );

    return Column(
      mainAxisSize: widget.height == null ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.height == null)
          Expanded(child: mapFrame)
        else
          SizedBox(height: widget.height, child: mapFrame),
        if (viewModel.nearbyLandmarks.isNotEmpty)
          _buildNearbyLandmarks(context, p, viewModel),
      ],
    );
  }

  Widget _buildMap(
    BuildContext context,
    ReportLocationPickerViewModel viewModel,
  ) {
    final center = widget.latitude != null && widget.longitude != null
        ? Geographic(lat: widget.latitude!, lon: widget.longitude!)
        : _fallback;

    return MapLibreMap(
      key: ValueKey(
        'map-style-${viewModel.satellite ? 'satellite' : 'vector'}-$_mapAttempt',
      ),
      options: MapOptions(
        style: viewModel.satellite
            ? MapStyle.json(MapStyles.satellite)
            : MapStyle.url(
                MapStyles.forBrightness(Theme.of(context).brightness),
              ),
        initCamera: CameraUpdate.position(center: center, zoom: _zoom),
        minZoom: 3,
        maxZoom: 18,
        // The pin marks a flat, north-up spot; rotation and tilt would make it
        // harder to place.
        movements: const MapMovements(rotate: false, pitch: false),
      ),
      onMapCreated: _onMapCreated,
      onStyleLoaded: _onStyleLoaded,
      onError: _onMapError,
      onCameraMoveEnd: _onCameraMoveEnd,
      children: [
        SourceAttribution(
          padding: const EdgeInsets.only(right: 6, bottom: 4),
          backgroundColor: Colors.black.withValues(alpha: 0.42),
          iconColor: Colors.white,
          textStyle: const TextStyle(
            fontSize: 8.5,
            height: 1.2,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      ],
    );
  }

  Widget _buildCoordinatesChip(
    BuildContext context,
    ReportWizardPalette p,
    String coordinates,
  ) {
    return WizardFrostedSurface(
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: p.hairline, width: 0.75),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Text(
          coordinates,
          key: const Key('report-location-coordinates'),
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: p.heading,
          ),
        ),
      ),
    );
  }

  /// Grouped frosted glass Apple Maps control pill (Locate + Map layer).
  Widget _buildMapControlsCapsule(
    BuildContext context,
    ReportWizardPalette p,
    ReportLocationPickerViewModel viewModel,
  ) {
    final isSatellite = viewModel.satellite;

    return WizardFrostedSurface(
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: p.hairline, width: 0.75),
      child: IntrinsicWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (mapRenderingSupported) ...[
              InkWell(
                key: const Key('report-location-use-current'),
                onTap: viewModel.locating
                    ? null
                    : () => _useCurrentLocation(viewModel),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 9,
                  ),
                  child: Center(
                    child: viewModel.locating
                        ? SizedBox(
                            width: 17,
                            height: 17,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: p.accent,
                            ),
                          )
                        : Icon(
                            Icons.my_location_rounded,
                            size: 18,
                            color: p.accent,
                          ),
                  ),
                ),
              ),
              Divider(height: 0.75, thickness: 0.75, color: p.hairline),
            ],
            if (!_styleFailed) ...[
              Divider(height: 0.75, thickness: 0.75, color: p.hairline),
              Tooltip(
                message: isSatellite
                    ? 'Switch to Vector Map'
                    : 'Switch to Satellite',
                child: InkWell(
                  key: const Key('map-layer-toggle'),
                  onTap: viewModel.toggleMapStyle,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 9,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          isSatellite
                              ? Icons.map_outlined
                              : Icons.satellite_alt_rounded,
                          size: 16,
                          color: p.accent,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          isSatellite ? 'Vector' : 'Satellite',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: p.heading,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildNearbyLandmarks(
    BuildContext context,
    ReportWizardPalette p,
    ReportLocationPickerViewModel viewModel,
  ) {
    final landmarks = viewModel.nearbyLandmarks;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Nearby landmarks',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: p.muted,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (var i = 0; i < landmarks.length; i++)
                Material(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    key: Key('nearby-landmark-$i'),
                    borderRadius: BorderRadius.circular(999),
                    onTap: () {
                      widget.onPlaceSelected?.call(landmarks[i]);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: p.hairline, width: 0.75),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.place_outlined, size: 14, color: p.accent),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              landmarks[i],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                color: p.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Floating frosted search bar above the map.
  Widget _buildSearch(
    BuildContext context,
    ReportWizardPalette p,
    ReportLocationPickerViewModel viewModel,
  ) {
    final strings = context.l10n;
    final hasResults = viewModel.hasResults;
    final showEmpty = viewModel.showEmpty;

    return Positioned(
      left: 12,
      right: 12,
      top: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WizardFrostedSurface(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.hairline, width: 0.75),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: TextField(
                key: const Key('report-location-search'),
                controller: viewModel.searchController,
                focusNode: viewModel.searchFocus,
                textInputAction: TextInputAction.search,
                textCapitalization: TextCapitalization.words,
                onSubmitted: (_) => viewModel.runSearch(),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: p.ink,
                ),
                decoration: InputDecoration(
                  hintText: strings.reportLandmarkSearchHint,
                  hintStyle: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w400,
                    color: p.muted,
                  ),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: 19,
                    color: p.muted,
                  ),
                  suffixIcon: viewModel.searching
                      ? Padding(
                          padding: const EdgeInsets.all(14),
                          child: SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: p.accent,
                            ),
                          ),
                        )
                      : IconButton(
                          key: const Key('report-location-search-go'),
                          tooltip: strings.reportLandmarkSearchHint,
                          onPressed: viewModel.runSearch,
                          icon: Icon(
                            Icons.arrow_forward_rounded,
                            size: 18,
                            color: p.accent,
                          ),
                        ),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 11),
                ),
              ),
            ),
          ),
          if (hasResults || showEmpty) ...[
            const SizedBox(height: 6),
            WizardFrostedSurface(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.hairline, width: 0.75),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: showEmpty
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                        child: Text(
                          strings.reportLandmarkSearchEmpty,
                          key: const Key('report-location-search-empty'),
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.35,
                            fontWeight: FontWeight.w500,
                            color: p.muted,
                          ),
                        ),
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (
                            var index = 0;
                            index < viewModel.results.length;
                            index++
                          ) ...[
                            if (index > 0)
                              Divider(
                                height: 0.75,
                                thickness: 0.75,
                                color: p.hairline,
                              ),
                            InkWell(
                              key: Key('report-location-result-$index'),
                              onTap: () => _selectResult(
                                viewModel,
                                viewModel.results[index],
                              ),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  10,
                                  12,
                                  10,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.place_outlined,
                                      size: 16,
                                      color: p.accent,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        viewModel.results[index].label,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          height: 1.3,
                                          fontWeight: FontWeight.w500,
                                          color: p.ink,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Shown when the map style cannot load, as when there is no internet. The
  /// citizen can still pin the phone's own spot and retry once back online.
  Widget _buildOfflineCard(
    BuildContext context,
    ReportWizardPalette p,
    String? coordinates,
  ) {
    final strings = context.l10n;
    return Container(
      key: const Key('report-location-offline'),
      decoration: BoxDecoration(
        color: p.surfaceSecondary,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.hairline, width: 0.75),
      ),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 64, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.wifi_off_rounded, size: 34, color: p.muted),
              const SizedBox(height: 8),
              Text(
                strings.reportLocationOffline,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: p.muted,
                ),
              ),
              if (coordinates != null) ...[
                const SizedBox(height: 8),
                Text(
                  coordinates,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: p.heading,
                  ),
                ),
              ],
              TextButton(
                key: const Key('report-location-retry'),
                onPressed: _retryMap,
                child: Text(strings.reportLocationRetry),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Used where no map can be drawn: the spot and its coordinates still show.
  Widget _buildStaticCard(
    BuildContext context,
    ReportWizardPalette p,
    String? coordinates,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: p.surfaceSecondary,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.hairline, width: 0.75),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 60, 20, 20),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.location_on_rounded, size: 40, color: p.accent),
              const SizedBox(height: 8),
              Text(
                coordinates ?? context.l10n.reportLocationPickerHelp,
                key: const Key('report-location-coordinates'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: coordinates == null ? p.muted : p.heading,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
