import 'dart:async';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../model/municipality.dart';
import '../model/ward_zone.dart';
import '../constants/geo_polygon.dart';

/// One problem found while validating an uploaded boundary set.
class BoundaryIssue {
  const BoundaryIssue(this.message, {this.blocking = true, this.ward});

  final String message;

  /// Blocking issues prevent activation; warnings are informational.
  final bool blocking;

  final int? ward;
}

/// Result of validating a parsed boundary set before activation.
class BoundaryValidation {
  const BoundaryValidation({
    required this.municipality,
    required this.zoneCount,
    this.issues = const [],
  });

  final Municipality municipality;
  final int zoneCount;
  final List<BoundaryIssue> issues;

  List<BoundaryIssue> get blockers =>
      issues.where((issue) => issue.blocking).toList(growable: false);

  List<BoundaryIssue> get warnings =>
      issues.where((issue) => !issue.blocking).toList(growable: false);

  bool get canActivate => blockers.isEmpty && zoneCount > 0;

  int get coveredWards => zoneCount;
}

/// Thrown when a ward-zone operation cannot be completed.
class WardZoneException implements Exception {
  const WardZoneException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Stores municipal ward boundaries and validates them before activation.
///
/// One Firestore document per ward (`ward_zones/KMC_12`) keeps every boundary
/// well under the document size limit, and `config/wardZones` records the
/// activated revision per municipality so clients can tell when boundaries
/// changed.
class WardZoneService {
  WardZoneService({FirebaseFirestore? firestore})
    : _firestoreOverride = firestore;

  static const zonesCollection = 'ward_zones';
  static const manifestDocPath = 'config/wardZones';

  static final WardZoneService instance = WardZoneService();

  final FirebaseFirestore? _firestoreOverride;

  final Map<String, List<WardZone>> _cache = {};
  final Map<String, DateTime> _cacheAt = {};
  static const _cacheTtl = Duration(minutes: 2);

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _zones =>
      _firestore.collection(zonesCollection);

  DocumentReference<Map<String, dynamic>> get _manifest =>
      _firestore.doc(manifestDocPath);

  /// Ward zones currently active for [municipality], newest ward first.
  Future<List<WardZone>> loadActive(Municipality municipality) async {
    final cachedAt = _cacheAt[municipality.code];
    final cached = _cache[municipality.code];
    if (cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < _cacheTtl) {
      return cached;
    }
    try {
      final snapshot = await _zones
          .where('municipality', isEqualTo: municipality.code)
          .get();
      final zones = <WardZone>[
        for (final doc in snapshot.docs)
          if (WardZone.fromJson(doc.id, doc.data()) case final zone?)
            if (zone.active) zone,
      ]..sort((a, b) => a.ward.compareTo(b.ward));
      _cache[municipality.code] = zones;
      _cacheAt[municipality.code] = DateTime.now();
      return zones;
    } catch (_) {
      return cached ?? const [];
    }
  }

  /// Every stored zone (active or not) for the admin console.
  Future<List<WardZone>> loadAll(Municipality municipality) async {
    final snapshot = await _zones
        .where('municipality', isEqualTo: municipality.code)
        .get();
    final zones = <WardZone>[
      for (final doc in snapshot.docs)
        ?WardZone.fromJson(doc.id, doc.data()),
    ]..sort((a, b) => a.ward.compareTo(b.ward));
    return zones;
  }

  Stream<List<WardZone>> watchActive(Municipality municipality) {
    return _zones
        .where('municipality', isEqualTo: municipality.code)
        .snapshots()
        .map((snapshot) {
          final zones = <WardZone>[
            for (final doc in snapshot.docs)
              if (WardZone.fromJson(doc.id, doc.data()) case final zone?)
                if (zone.active) zone,
          ]..sort((a, b) => a.ward.compareTo(b.ward));
          _cache[municipality.code] = zones;
          _cacheAt[municipality.code] = DateTime.now();
          return zones;
        });
  }

  /// Newest version number recorded for [municipality]; 0 when unset.
  Future<int> currentVersion(Municipality municipality) async {
    try {
      final snapshot = await _manifest.get();
      final entry = snapshot.data()?[municipality.code];
      if (entry is Map) {
        final version = entry['version'];
        if (version is num) return version.toInt();
      }
    } catch (_) {}
    return 0;
  }

  /// Which active ward contains the point, or null when it is outside the
  /// municipality (or no boundaries have been activated yet).
  Future<WardZone?> resolve({
    required double latitude,
    required double longitude,
    Municipality? municipality,
  }) async {
    final candidates = municipality == null
        ? Municipality.values
        : [municipality];
    for (final candidate in candidates) {
      final zones = await loadActive(candidate);
      for (final zone in zones) {
        if (zone.contains(latitude, longitude)) return zone;
      }
    }
    return null;
  }

  /// Validates a parsed set before it is allowed to replace live boundaries.
  Future<BoundaryValidation> validate({
    required Municipality municipality,
    required List<WardZone> zones,
    bool checkGaps = true,
  }) async {
    final issues = <BoundaryIssue>[];
    if (zones.isEmpty) {
      return BoundaryValidation(
        municipality: municipality,
        zoneCount: 0,
        issues: const [
          BoundaryIssue('The file has no ward polygons to activate.'),
        ],
      );
    }

    final seen = <int>{};
    for (final zone in zones) {
      if (zone.municipality != municipality) {
        issues.add(
          BoundaryIssue(
            'Ward ${zone.ward} belongs to ${zone.municipality.code}, not '
            '${municipality.code}.',
            ward: zone.ward,
          ),
        );
      }
      if (!seen.add(zone.ward)) {
        issues.add(
          BoundaryIssue(
            'Ward ${zone.ward} appears more than once in the file.',
            ward: zone.ward,
          ),
        );
      }
      if (zone.polygons.isEmpty) {
        issues.add(
          BoundaryIssue(
            'Ward ${zone.ward} has no polygon geometry.',
            ward: zone.ward,
          ),
        );
        continue;
      }
      var ringIndex = 0;
      for (final polygon in zone.polygons) {
        if (polygon.isEmpty) continue;
        for (final ring in polygon) {
          ringIndex++;
          if (ring.length < 4) {
            issues.add(
              BoundaryIssue(
                'Ward ${zone.ward} ring $ringIndex has fewer than 4 points.',
                ward: zone.ward,
              ),
            );
            continue;
          }
          if (!ringIsClosed(ring)) {
            issues.add(
              BoundaryIssue(
                'Ward ${zone.ward} ring $ringIndex is not closed.',
                ward: zone.ward,
              ),
            );
          }
          if (ringAreaSqKm(ring) < 0.000001) {
            issues.add(
              BoundaryIssue(
                'Ward ${zone.ward} ring $ringIndex has zero area.',
                ward: zone.ward,
              ),
            );
          }
          if (ringSelfIntersects(ring)) {
            issues.add(
              BoundaryIssue(
                'Ward ${zone.ward} ring $ringIndex crosses itself. '
                'Fix the boundary before activation.',
                ward: zone.ward,
              ),
            );
          }
        }
      }
      if (!municipality.hasWard(zone.ward)) {
        issues.add(
          BoundaryIssue(
            'Ward ${zone.ward} is outside ${municipality.code} '
            '(1-${municipality.wardCount}).',
            ward: zone.ward,
          ),
        );
      }
    }

    // Overlaps: compare every pair once, cheapest test after the bbox check.
    for (var i = 0; i < zones.length; i++) {
      for (var j = i + 1; j < zones.length; j++) {
        final a = zones[i];
        final b = zones[j];
        if (a.polygons.isEmpty || b.polygons.isEmpty) continue;
        var overlaps = false;
        for (final polygonA in a.polygons) {
          for (final polygonB in b.polygons) {
            if (polygonsOverlap(polygonA, polygonB)) {
              overlaps = true;
              break;
            }
          }
          if (overlaps) break;
        }
        if (overlaps) {
          issues.add(
            BoundaryIssue(
              'Ward ${a.ward} and ward ${b.ward} overlap.',
              ward: a.ward,
            ),
          );
        }
      }
    }

    final missing = [
      for (var ward = 1; ward <= municipality.wardCount; ward++)
        if (!seen.contains(ward)) ward,
    ];
    if (missing.isNotEmpty) {
      issues.add(
        BoundaryIssue(
          '${missing.length} ward(s) not in this file: '
          '${_summarizeWards(missing)}. They keep their current boundaries.',
          blocking: false,
        ),
      );
    }

    if (checkGaps) {
      final gaps = findCoverageGaps([
        for (final zone in zones) ...zone.polygons,
      ]);
      if (gaps.isNotEmpty) {
        final sample = gaps.take(3).map((gap) => gap.label).join(' · ');
        issues.add(
          BoundaryIssue(
            '${gaps.length == 1 ? 'A gap' : '${gaps.length} gaps'} found '
            'between ward boundaries near $sample.',
            blocking: false,
          ),
        );
      }
    }

    return BoundaryValidation(
      municipality: municipality,
      zoneCount: zones.length,
      issues: issues,
    );
  }

  /// Replaces the live boundaries for [municipality] with [zones].
  ///
  /// The previous revision stays in place until this commit succeeds.
  Future<int> activate({
    required Municipality municipality,
    required List<WardZone> zones,
    String sourceFileName = '',
    BoundaryValidation? validation,
  }) async {
    if (zones.isEmpty) {
      throw const WardZoneException('There are no zones to activate.');
    }
    final result =
        validation ?? await validate(municipality: municipality, zones: zones);
    if (!result.canActivate) {
      throw WardZoneException(
        result.blockers.isEmpty
            ? 'Fix the boundary problems before activating.'
            : result.blockers.first.message,
      );
    }

    await _requireSuperAdmin();
    final version = await currentVersion(municipality) + 1;
    final now = DateTime.now();
    final userId = _uid();

    try {
      final existing = await _zones
          .where('municipality', isEqualTo: municipality.code)
          .get();
      final keptIds = {for (final zone in zones) zone.docId};
      final batch = _firestore.batch();
      for (final doc in existing.docs) {
        if (!keptIds.contains(doc.id)) batch.delete(doc.reference);
      }
      for (final zone in zones) {
        batch.set(
          _zones.doc(zone.docId),
          zone
              .copyWith(
                active: true,
                version: version,
                updatedAt: now,
                name: zone.name.trim().isEmpty
                    ? municipality.wardLabel(zone.ward)
                    : zone.name,
              )
              .toJson(),
        );
      }
      batch.set(_manifest, {
        municipality.code: {
          'version': version,
          'count': zones.length,
          'sourceFile': sourceFileName,
          'updatedAt': FieldValue.serverTimestamp(),
          'updatedBy': ?userId,
        },
      }, SetOptions(merge: true));
      await batch.commit();
    } on FirebaseException catch (error) {
      throw WardZoneException(
        error.message?.trim().isNotEmpty == true
            ? error.message!.trim()
            : 'Could not activate the ward boundaries.',
      );
    } catch (_) {
      throw const WardZoneException(
        'Could not activate the ward boundaries. Check your connection.',
      );
    }

    _cache.remove(municipality.code);
    _cacheAt.remove(municipality.code);
    return version;
  }

  /// Takes every boundary for [municipality] offline without deleting it.
  Future<void> clear(Municipality municipality) async {
    await _requireSuperAdmin();
    final snapshot = await _zones
        .where('municipality', isEqualTo: municipality.code)
        .get();
    if (snapshot.docs.isEmpty) return;
    final batch = _firestore.batch();
    for (final doc in snapshot.docs) {
      batch.update(doc.reference, {
        'active': false,
        'updatedAt': Timestamp.fromDate(DateTime.now()),
      });
    }
    batch.set(_manifest, {
      municipality.code: {
        'version': await currentVersion(municipality) + 1,
        'count': 0,
        'updatedAt': FieldValue.serverTimestamp(),
      },
    }, SetOptions(merge: true));
    await batch.commit();
    _cache.remove(municipality.code);
    _cacheAt.remove(municipality.code);
  }

  Future<void> _requireSuperAdmin() async {
    try {
      if (FirebaseAuth.instance.currentUser == null) {
        throw const WardZoneException(
          'Sign in as a super admin to change ward boundaries.',
        );
      }
    } on WardZoneException {
      rethrow;
    } catch (_) {
      // Firebase Auth is unavailable (widget tests): let the rules decide.
    }
  }

  String? _uid() {
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  static String _summarizeWards(List<int> wards) {
    if (wards.length <= 8) return wards.join(', ');
    return '${wards.take(8).join(', ')}… (+${math.max(0, wards.length - 8)})';
  }

  /// Clears the in-memory boundary cache (used after an activation).
  void invalidate([Municipality? municipality]) {
    if (municipality == null) {
      _cache.clear();
      _cacheAt.clear();
    } else {
      _cache.remove(municipality.code);
      _cacheAt.remove(municipality.code);
    }
  }
}
