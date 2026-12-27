import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../model/official_info.dart';

/// Loads official ward and municipality information.
///
/// Order of precedence:
/// 1. Firestore overrides (`municipalities/{code}` and
///    `municipalities/{code}/wards/{n}`) applied over the bundled asset.
/// 2. Last effective JSON cached in SharedPreferences (offline fallback).
/// 3. The bundled `assets/data/official_info.json` asset.
class OfficialInfoService {
  OfficialInfoService({
    this.firestore,
    this.prefsLoader,
    this.enableCloud = true,
    AssetBundle? bundle,
  }) : _bundle = bundle ?? rootBundle;

  static final OfficialInfoService shared = OfficialInfoService();

  static const String assetPath = 'assets/data/official_info.json';
  static const String prefsKey = 'official_info_cache_v1';
  static const Duration _cloudTimeout = Duration(seconds: 8);

  final FirebaseFirestore? firestore;
  final Future<SharedPreferences> Function()? prefsLoader;
  final bool enableCloud;
  final AssetBundle _bundle;

  OfficialInfoData? _cached;

  /// Test hook: drops the in-memory copy so the next [load] reads again.
  void clearCache() => _cached = null;

  Future<OfficialInfoData> load({bool forceRefresh = false}) async {
    if (_cached != null && !forceRefresh) return _cached!;

    final base = await _loadBundled();
    if (enableCloud && _cloudAvailable()) {
      try {
        final merged = await _applyCloudOverrides(base);
        await _writeCache(merged);
        _cached = merged;
        return merged;
      } catch (_) {
        // Network, permission or Firebase errors fall through to the cache.
      }
    }

    final cached = await _readCache();
    final effective = cached ?? base;
    _cached = effective;
    return effective;
  }

  Future<MunicipalityOfficialInfo> loadMunicipality(String code) async {
    final data = await load();
    final info = data.municipality(code);
    if (info == null) {
      throw StateError('No official information for municipality $code');
    }
    return info;
  }

  Future<WardOfficialInfo> loadWard(String code, int wardNumber) async {
    final data = await load();
    final info = data.ward(code, wardNumber);
    if (info == null) {
      throw StateError('No official information for $code ward $wardNumber');
    }
    return info;
  }

  /// Writes a full municipality document and clears the in-memory cache.
  Future<void> saveMunicipality(MunicipalityOfficialInfo info) async {
    final db = _requireFirestore();
    final json = info.toJson();
    json.remove('code');
    await db
        .collection('municipalities')
        .doc(info.code)
        .set(json)
        .timeout(_cloudTimeout);
    _cached = null;
  }

  /// Writes a full ward document and clears the in-memory cache.
  Future<void> saveWard(WardOfficialInfo info) async {
    final db = _requireFirestore();
    final json = info.toJson();
    json.remove('municipalityCode');
    json.remove('wardNumber');
    await db
        .collection('municipalities')
        .doc(info.municipalityCode)
        .collection('wards')
        .doc('${info.wardNumber}')
        .set(json)
        .timeout(_cloudTimeout);
    _cached = null;
  }

  Future<OfficialInfoData> _loadBundled() async {
    final raw = await _bundle.loadString(assetPath);
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('Official info asset is not a JSON object');
    }
    return OfficialInfoData.fromJson(
      decoded.map((key, value) => MapEntry(key.toString(), value)),
    );
  }

  bool _cloudAvailable() {
    if (firestore != null) return true;
    try {
      return Firebase.apps.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  FirebaseFirestore _requireFirestore() {
    final db = firestore ?? (Firebase.apps.isNotEmpty ? FirebaseFirestore.instance : null);
    if (db == null) {
      throw StateError('Cloud Firestore is not available');
    }
    return db;
  }

  Future<OfficialInfoData> _applyCloudOverrides(OfficialInfoData base) async {
    final db = _requireFirestore();
    final municipalities = Map<String, MunicipalityOfficialInfo>.from(
      base.municipalities,
    );
    final wards = <String, Map<int, WardOfficialInfo>>{
      for (final entry in base.wards.entries)
        entry.key: Map<int, WardOfficialInfo>.from(entry.value),
    };

    final municipalitySnapshot = await db
        .collection('municipalities')
        .get()
        .timeout(_cloudTimeout);

    for (final doc in municipalitySnapshot.docs) {
      final code = doc.id;
      final data = Map<String, dynamic>.from(doc.data());
      data['code'] = code;
      municipalities[code] = MunicipalityOfficialInfo.fromJson(
        data,
        fallbackCode: code,
      );

      final wardSnapshot = await db
          .collection('municipalities')
          .doc(code)
          .collection('wards')
          .get()
          .timeout(_cloudTimeout);
      if (wardSnapshot.docs.isEmpty) continue;
      final wardMap = wards.putIfAbsent(code, () => <int, WardOfficialInfo>{});
      for (final wardDoc in wardSnapshot.docs) {
        final number = int.tryParse(wardDoc.id);
        if (number == null) continue;
        final wardData = Map<String, dynamic>.from(wardDoc.data());
        wardData['municipalityCode'] = code;
        wardData['wardNumber'] = number;
        wardMap[number] = WardOfficialInfo.fromJson(
          wardData,
          fallbackCode: code,
          fallbackWard: number,
        );
      }
    }

    return base.copyWith(municipalities: municipalities, wards: wards);
  }

  Future<SharedPreferences?> _prefs() async {
    try {
      return await (prefsLoader?.call() ?? SharedPreferences.getInstance());
    } catch (_) {
      return null;
    }
  }

  Future<OfficialInfoData?> _readCache() async {
    try {
      final prefs = await _prefs();
      final raw = prefs?.getString(prefsKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return OfficialInfoData.fromJson(
        decoded.map((key, value) => MapEntry(key.toString(), value)),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(OfficialInfoData data) async {
    try {
      final prefs = await _prefs();
      await prefs?.setString(prefsKey, jsonEncode(data.toJson()));
    } catch (_) {
      // Cache failures never block the loaded data.
    }
  }
}
