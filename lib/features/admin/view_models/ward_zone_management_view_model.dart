import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import '../../../l10n/app_locale.dart';
import '../../../l10n/app_strings.dart';
import '../../../models/municipality.dart';
import '../../../models/ward_zone.dart';
import '../../../services/ward_zone_service.dart';
import '../../../utils/boundary_parser.dart';

/// Super-admin ward-boundary state: the active set, the uploaded draft and its
/// validation report.
class WardZoneManagementViewModel extends ChangeNotifier {
  WardZoneManagementViewModel({
    WardZoneService? service,
    Municipality initialMunicipality = Municipality.kmc,
  }) : _service = service ?? WardZoneService.instance,
       _municipality = initialMunicipality;

  final WardZoneService _service;
  Municipality _municipality;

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
  AppStrings? _strings;
  bool _disposed = false;

  Municipality get municipality => _municipality;
  List<WardZone> get activeZones => _activeZones;
  int get version => _version;
  bool get loading => _loading;
  List<WardZone>? get parsedZones => _parsedZones;
  String get fileName => _fileName;
  BoundaryValidation? get validation => _validation;
  int? get selectedWard => _selectedWard;
  bool get busy => _busy;
  String? get message => _message;
  bool get messageIsError => _messageIsError;

  List<WardZone> get previewZones => _parsedZones ?? _activeZones;

  AppStrings get _l10n => _strings ?? AppStrings.forLocale(AppLocale.en);

  void start(AppStrings strings) {
    _strings = strings;
    load();
  }

  Future<void> load() async {
    _loading = true;
    _notify();
    try {
      final results = await Future.wait<Object>([
        _service.loadAll(_municipality),
        _service.currentVersion(_municipality),
      ]);
      _activeZones = [
        for (final zone in results[0] as List<WardZone>)
          if (zone.active) zone,
      ];
      _version = results[1] as int;
    } catch (_) {
      // Offline: keep whatever is already on screen.
    } finally {
      _loading = false;
      _notify();
    }
  }

  Future<void> switchMunicipality(int index) async {
    if (index == Municipality.values.indexOf(_municipality)) return;
    _municipality = Municipality.values[index];
    _activeZones = const [];
    _parsedZones = null;
    _validation = null;
    _selectedWard = null;
    _fileName = '';
    _message = null;
    _loading = true;
    _notify();
    await load();
  }

  void showMessage(String message, {bool isError = false}) {
    _message = message;
    _messageIsError = isError;
    _notify();
  }

  Future<void> pickFile() async {
    final strings = _l10n;
    _message = null;
    _messageIsError = false;
    _notify();

    PlatformFile? file;
    try {
      file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['geojson', 'json', 'kml'],
      );
    } catch (_) {
      showMessage(strings.wardZoneFileError, isError: true);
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
        showMessage(strings.wardZoneFileError, isError: true);
        return;
      }
      bytes = await File(path).readAsBytes();
    }
    if (bytes.isEmpty) {
      showMessage(strings.wardZoneFileError, isError: true);
      return;
    }

    final parsed = BoundaryParser.parse(
      utf8.decode(bytes, allowMalformed: true),
      fileName: picked.name,
      municipality: _municipality,
    );
    if (!parsed.isUsable) {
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
      _notify();
      return;
    }

    _parsedZones = parsed.zones;
    _fileName = picked.name;
    _selectedWard = null;
    _validation = null;
    _busy = true;
    _notify();

    final validation = await _service.validate(
      municipality: _municipality,
      zones: parsed.zones,
    );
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
    _notify();
  }

  Future<void> activate() async {
    final zones = _parsedZones;
    final validation = _validation;
    if (zones == null || validation == null) return;
    final strings = _l10n;
    _busy = true;
    _notify();
    try {
      final version = await _service.activate(
        municipality: _municipality,
        zones: zones,
        sourceFileName: _fileName,
        validation: validation,
      );
      _version = version;
      _parsedZones = null;
      _selectedWard = null;
      _fileName = '';
      _validation = null;
      _message = strings.wardZoneActivated(version);
      _messageIsError = false;
      _notify();
      await load();
    } on WardZoneException catch (error) {
      showMessage(error.message, isError: true);
    } catch (_) {
      showMessage(strings.wardZoneValidationFailed, isError: true);
    } finally {
      _busy = false;
      _notify();
    }
  }

  Future<void> clearActive() async {
    final strings = _l10n;
    _busy = true;
    _notify();
    try {
      await _service.clear(_municipality);
      _activeZones = const [];
      _selectedWard = null;
      _message = strings.wardZoneCleared;
      _messageIsError = false;
      _notify();
      await load();
    } catch (_) {
      showMessage(strings.wardZoneValidationFailed, isError: true);
    } finally {
      _busy = false;
      _notify();
    }
  }

  void selectWard(int? ward, {bool toggle = false}) {
    _selectedWard = (toggle && _selectedWard == ward) ? null : ward;
    _notify();
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
