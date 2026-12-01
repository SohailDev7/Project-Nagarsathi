import 'package:maplibre/maplibre.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../services/location_service.dart';
import '../theme/app_theme.dart';
import '../utils/map_styles.dart';
import '../utils/map_support.dart';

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
class NsReportLocationPicker extends StatefulWidget {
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
  State<NsReportLocationPicker> createState() => _NsReportLocationPickerState();
}

class _NsReportLocationPickerState extends State<NsReportLocationPicker> {
  /// Kathmandu, shown until the citizen pins a spot of their own.
  static const _fallback = Geographic(lon: 85.3240, lat: 27.7172);
  static const _zoom = 16.5;
  static const _coordinateTolerance = 1e-7;

  final _search = TextEditingController();
  final _searchFocus = FocusNode();

  MapController? _controller;
  bool _styleLoaded = false;
  bool _locating = false;
  bool _searching = false;
  bool _searched = false;
  List<MapSearchResult> _results = const [];

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(NsReportLocationPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.latitude != widget.latitude ||
        oldWidget.longitude != widget.longitude) {
      _syncCamera();
    }
  }

  void _onMapCreated(MapController controller) {
    _controller = controller;
  }

  void _onStyleLoaded(StyleController style) {
    if (!_styleLoaded && mounted) {
      setState(() => _styleLoaded = true);
    }
    _syncCamera();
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

  Future<void> _useCurrentLocation() async {
    if (_locating) return;
    setState(() => _locating = true);
    final fix = await widget.locationService.currentFix();
    if (!mounted) return;
    setState(() => _locating = false);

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
    widget.onChanged((latitude: fix.latitude, longitude: fix.longitude));
  }

  /// Looks the typed landmark up and offers the places it matches.
  Future<void> _runSearch() async {
    final query = _search.text.trim();
    if (query.isEmpty) {
      setState(() {
        _results = const [];
        _searched = false;
      });
      return;
    }
    setState(() {
      _searching = true;
      _searched = false;
    });
    final results = await widget.locationService.search(query);
    if (!mounted) return;
    setState(() {
      _searching = false;
      _searched = true;
      _results = results;
    });
  }

  /// Jumps the map to the chosen place and keeps its name for the report.
  void _selectResult(MapSearchResult result) {
    _search.text = result.label;
    _searchFocus.unfocus();
    setState(() {
      _results = const [];
      _searched = false;
    });
    _controller?.moveCamera(
      CameraUpdate.position(
        center: Geographic(lat: result.latitude, lon: result.longitude),
        zoom: _zoom,
      ),
    );
    widget.onChanged((
      latitude: result.latitude,
      longitude: result.longitude,
    ));
    widget.onPlaceSelected?.call(result.label);
  }

  String? get _coordinates {
    final lat = widget.latitude;
    final lon = widget.longitude;
    if (lat == null || lon == null) return null;
    return '${lat.toStringAsFixed(5)}, ${lon.toStringAsFixed(5)}';
  }

  @override
  Widget build(BuildContext context) {
    final card = Stack(
      children: [
        Positioned.fill(
          child: mapRenderingSupported
              ? _buildMap(context)
              : _buildStaticCard(context),
        ),
        if (mapRenderingSupported) ...[
          // The pin sits fixed; the map slides underneath it.
          Positioned.fill(
            child: IgnorePointer(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 24),
                  // A hair narrower than the stock glyph, keeping height and colour.
                  child: Transform.scale(
                    scaleX: 0.95,
                    child: const Icon(
                      Icons.location_on_rounded,
                      size: 46,
                      color: AppColors.primaryDark,
                      shadows: [
                        Shadow(
                          color: Colors.black38,
                          blurRadius: 8,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (_coordinates != null)
            Positioned(
              left: 10,
              bottom: 10,
              child: _buildCoordinatesChip(context, _coordinates!),
            ),
          Positioned(
            right: 10,
            top: 58,
            child: _buildLocateButton(context),
          ),
        ],
        _buildSearch(context),
      ],
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: widget.height == null
          ? card
          : SizedBox(height: widget.height, child: card),
    );
  }

  Widget _buildMap(BuildContext context) {
    final center = widget.latitude != null && widget.longitude != null
        ? Geographic(lat: widget.latitude!, lon: widget.longitude!)
        : _fallback;

    return MapLibreMap(
      options: MapOptions(
        style: MapStyle.url(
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

  Widget _buildCoordinatesChip(BuildContext context, String coordinates) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: (isDark ? tokens.surface : Colors.white).withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tokens.border, width: 1),
      ),
      child: Text(
        coordinates,
        key: const Key('report-location-coordinates'),
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: tokens.heading,
        ),
      ),
    );
  }

  Widget _buildLocateButton(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: (isDark ? tokens.surface : Colors.white).withValues(alpha: 0.94),
      elevation: 2,
      shadowColor: Colors.black26,
      shape: const CircleBorder(),
      child: InkWell(
        key: const Key('report-location-use-current'),
        customBorder: const CircleBorder(),
        onTap: _locating ? null : _useCurrentLocation,
        child: Padding(
          padding: const EdgeInsets.all(9),
          child: _locating
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: scheme.primary,
                  ),
                )
              : Icon(
                  Icons.my_location_rounded,
                  size: 19,
                  color: scheme.primary,
                ),
        ),
      ),
    );
  }

  /// The one field above the map: type a landmark, pick a match, and the pin
  /// moves there.
  Widget _buildSearch(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? tokens.surface : Colors.white;
    final hasResults = _results.isNotEmpty;
    final showEmpty = _searched && !_searching && !hasResults;

    return Positioned(
      left: 10,
      right: 10,
      top: 10,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: surface.withValues(alpha: 0.98),
            elevation: 3,
            shadowColor: Colors.black26,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: TextField(
                key: const Key('report-location-search'),
                controller: _search,
                focusNode: _searchFocus,
                textInputAction: TextInputAction.search,
                textCapitalization: TextCapitalization.words,
                onSubmitted: (_) => _runSearch(),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: tokens.ink,
                ),
                decoration: InputDecoration(
                  hintText: strings.reportLandmarkSearchHint,
                  hintStyle: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.muted,
                  ),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: scheme.primary,
                  ),
                  suffixIcon: _searching
                      ? Padding(
                          padding: const EdgeInsets.all(14),
                          child: SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: scheme.primary,
                            ),
                          ),
                        )
                      : IconButton(
                          key: const Key('report-location-search-go'),
                          tooltip: strings.reportLandmarkSearchHint,
                          onPressed: _runSearch,
                          icon: Icon(
                            Icons.arrow_forward_rounded,
                            size: 18,
                            color: scheme.primary,
                          ),
                        ),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
          ),
          if (hasResults || showEmpty) ...[
            const SizedBox(height: 6),
            Material(
              color: surface,
              elevation: 3,
              shadowColor: Colors.black26,
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: showEmpty
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                        child: Text(
                          strings.reportLandmarkSearchEmpty,
                          key: const Key('report-location-search-empty'),
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.35,
                            fontWeight: FontWeight.w600,
                            color: tokens.muted,
                          ),
                        ),
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var index = 0; index < _results.length; index++)
                            InkWell(
                              key: Key('report-location-result-$index'),
                              onTap: () => _selectResult(_results[index]),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  8,
                                  12,
                                  8,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.place_rounded,
                                      size: 16,
                                      color: scheme.primary,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        _results[index].label,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          height: 1.3,
                                          fontWeight: FontWeight.w700,
                                          color: tokens.ink,
                                        ),
                                      ),
                                    ),
                                  ],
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
    );
  }

  /// Used where no map can be drawn: the spot and its coordinates still show.
  Widget _buildStaticCard(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final coordinates = _coordinates;

    return Container(
      decoration: BoxDecoration(
        color: tokens.surfaceSoft,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.border, width: 1.2),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 60, 20, 20),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.location_on_rounded,
                size: 40,
                color: scheme.primary,
              ),
              const SizedBox(height: 8),
              Text(
                coordinates ?? context.l10n.reportLocationPickerHelp,
                key: const Key('report-location-coordinates'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  fontWeight: FontWeight.w700,
                  color: coordinates == null ? tokens.muted : tokens.heading,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
