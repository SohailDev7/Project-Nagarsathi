import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/repo/location_service.dart';
import 'package:projectnagarsathi/constants/app_theme.dart';
import 'package:projectnagarsathi/constants/map_styles.dart';
import 'package:projectnagarsathi/widgets/ns_report_location_picker.dart';

class _FakeLocationService extends LocationService {
  _FakeLocationService(this.landmarks);

  final List<String> landmarks;
  int calls = 0;

  @override
  Future<List<String>> nearbyLandmarks(
    double latitude,
    double longitude, {
    int limit = 3,
  }) async {
    calls++;
    return landmarks.take(limit).toList();
  }
}

void main() {
  test('MapStyles.satellite is valid MapLibre raster JSON', () {
    final decoded = jsonDecode(MapStyles.satellite) as Map<String, dynamic>;
    expect(decoded['version'], 8);
    final sources = decoded['sources'] as Map<String, dynamic>;
    expect(sources.containsKey('esri-satellite'), isTrue);
    final layers = decoded['layers'] as List<dynamic>;
    expect(layers.isNotEmpty, isTrue);
  });

  testWidgets('toggles vector/satellite mode and displays 3 nearby landmarks', (
    tester,
  ) async {
    final fakeLocation = _FakeLocationService([
      'Durbar Marg',
      'Narayanhiti Palace Museum',
      'Kantipath',
      'Extra Fourth Item',
    ]);
    String? selectedLandmark;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: NsReportLocationPicker(
              height: 240,
              latitude: 27.7172,
              longitude: 85.3240,
              locationService: fakeLocation,
              onChanged: (_) {},
              onPlaceSelected: (place) => selectedLandmark = place,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(fakeLocation.calls, 1);

    // Displays up to 3 closest landmarks beneath the map.
    expect(find.byKey(const Key('nearby-landmark-0')), findsOneWidget);
    expect(find.byKey(const Key('nearby-landmark-1')), findsOneWidget);
    expect(find.byKey(const Key('nearby-landmark-2')), findsOneWidget);
    expect(find.byKey(const Key('nearby-landmark-3')), findsNothing);
    expect(find.text('Durbar Marg'), findsOneWidget);
    expect(find.text('Narayanhiti Palace Museum'), findsOneWidget);
    expect(find.text('Kantipath'), findsOneWidget);
    expect(find.text('Extra Fourth Item'), findsNothing);

    // Tapping a landmark forwards it to onPlaceSelected.
    await tester.tap(find.byKey(const Key('nearby-landmark-1')));
    await tester.pump();
    expect(selectedLandmark, 'Narayanhiti Palace Museum');

    // Layer toggle switches between Satellite and Vector labels.
    final toggleFinder = find.byKey(const Key('map-layer-toggle'));
    expect(toggleFinder, findsOneWidget);
    expect(find.text('Satellite'), findsOneWidget);

    await tester.tap(toggleFinder);
    await tester.pump();
    expect(find.text('Vector'), findsOneWidget);

    await tester.tap(toggleFinder);
    await tester.pump();
    expect(find.text('Satellite'), findsOneWidget);
  });
}
