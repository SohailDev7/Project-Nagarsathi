import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import 'civic_report.dart';

/// The icon names an admin may pick for a category. They are stored as
/// strings so the catalogue stays readable in Firestore and a future release
/// can add icons without migrating documents.
abstract final class IssueCategoryIcons {
  static const construction = 'construction';
  static const waste = 'waste';
  static const lightbulb = 'lightbulb';
  static const water = 'water';
  static const plumbing = 'plumbing';
  static const park = 'park';
  static const reportProblem = 'report_problem';
  static const parking = 'parking';
  static const pets = 'pets';
  static const volume = 'volume';
  static const cart = 'cart';
  static const school = 'school';
  static const health = 'health';
  static const signpost = 'signpost';
  static const noStreetlight = 'nightlight';

  static const all = <String>[
    construction,
    waste,
    lightbulb,
    water,
    plumbing,
    park,
    reportProblem,
    parking,
    pets,
    volume,
    cart,
    school,
    health,
    signpost,
    noStreetlight,
  ];

  static IconData resolve(String name) => switch (name) {
    construction => Icons.construction_rounded,
    waste => Icons.delete_outline_rounded,
    lightbulb => Icons.lightbulb_outline_rounded,
    water => Icons.water_drop_outlined,
    plumbing => Icons.plumbing_rounded,
    park => Icons.park_outlined,
    parking => Icons.local_parking_rounded,
    pets => Icons.pets_rounded,
    volume => Icons.volume_up_rounded,
    cart => Icons.shopping_cart_outlined,
    school => Icons.school_outlined,
    health => Icons.health_and_safety_outlined,
    signpost => Icons.signpost_outlined,
    noStreetlight => Icons.dark_mode_rounded,
    _ => Icons.report_problem_outlined,
  };
}

/// One issue category a citizen can file under.
///
/// The seven built-in categories keep their stable keys and ward desks, so
/// reports filed before the catalogue existed keep routing to the same desk.
/// A super admin may add categories under an existing desk, rename any
/// category, and deactivate one without losing its key.
class IssueCategory {
  const IssueCategory({
    required this.key,
    required this.desk,
    required this.iconName,
    this.enLabel,
    this.neLabel,
    this.builtIn = false,
    this.active = true,
    this.order = 0,
  });

  /// Stable identifier written to report documents.
  final String key;

  /// Ward desk the report is routed to (`roads`, `sanitation`, …).
  final String desk;

  /// One of [IssueCategoryIcons.all].
  final String iconName;

  /// Custom English name for an added or renamed category.
  final String? enLabel;

  /// Custom Nepali name for an added or renamed category.
  final String? neLabel;

  /// True for the seven categories shipped with the app.
  final bool builtIn;

  /// Deactivated categories stay in the catalogue but are hidden from citizens.
  final bool active;

  /// Position in the citizen picker; built-ins keep their original order.
  final int order;

  IconData get icon => IssueCategoryIcons.resolve(iconName);

  String label(AppStrings strings) {
    final isNepali = strings.languageCode == 'ne';
    final custom = isNepali ? neLabel : enLabel;
    if (custom != null && custom.trim().isNotEmpty) return custom.trim();
    return switch (key) {
      'pothole' => strings.categoryPothole,
      'waste' => strings.categoryWaste,
      'streetlight' => strings.categoryStreetlight,
      'water' => strings.categoryWater,
      'sewer' => strings.categorySewer,
      'tree' => strings.categoryTree,
      'other' => strings.reportCategoryOther,
      _ => key,
    };
  }

  String labelFor({required String language}) {
    final custom = language == 'ne' ? neLabel : enLabel;
    if (custom != null && custom.trim().isNotEmpty) return custom.trim();
    return switch (key) {
      'pothole' => 'Pothole',
      'waste' => 'Garbage',
      'streetlight' => 'Street light',
      'water' => 'Water supply',
      'sewer' => 'Drainage',
      'tree' => 'Parks & trees',
      'other' => 'Other',
      _ => key,
    };
  }

  IssueCategory copyWith({
    String? desk,
    String? iconName,
    String? enLabel,
    String? neLabel,
    bool? active,
    int? order,
  }) {
    return IssueCategory(
      key: key,
      desk: desk ?? this.desk,
      iconName: iconName ?? this.iconName,
      enLabel: enLabel ?? this.enLabel,
      neLabel: neLabel ?? this.neLabel,
      builtIn: builtIn,
      active: active ?? this.active,
      order: order ?? this.order,
    );
  }

  Map<String, Object?> toJson() => {
    'key': key,
    'desk': desk,
    'icon': iconName,
    if (enLabel != null) 'en': enLabel,
    if (neLabel != null) 'ne': neLabel,
    'builtIn': builtIn,
    'active': active,
    'order': order,
  };

  static IssueCategory? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final key = raw['key'];
    if (key is! String || key.trim().isEmpty) return null;
    final desk = raw['desk'];
    final icon = raw['icon'];
    final order = raw['order'];
    return IssueCategory(
      key: key.trim(),
      desk: desk is String && desk.trim().isNotEmpty ? desk.trim() : deskOf(key),
      iconName:
          icon is String && IssueCategoryIcons.all.contains(icon) ? icon : 'other',
      enLabel: raw['en'] is String ? raw['en'] as String : null,
      neLabel: raw['ne'] is String ? raw['ne'] as String : null,
      builtIn: raw['builtIn'] == true || builtIns.any((item) => item.key == key),
      active: raw['active'] != false,
      order: order is num ? order.toInt() : 0,
    );
  }

  /// Resolves a stored key to the built-in definition.
  static IssueCategory? fromKey(Object? value) {
    if (value is! String) return null;
    for (final category in builtIns) {
      if (category.key == value) return category;
    }
    return null;
  }

  /// The built-in desk that owns a key; unknown keys fall back to `general`.
  static String deskOf(String key) {
    for (final category in builtIns) {
      if (category.key == key) return category.desk;
    }
    return 'general';
  }

  /// Reads a report category, keeping an unknown key instead of dropping the
  /// report so reports filed under a later-removed category still open.
  static IssueCategory fromStoredKey(Object? value) {
    final builtIn = fromKey(value);
    if (builtIn != null) return builtIn;
    final key = value is String && value.trim().isNotEmpty
        ? value.trim()
        : ReportCategory.other.key;
    return IssueCategory(
      key: key,
      desk: deskOf(key),
      iconName: IssueCategoryIcons.reportProblem,
      order: 100,
    );
  }

  static IssueCategory fromReportCategory(ReportCategory category) =>
      fromKey(category.key) ?? builtInOther;

  static const pothole = IssueCategory(
    key: 'pothole',
    desk: 'roads',
    iconName: IssueCategoryIcons.construction,
    builtIn: true,
    order: 0,
  );
  static const waste = IssueCategory(
    key: 'waste',
    desk: 'sanitation',
    iconName: IssueCategoryIcons.waste,
    builtIn: true,
    order: 1,
  );
  static const streetlight = IssueCategory(
    key: 'streetlight',
    desk: 'electricity',
    iconName: IssueCategoryIcons.lightbulb,
    builtIn: true,
    order: 2,
  );
  static const water = IssueCategory(
    key: 'water',
    desk: 'water',
    iconName: IssueCategoryIcons.water,
    builtIn: true,
    order: 3,
  );
  static const sewer = IssueCategory(
    key: 'sewer',
    desk: 'drainage',
    iconName: IssueCategoryIcons.plumbing,
    builtIn: true,
    order: 4,
  );
  static const tree = IssueCategory(
    key: 'tree',
    desk: 'parks',
    iconName: IssueCategoryIcons.park,
    builtIn: true,
    order: 5,
  );
  static const builtInOther = IssueCategory(
    key: 'other',
    desk: 'general',
    iconName: IssueCategoryIcons.reportProblem,
    builtIn: true,
    order: 6,
  );

  static const builtIns = <IssueCategory>[
    pothole,
    waste,
    streetlight,
    water,
    sewer,
    tree,
    builtInOther,
  ];

  @override
  bool operator ==(Object other) =>
      other is IssueCategory &&
      other.key == key &&
      other.desk == desk &&
      other.iconName == iconName &&
      other.enLabel == enLabel &&
      other.neLabel == neLabel &&
      other.active == active &&
      other.order == order;

  @override
  int get hashCode =>
      Object.hash(key, desk, iconName, enLabel, neLabel, active, order);
}
