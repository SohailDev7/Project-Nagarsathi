import 'package:flutter/foundation.dart';

import '../../models/citizen_location.dart';

/// A municipality the citizen can pick their ward inside.
class WardMunicipality {
  const WardMunicipality({
    required this.name,
    required this.code,
    required this.wardCount,
    required this.latitude,
    required this.longitude,
  });

  final String name;
  final String code;
  final int wardCount;
  final double latitude;
  final double longitude;
}

const wardMunicipalities = [
  WardMunicipality(
    name: 'Kathmandu Metropolitan City',
    code: 'KMC',
    wardCount: 32,
    latitude: 27.7172,
    longitude: 85.3240,
  ),
  WardMunicipality(
    name: 'Lalitpur Metropolitan City',
    code: 'LMC',
    wardCount: 29,
    latitude: 27.6667,
    longitude: 85.3167,
  ),
];

/// Owns the manual municipality/ward choice for the ward picker sheet.
class WardPickerViewModel extends ChangeNotifier {
  WardPickerViewModel({String? initialMunicipality, this.fix}) {
    final hint = initialMunicipality?.toLowerCase() ?? '';
    selectedMunicipality = wardMunicipalities.firstWhere(
      (option) => hint.contains(option.name.toLowerCase().split(' ').first),
      orElse: () => wardMunicipalities.first,
    );
  }

  final ({double latitude, double longitude})? fix;

  List<WardMunicipality> get municipalities => wardMunicipalities;
  late WardMunicipality selectedMunicipality;
  int? _ward;

  int? get ward => _ward;
  bool get canSave => _ward != null;

  void selectMunicipality(WardMunicipality option) {
    if (option.code == selectedMunicipality.code) return;
    selectedMunicipality = option;
    _ward = null;
    notifyListeners();
  }

  void selectWard(int ward) {
    if (_ward == ward) return;
    _ward = ward;
    notifyListeners();
  }

  /// The manual location to return, or null until a ward is picked.
  CitizenLocation? buildLocation() {
    final ward = _ward;
    if (ward == null) return null;
    final fix = this.fix;
    return CitizenLocation(
      latitude: fix?.latitude ?? selectedMunicipality.latitude,
      longitude: fix?.longitude ?? selectedMunicipality.longitude,
      municipality: selectedMunicipality.name,
      ward: ward,
      source: CitizenLocation.sourceManual,
    );
  }
}
