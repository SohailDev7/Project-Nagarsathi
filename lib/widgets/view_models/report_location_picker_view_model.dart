import 'package:material_ui/material_ui.dart';

import '../../services/location_service.dart';

/// Owns the landmark search and "use my location" work for the report location
/// picker. The map controller and camera movement stay in the view.
class ReportLocationPickerViewModel extends ChangeNotifier {
  ReportLocationPickerViewModel({
    this.locationService = const LocationService(),
  });

  final LocationService locationService;

  final searchController = TextEditingController();
  final searchFocus = FocusNode();

  bool _satellite = false;
  bool _locating = false;
  bool _searching = false;
  bool _searched = false;
  List<MapSearchResult> _results = const [];
  List<String> _nearbyLandmarks = const [];
  int _landmarkRequestId = 0;
  bool _disposed = false;

  bool get satellite => _satellite;
  bool get locating => _locating;
  bool get searching => _searching;
  bool get searched => _searched;
  List<MapSearchResult> get results => _results;
  List<String> get nearbyLandmarks => _nearbyLandmarks;

  bool get hasResults => _results.isNotEmpty;
  bool get showEmpty => _searched && !_searching && !_results.isNotEmpty;

  void toggleMapStyle() {
    _satellite = !_satellite;
    _notify();
  }

  Future<void> refreshLandmarks(double? latitude, double? longitude) async {
    if (latitude == null || longitude == null) {
      if (_nearbyLandmarks.isNotEmpty) {
        _nearbyLandmarks = const [];
        _notify();
      }
      return;
    }
    final requestId = ++_landmarkRequestId;
    final landmarks = await locationService.nearbyLandmarks(
      latitude,
      longitude,
      limit: 3,
    );
    if (_disposed || requestId != _landmarkRequestId) return;
    _nearbyLandmarks = landmarks.take(3).toList();
    _notify();
  }

  /// Returns the phone's current fix, or null when location is unavailable.
  Future<({double latitude, double longitude})?> useCurrentLocation() async {
    if (_locating) return null;
    _locating = true;
    _notify();
    final fix = await locationService.currentFix();
    if (_disposed) return null;
    _locating = false;
    _notify();
    return fix == null
        ? null
        : (latitude: fix.latitude, longitude: fix.longitude);
  }

  /// Looks the typed landmark up and offers the places it matches.
  Future<void> runSearch() async {
    final query = searchController.text.trim();
    if (query.isEmpty) {
      _results = const [];
      _searched = false;
      _notify();
      return;
    }

    _searching = true;
    _searched = false;
    _notify();
    final results = await locationService.search(query);
    if (_disposed) return;
    _searching = false;
    _searched = true;
    _results = results;
    _notify();
  }

  /// Jump target for a tapped result, with the search UI reset.
  MapSearchResult selectResult(MapSearchResult result) {
    searchController.text = result.label;
    searchFocus.unfocus();
    _results = const [];
    _searched = false;
    _notify();
    return result;
  }

  String? coordinatesFor(double? latitude, double? longitude) {
    if (latitude == null || longitude == null) return null;
    return '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    searchController.dispose();
    searchFocus.dispose();
    super.dispose();
  }
}
