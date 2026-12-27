import '../constants/wards_catalog.dart';

/// Why a ward office rejected a report.
///
/// [wire] is stored on the report document and sent to the citizen, so it must
/// never change. [label] is what the officer sees. [citizenMessage] is the
/// official wording the citizen receives.
enum TriageRejectionReason {
  duplicate(
    'duplicate',
    'Duplicate',
    'This report repeats one that is already open for this place.',
  ),
  outOfJurisdiction(
    'out_of_jurisdiction',
    'Out of Jurisdiction',
    'This place is outside the area this ward office can fix.',
  ),
  privateProperty(
    'private_property',
    'Private Property',
    'This place is private property, so the ward office cannot work on it.',
  ),
  inappropriate(
    'inappropriate',
    'Inappropriate',
    'This report breaks the community rules.',
  );

  const TriageRejectionReason(this.wire, this.label, this.citizenMessage);

  final String wire;
  final String label;
  final String citizenMessage;

  /// Reads a stored wire value, or null for a missing or unknown one.
  static TriageRejectionReason? tryFromWire(Object? value) {
    if (value is! String) return null;
    final key = value.trim().toLowerCase();
    for (final reason in values) {
      if (reason.wire == key) return reason;
    }
    return null;
  }
}

/// Destination wards for the reassign sheet.
///
/// Nearby wards come first, then the rest, so the officer sees the likely
/// destination without scrolling. The officer's own ward is left out.
List<({int ward, String label})> transferWardOptions({
  required int fromWard,
  required int wardCount,
}) {
  final wards = [
    for (var ward = 1; ward <= wardCount; ward++)
      if (ward != fromWard) ward,
  ];
  wards.sort((a, b) {
    final byDistance = (a - fromWard).abs().compareTo((b - fromWard).abs());
    return byDistance != 0 ? byDistance : a.compareTo(b);
  });
  return [
    for (final ward in wards)
      (
        ward: ward,
        label: WardsCatalog.byNumber(ward) == null
            ? 'Ward $ward'
            : 'Ward $ward — ${WardsCatalog.byNumber(ward)!.landmarks}',
      ),
  ];
}

/// The shortest transfer note the ward must write, in characters.
const int kMinTransferNoteLength = 10;
