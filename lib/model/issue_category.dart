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

/// One issue subcategory a citizen can file under.
///
/// Categories have two levels: a top-level group (the ward desk, such as
/// `roads`) and the subcategories under it (such as `pothole` or
/// `zebra_crossing`). [desk] is the parent group, so a subcategory always
/// routes to its parent's desk.
///
/// The subcategory keys are written to report documents. The seven original
/// keys (`pothole`, `waste`, …) are kept, so reports filed before the
/// catalogue existed keep working.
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

  /// The top-level group this subcategory belongs to, which is also the ward
  /// desk a report under it is routed to (`roads`, `sanitation`, …).
  final String desk;

  /// One of [IssueCategoryIcons.all].
  final String iconName;

  /// Custom English name for an added or renamed subcategory.
  final String? enLabel;

  /// Custom Nepali name for an added or renamed subcategory.
  final String? neLabel;

  /// True for the subcategories shipped with the app.
  final bool builtIn;

  /// Deactivated subcategories stay in the catalogue but are hidden from
  /// citizens. A deactivated parent group hides all of its children.
  final bool active;

  /// Position in the citizen picker, ordered by parent group.
  final int order;

  /// The parent group key. The parent is a ward desk, not a stored category.
  String get parentKey => desk;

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
      desk: desk is String && desk.trim().isNotEmpty
          ? desk.trim()
          : deskOf(key),
      iconName: icon is String && IssueCategoryIcons.all.contains(icon)
          ? icon
          : IssueCategoryIcons.reportProblem,
      enLabel: raw['en'] is String ? raw['en'] as String : null,
      neLabel: raw['ne'] is String ? raw['ne'] as String : null,
      builtIn:
          raw['builtIn'] == true || builtIns.any((item) => item.key == key),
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
    for (final category in emergencyHazards) {
      if (category.key == value) return category;
    }
    return null;
  }

  /// The parent group that owns a key; unknown keys fall back to `general`.
  static String deskOf(String key) {
    for (final category in builtIns) {
      if (category.key == key) return category.desk;
    }
    for (final category in emergencyHazards) {
      if (category.key == key) return category.desk;
    }
    return 'general';
  }

  /// The built-in subcategories under one parent group, in catalogue order.
  static List<IssueCategory> builtInsFor(String desk) => [
    for (final category in builtIns)
      if (category.desk == desk) category,
  ];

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
      order: 1000,
    );
  }

  static IssueCategory fromReportCategory(ReportCategory category) =>
      fromKey(category.key) ?? builtInOther;

  // ── Roads ────────────────────────────────────────────────────────────────

  static const pothole = IssueCategory(
    key: 'pothole',
    desk: 'roads',
    iconName: IssueCategoryIcons.construction,
    builtIn: true,
    order: 0,
  );
  static const footpathEncroachment = IssueCategory(
    key: 'footpath_encroachment',
    desk: 'roads',
    iconName: IssueCategoryIcons.signpost,
    enLabel: 'Footpath encroachment',
    neLabel: 'फुटपाथ अतिक्रमण',
    builtIn: true,
    order: 1,
  );
  static const zebraCrossing = IssueCategory(
    key: 'zebra_crossing',
    desk: 'roads',
    iconName: IssueCategoryIcons.signpost,
    enLabel: 'Zebra crossing issue',
    neLabel: 'जेब्रा क्रसिङ समस्या',
    builtIn: true,
    order: 2,
  );
  static const trafficLight = IssueCategory(
    key: 'traffic_light',
    desk: 'roads',
    iconName: IssueCategoryIcons.lightbulb,
    enLabel: 'Traffic light issue',
    neLabel: 'ट्राफिक लाइट समस्या',
    builtIn: true,
    order: 3,
  );
  static const damagedRoad = IssueCategory(
    key: 'damaged_road',
    desk: 'roads',
    iconName: IssueCategoryIcons.construction,
    enLabel: 'Damaged road',
    neLabel: 'क्षतिग्रस्त सडक',
    builtIn: true,
    order: 4,
  );
  static const roadSignMissing = IssueCategory(
    key: 'road_sign_missing',
    desk: 'roads',
    iconName: IssueCategoryIcons.signpost,
    enLabel: 'Missing road sign',
    neLabel: 'सडक चिन्ह छैन',
    builtIn: true,
    order: 5,
  );
  static const otherRoad = IssueCategory(
    key: 'other_road',
    desk: 'roads',
    iconName: IssueCategoryIcons.reportProblem,
    enLabel: 'Other road issue',
    neLabel: 'अन्य सडक समस्या',
    builtIn: true,
    order: 6,
  );

  // ── Sanitation ───────────────────────────────────────────────────────────

  static const waste = IssueCategory(
    key: 'waste',
    desk: 'sanitation',
    iconName: IssueCategoryIcons.waste,
    builtIn: true,
    order: 100,
  );
  static const missedCollection = IssueCategory(
    key: 'missed_collection',
    desk: 'sanitation',
    iconName: IssueCategoryIcons.waste,
    enLabel: 'Garbage not collected',
    neLabel: 'फोहोर उठाइएको छैन',
    builtIn: true,
    order: 101,
  );
  static const overflowingBin = IssueCategory(
    key: 'overflowing_bin',
    desk: 'sanitation',
    iconName: IssueCategoryIcons.waste,
    enLabel: 'Overflowing bin',
    neLabel: 'फोहोरदानी भरिएको',
    builtIn: true,
    order: 102,
  );
  static const publicToilet = IssueCategory(
    key: 'public_toilet',
    desk: 'sanitation',
    iconName: IssueCategoryIcons.health,
    enLabel: 'Dirty public toilet',
    neLabel: 'फोहोर सार्वजनिक शौचालय',
    builtIn: true,
    order: 103,
  );
  static const streetNotSwept = IssueCategory(
    key: 'street_not_swept',
    desk: 'sanitation',
    iconName: IssueCategoryIcons.cart,
    enLabel: 'Street not swept',
    neLabel: 'सडक सफा गरिएको छैन',
    builtIn: true,
    order: 104,
  );
  static const deadAnimal = IssueCategory(
    key: 'dead_animal',
    desk: 'sanitation',
    iconName: IssueCategoryIcons.pets,
    enLabel: 'Dead animal',
    neLabel: 'मरेको जनावर',
    builtIn: true,
    order: 105,
  );
  static const otherSanitation = IssueCategory(
    key: 'other_sanitation',
    desk: 'sanitation',
    iconName: IssueCategoryIcons.reportProblem,
    enLabel: 'Other waste issue',
    neLabel: 'अन्य फोहोर समस्या',
    builtIn: true,
    order: 106,
  );

  // ── Electricity ──────────────────────────────────────────────────────────

  static const streetlight = IssueCategory(
    key: 'streetlight',
    desk: 'electricity',
    iconName: IssueCategoryIcons.lightbulb,
    builtIn: true,
    order: 200,
  );
  static const streetlightDamaged = IssueCategory(
    key: 'streetlight_damaged',
    desk: 'electricity',
    iconName: IssueCategoryIcons.noStreetlight,
    enLabel: 'Damaged street light',
    neLabel: 'क्षतिग्रस्त सडक बत्ती',
    builtIn: true,
    order: 201,
  );
  static const powerOutage = IssueCategory(
    key: 'power_outage',
    desk: 'electricity',
    iconName: IssueCategoryIcons.lightbulb,
    enLabel: 'Power outage',
    neLabel: 'विद्युत अवरोध',
    builtIn: true,
    order: 202,
  );
  static const illegalWiring = IssueCategory(
    key: 'illegal_wiring',
    desk: 'electricity',
    iconName: IssueCategoryIcons.reportProblem,
    enLabel: 'Illegal wiring',
    neLabel: 'अवैध तार जडान',
    builtIn: true,
    order: 203,
  );
  static const otherElectricity = IssueCategory(
    key: 'other_electricity',
    desk: 'electricity',
    iconName: IssueCategoryIcons.reportProblem,
    enLabel: 'Other electricity issue',
    neLabel: 'अन्य विद्युत समस्या',
    builtIn: true,
    order: 204,
  );

  // ── Water ────────────────────────────────────────────────────────────────

  static const water = IssueCategory(
    key: 'water',
    desk: 'water',
    iconName: IssueCategoryIcons.water,
    builtIn: true,
    order: 300,
  );
  static const noWaterSupply = IssueCategory(
    key: 'no_water_supply',
    desk: 'water',
    iconName: IssueCategoryIcons.water,
    enLabel: 'No water supply',
    neLabel: 'पानी आपूर्ति छैन',
    builtIn: true,
    order: 301,
  );
  static const pipeLeak = IssueCategory(
    key: 'pipe_leak',
    desk: 'water',
    iconName: IssueCategoryIcons.plumbing,
    enLabel: 'Pipe leak',
    neLabel: 'पाइप चुहावट',
    builtIn: true,
    order: 302,
  );
  static const dirtyWater = IssueCategory(
    key: 'dirty_water',
    desk: 'water',
    iconName: IssueCategoryIcons.water,
    enLabel: 'Dirty water',
    neLabel: 'फोहोर पानी',
    builtIn: true,
    order: 303,
  );
  static const lowWaterPressure = IssueCategory(
    key: 'low_water_pressure',
    desk: 'water',
    iconName: IssueCategoryIcons.water,
    enLabel: 'Low water pressure',
    neLabel: 'कम पानीको दबाब',
    builtIn: true,
    order: 304,
  );
  static const otherWater = IssueCategory(
    key: 'other_water',
    desk: 'water',
    iconName: IssueCategoryIcons.reportProblem,
    enLabel: 'Other water issue',
    neLabel: 'अन्य पानी समस्या',
    builtIn: true,
    order: 305,
  );

  // ── Drainage ─────────────────────────────────────────────────────────────

  static const sewer = IssueCategory(
    key: 'sewer',
    desk: 'drainage',
    iconName: IssueCategoryIcons.plumbing,
    builtIn: true,
    order: 400,
  );
  static const blockedDrain = IssueCategory(
    key: 'blocked_drain',
    desk: 'drainage',
    iconName: IssueCategoryIcons.plumbing,
    enLabel: 'Blocked drain',
    neLabel: 'ढल बन्द',
    builtIn: true,
    order: 401,
  );
  static const overflowingManhole = IssueCategory(
    key: 'overflowing_manhole',
    desk: 'drainage',
    iconName: IssueCategoryIcons.plumbing,
    enLabel: 'Overflowing manhole',
    neLabel: 'म्यानहोल उप्किएको',
    builtIn: true,
    order: 402,
  );
  static const openDrain = IssueCategory(
    key: 'open_drain',
    desk: 'drainage',
    iconName: IssueCategoryIcons.plumbing,
    enLabel: 'Open drain',
    neLabel: 'खुला ढल',
    builtIn: true,
    order: 403,
  );
  static const floodedStreet = IssueCategory(
    key: 'flooded_street',
    desk: 'drainage',
    iconName: IssueCategoryIcons.reportProblem,
    enLabel: 'Flooded street',
    neLabel: 'सडकमा पानी जमा',
    builtIn: true,
    order: 404,
  );
  static const otherDrainage = IssueCategory(
    key: 'other_drainage',
    desk: 'drainage',
    iconName: IssueCategoryIcons.reportProblem,
    enLabel: 'Other drainage issue',
    neLabel: 'अन्य ढल समस्या',
    builtIn: true,
    order: 405,
  );

  // ── Parks ────────────────────────────────────────────────────────────────

  static const tree = IssueCategory(
    key: 'tree',
    desk: 'parks',
    iconName: IssueCategoryIcons.park,
    builtIn: true,
    order: 500,
  );
  static const fallenTree = IssueCategory(
    key: 'fallen_tree',
    desk: 'parks',
    iconName: IssueCategoryIcons.park,
    enLabel: 'Fallen tree',
    neLabel: 'ढलेको रुख',
    builtIn: true,
    order: 501,
  );
  static const overgrownGreenery = IssueCategory(
    key: 'overgrown_greenery',
    desk: 'parks',
    iconName: IssueCategoryIcons.park,
    enLabel: 'Overgrown greenery',
    neLabel: 'बढी बढेको हरियाली',
    builtIn: true,
    order: 502,
  );
  static const damagedPlayground = IssueCategory(
    key: 'damaged_playground',
    desk: 'parks',
    iconName: IssueCategoryIcons.park,
    enLabel: 'Damaged playground',
    neLabel: 'क्षतिग्रस्त खेल मैदान',
    builtIn: true,
    order: 503,
  );
  static const parkLightBroken = IssueCategory(
    key: 'park_light_broken',
    desk: 'parks',
    iconName: IssueCategoryIcons.noStreetlight,
    enLabel: 'Park light broken',
    neLabel: 'पार्कको बत्ती बिग्रेको',
    builtIn: true,
    order: 504,
  );
  static const otherParks = IssueCategory(
    key: 'other_parks',
    desk: 'parks',
    iconName: IssueCategoryIcons.reportProblem,
    enLabel: 'Other park issue',
    neLabel: 'अन्य पार्क समस्या',
    builtIn: true,
    order: 505,
  );

  // ── General ──────────────────────────────────────────────────────────────

  static const builtInOther = IssueCategory(
    key: 'other',
    desk: 'general',
    iconName: IssueCategoryIcons.reportProblem,
    builtIn: true,
    order: 600,
  );
  static const noise = IssueCategory(
    key: 'noise',
    desk: 'general',
    iconName: IssueCategoryIcons.volume,
    enLabel: 'Noise pollution',
    neLabel: 'आवाज प्रदूषण',
    builtIn: true,
    order: 601,
  );
  static const strayAnimals = IssueCategory(
    key: 'stray_animals',
    desk: 'general',
    iconName: IssueCategoryIcons.pets,
    enLabel: 'Stray animals',
    neLabel: 'सडकमा घुम्ने जनावर',
    builtIn: true,
    order: 602,
  );
  static const illegalConstruction = IssueCategory(
    key: 'illegal_construction',
    desk: 'general',
    iconName: IssueCategoryIcons.construction,
    enLabel: 'Illegal construction',
    neLabel: 'अवैध निर्माण',
    builtIn: true,
    order: 603,
  );
  static const burningWaste = IssueCategory(
    key: 'burning_waste',
    desk: 'general',
    iconName: IssueCategoryIcons.waste,
    enLabel: 'Burning waste',
    neLabel: 'फोहोर जलाइएको',
    builtIn: true,
    order: 604,
  );

  /// Every subcategory shipped with the app, grouped by parent desk.
  static const builtIns = <IssueCategory>[
    pothole,
    footpathEncroachment,
    zebraCrossing,
    trafficLight,
    damagedRoad,
    roadSignMissing,
    otherRoad,
    waste,
    missedCollection,
    overflowingBin,
    publicToilet,
    streetNotSwept,
    deadAnimal,
    otherSanitation,
    streetlight,
    streetlightDamaged,
    powerOutage,
    illegalWiring,
    otherElectricity,
    water,
    noWaterSupply,
    pipeLeak,
    dirtyWater,
    lowWaterPressure,
    otherWater,
    sewer,
    blockedDrain,
    overflowingManhole,
    openDrain,
    floodedStreet,
    otherDrainage,
    tree,
    fallenTree,
    overgrownGreenery,
    damagedPlayground,
    parkLightBroken,
    otherParks,
    builtInOther,
    noise,
    strayAnimals,
    illegalConstruction,
    burningWaste,
  ];

  // ── US-37: Restricted emergency-only hazard categories ────────────────────

  static const emergencyLiveWire = IssueCategory(
    key: 'emergency_live_wire',
    desk: 'electricity',
    iconName: IssueCategoryIcons.lightbulb,
    enLabel: 'Live Wires',
    neLabel: 'खुला बिजुली तार',
    builtIn: true,
    order: 1,
  );

  static const emergencyGasLeak = IssueCategory(
    key: 'emergency_gas_leak',
    desk: 'general',
    iconName: IssueCategoryIcons.reportProblem,
    enLabel: 'Gas Leaks',
    neLabel: 'ग्यास चुहावट',
    builtIn: true,
    order: 2,
  );

  static const emergencyCollapse = IssueCategory(
    key: 'emergency_collapse',
    desk: 'roads',
    iconName: IssueCategoryIcons.construction,
    enLabel: 'Collapses',
    neLabel: 'संरचना भत्किएको',
    builtIn: true,
    order: 3,
  );

  /// Strictly restricted list of high-risk hazards shown when Emergency Hazard
  /// mode is enabled (US-37).
  static const emergencyHazards = <IssueCategory>[
    emergencyLiveWire,
    emergencyGasLeak,
    emergencyCollapse,
  ];

  /// True when [key] belongs to the restricted [emergencyHazards] list.
  static bool isEmergencyKey(String? key) =>
      emergencyHazards.any((c) => c.key == key);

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
