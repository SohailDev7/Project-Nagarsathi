import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geocoding/geocoding.dart';
import 'package:projectnagarsathi/services/location_service.dart';

void main() {
  group('LocationService address formatting & nearby buildings', () {
    test(
      'strips Plus Codes, postal codes, and Nepal; keeps Bagmati Province; shortens Kathmandu to KMC',
      () {
        const mark = Placemark(
          name: 'P88F+VHW',
          street: 'P88F+VHW, Kathmandu, Bagmati Province 44600, Nepal',
          subLocality: 'Narayanhiti',
          locality: 'Kathmandu',
          administrativeArea: 'Bagmati Province',
          postalCode: '44600',
          country: 'Nepal',
        );

        final label = LocationService.addressLabelFromPlacemark(mark);
        expect(label, 'Narayanhiti, KMC, Bagmati Province');
      },
    );

    test(
      'parseOverpassNearbyBuildings returns nearest 2 unique buildings sorted by distance',
      () {
        final payload = jsonEncode({
          'elements': [
            {
              'type': 'way',
              'center': {'lat': 27.71790, 'lon': 85.32490},
              'tags': {'name': 'Farther Mall', 'building': 'commercial'},
            },
            {
              'type': 'node',
              'lat': 27.71665,
              'lon': 85.32375,
              'tags': {'name': 'Bir Hospital', 'amenity': 'hospital'},
            },
            {
              'type': 'way',
              'center': {'lat': 27.71690, 'lon': 85.32410},
              'tags': {'name': 'Kuber Plaza', 'building': 'yes'},
            },
            {
              'type': 'node',
              'lat': 27.71666,
              'lon': 85.32376,
              'tags': {'name': 'P88F+VHW', 'building': 'yes'},
            },
          ],
        });

        final buildings = LocationService.parseOverpassNearbyBuildings(
          payload,
          latitude: 27.71659,
          longitude: 85.32368,
          limit: 2,
        );
        expect(buildings, ['Bir Hospital', 'Kuber Plaza']);
      },
    );

    test(
      'parseOverpassNearbyBuildings returns empty list when no named buildings exist',
      () {
        final payload = jsonEncode({'elements': []});
        final buildings = LocationService.parseOverpassNearbyBuildings(
          payload,
          latitude: 27.71659,
          longitude: 85.32368,
          limit: 2,
        );
        expect(buildings, isEmpty);
      },
    );
  });
}
