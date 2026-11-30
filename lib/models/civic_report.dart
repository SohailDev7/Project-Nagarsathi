import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';

/// Issue categories a citizen can file a report under.
///
/// Each category knows the ward [desk] that owns it, so routing is a property
/// of the category instead of a client-side lookup table.
enum ReportCategory {
  pothole('pothole', 'roads', Icons.construction_rounded),
  waste('waste', 'sanitation', Icons.delete_outline_rounded),
  streetlight('streetlight', 'electricity', Icons.lightbulb_outline_rounded),
  water('water', 'water', Icons.water_drop_outlined),
  sewer('sewer', 'drainage', Icons.plumbing_rounded),
  tree('tree', 'parks', Icons.park_outlined),
  other('other', 'general', Icons.report_problem_outlined);

  const ReportCategory(this.key, this.desk, this.icon);

  /// Stable identifier written to the report document.
  final String key;

  /// Ward desk the report is routed to.
  final String desk;

  final IconData icon;

  String label(AppStrings strings) => switch (this) {
    ReportCategory.pothole => strings.categoryPothole,
    ReportCategory.waste => strings.categoryWaste,
    ReportCategory.streetlight => strings.categoryStreetlight,
    ReportCategory.water => strings.categoryWater,
    ReportCategory.sewer => strings.categorySewer,
    ReportCategory.tree => strings.categoryTree,
    ReportCategory.other => strings.reportCategoryOther,
  };

  static ReportCategory? fromKey(Object? value) {
    for (final category in values) {
      if (category.key == value) return category;
    }
    return null;
  }
}

/// How a report's location was established.
abstract final class ReportLocationSource {
  /// The device reported where the citizen was standing.
  static const gps = 'gps';

  /// The citizen dragged the map and dropped a pin.
  static const pin = 'pin';
}

/// Everything the wizard has collected so far.
///
/// The draft is persisted on the device after every change, so closing the app
/// (or losing the connection) mid-way never throws the filing away.
class ReportDraft {
  const ReportDraft({
    this.category,
    this.description = '',
    this.photoBytes,
    this.photoName,
    this.ward,
    this.municipality,
    this.latitude,
    this.longitude,
    this.locationLabel,
    this.locationSource,
    this.step = 0,
  });

  /// Shortest description the wizard accepts.
  static const minDescriptionLength = 15;

  /// Matches the counter on the details field.
  static const maxDescriptionLength = 500;

  final ReportCategory? category;
  final String description;
  final Uint8List? photoBytes;
  final String? photoName;
  final int? ward;
  final String? municipality;
  final double? latitude;
  final double? longitude;

  /// Address of the spot picked on the map, when the geocoder found one.
  final String? locationLabel;

  /// [ReportLocationSource.gps] or [ReportLocationSource.pin].
  final String? locationSource;

  /// Step the citizen was on, so a reopened draft resumes where it stopped.
  final int step;

  bool get hasPhoto => photoBytes != null && photoBytes!.isNotEmpty;

  bool get hasDescription =>
      description.trim().length >= minDescriptionLength;

  bool get canSubmit => category != null && hasPhoto && hasDescription;

  bool get isEmpty =>
      category == null && description.trim().isEmpty && !hasPhoto;

  /// First step that still needs work; 2 when everything is ready to send.
  int get resumeStep {
    if (category == null) return 0;
    if (!hasPhoto || !hasDescription) return 1;
    return 2;
  }

  ReportDraft copyWith({
    ReportCategory? category,
    String? description,
    Uint8List? photoBytes,
    String? photoName,
    int? ward,
    String? municipality,
    double? latitude,
    double? longitude,
    String? locationLabel,
    String? locationSource,
    int? step,
    bool clearPhoto = false,
  }) {
    return ReportDraft(
      category: category ?? this.category,
      description: description ?? this.description,
      photoBytes: clearPhoto ? null : (photoBytes ?? this.photoBytes),
      photoName: clearPhoto ? null : (photoName ?? this.photoName),
      ward: ward ?? this.ward,
      municipality: municipality ?? this.municipality,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      locationLabel: locationLabel ?? this.locationLabel,
      locationSource: locationSource ?? this.locationSource,
      step: step ?? this.step,
    );
  }

  Map<String, Object?> toJson() => {
    'category': category?.key,
    'description': description,
    'photo': photoBytes == null ? null : base64Encode(photoBytes!),
    'photoName': photoName,
    'ward': ward,
    'municipality': municipality,
    'latitude': latitude,
    'longitude': longitude,
    'locationLabel': locationLabel,
    'locationSource': locationSource,
    'step': step,
  };

  static ReportDraft? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final step = raw['step'];
    return ReportDraft(
      category: ReportCategory.fromKey(raw['category']),
      description: raw['description'] is String ? raw['description'] as String : '',
      photoBytes: decodePhoto(raw['photo']),
      photoName: raw['photoName'] is String ? raw['photoName'] as String : null,
      ward: raw['ward'] is num ? (raw['ward'] as num).toInt() : null,
      municipality: raw['municipality'] is String
          ? raw['municipality'] as String
          : null,
      latitude: raw['latitude'] is num ? (raw['latitude'] as num).toDouble() : null,
      longitude: raw['longitude'] is num
          ? (raw['longitude'] as num).toDouble()
          : null,
      locationLabel: raw['locationLabel'] is String
          ? raw['locationLabel'] as String
          : null,
      locationSource: raw['locationSource'] is String
          ? raw['locationSource'] as String
          : null,
      step: step is num ? step.toInt() : 0,
    );
  }

  /// Decodes the base64 photo stored in a draft or queued report.
  static Uint8List? decodePhoto(Object? value) {
    if (value is! String || value.isEmpty) return null;
    try {
      final bytes = base64Decode(value);
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }
}

/// A report after the wizard finished with it.
///
/// [status] is `reported` once the ward office has it, or `pending` while it
/// waits in the on-device queue for a connection.
class SubmittedReport {
  const SubmittedReport({
    required this.id,
    required this.category,
    required this.description,
    required this.createdAt,
    this.photoUrl,
    this.thumbnailUrl,
    this.ward,
    this.municipality,
    this.latitude,
    this.longitude,
    this.locationLabel,
    this.locationSource,
    this.status = statusReported,
  });

  static const statusReported = 'reported';
  static const statusPending = 'pending';

  final String id;
  final ReportCategory category;
  final String description;
  final DateTime createdAt;
  final String? photoUrl;
  final String? thumbnailUrl;
  final int? ward;
  final String? municipality;
  final double? latitude;
  final double? longitude;

  /// Address of the spot the citizen pinned, when one was readable.
  final String? locationLabel;

  /// [ReportLocationSource.gps] or [ReportLocationSource.pin].
  final String? locationSource;

  final String status;

  bool get isPending => status == statusPending;

  bool get hasLocation => latitude != null && longitude != null;

  /// Compact "27.71720, 85.32400" label for lists and cards.
  String get coordinates => hasLocation
      ? '${latitude!.toStringAsFixed(5)}, ${longitude!.toStringAsFixed(5)}'
      : '';

  SubmittedReport copyWith({
    String? photoUrl,
    String? thumbnailUrl,
    String? status,
  }) {
    return SubmittedReport(
      id: id,
      category: category,
      description: description,
      createdAt: createdAt,
      photoUrl: photoUrl ?? this.photoUrl,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      ward: ward,
      municipality: municipality,
      latitude: latitude,
      longitude: longitude,
      locationLabel: locationLabel,
      locationSource: locationSource,
      status: status ?? this.status,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'category': category.key,
    'description': description,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'photoUrl': photoUrl,
    'thumbnailUrl': thumbnailUrl,
    'ward': ward,
    'municipality': municipality,
    'latitude': latitude,
    'longitude': longitude,
    'locationLabel': locationLabel,
    'locationSource': locationSource,
    'status': status,
  };

  static SubmittedReport? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final category = ReportCategory.fromKey(raw['category']);
    final id = raw['id'];
    if (category == null || id is! String || id.isEmpty) return null;
    final createdAt = DateTime.tryParse('${raw['createdAt']}');
    return SubmittedReport(
      id: id,
      category: category,
      description: raw['description'] is String ? raw['description'] as String : '',
      createdAt: createdAt ?? DateTime.now(),
      photoUrl: raw['photoUrl'] is String ? raw['photoUrl'] as String : null,
      thumbnailUrl: raw['thumbnailUrl'] is String
          ? raw['thumbnailUrl'] as String
          : null,
      ward: raw['ward'] is num ? (raw['ward'] as num).toInt() : null,
      municipality: raw['municipality'] is String
          ? raw['municipality'] as String
          : null,
      latitude: raw['latitude'] is num ? (raw['latitude'] as num).toDouble() : null,
      longitude: raw['longitude'] is num
          ? (raw['longitude'] as num).toDouble()
          : null,
      locationLabel: raw['locationLabel'] is String
          ? raw['locationLabel'] as String
          : null,
      locationSource: raw['locationSource'] is String
          ? raw['locationSource'] as String
          : null,
      status: raw['status'] == statusPending ? statusPending : statusReported,
    );
  }
}
