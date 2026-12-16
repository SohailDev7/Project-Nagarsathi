import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../model/issue_category.dart';

/// Thrown when the issue-category catalogue cannot be read or written.
class CategoryException implements Exception {
  const CategoryException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The Firestore-driven list of issue subcategories citizens can pick from.
///
/// Categories have two levels. The seven ward desks are the top-level groups;
/// every stored item is a subcategory under one of them. The catalogue lives
/// in `config/categories` as a list of [IssueCategory] items. When the document
/// is missing the seeded subcategories are used, so a fresh install behaves
/// exactly as before. Every citizen client listens to the document, so a
/// rename, an added subcategory or a deactivation reaches open apps
/// immediately.
class CategoryService {
  CategoryService({FirebaseFirestore? firestore})
    : _firestoreOverride = firestore;

  static const categoriesDocPath = 'config/categories';

  static final CategoryService instance = CategoryService();

  final FirebaseFirestore? _firestoreOverride;

  /// Current catalogue, seeded with the built-in subcategories.
  final ValueNotifier<List<IssueCategory>> catalog = ValueNotifier(
    List<IssueCategory>.unmodifiable(IssueCategory.builtIns),
  );

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _subscription;
  bool _loaded = false;

  /// Every subcategory the citizen picker shows, in catalogue order.
  List<IssueCategory> get active => [
    for (final category in catalog.value)
      if (category.active) category,
  ];

  /// Every subcategory under one parent group, active or not.
  List<IssueCategory> forDesk(String desk) => [
    for (final category in catalog.value)
      if (category.desk == desk) category,
  ];

  /// The active subcategories under one parent group.
  List<IssueCategory> activeForDesk(String desk) => [
    for (final category in forDesk(desk))
      if (category.active) category,
  ];

  /// The parent groups that have at least one active subcategory, in desk
  /// order. A group with no children cannot be chosen, so it is left out.
  List<String> get activeParents => [
    for (final desk in issueCategoryDesks)
      if (activeForDesk(desk).isNotEmpty) desk,
  ];

  /// True when at least one subcategory under the parent is active.
  bool isParentActive(String desk) => activeForDesk(desk).isNotEmpty;

  /// True when every subcategory under the parent is active.
  bool isParentFullyActive(String desk) {
    final items = forDesk(desk);
    return items.isNotEmpty && items.every((item) => item.active);
  }

  /// Resolves a subcategory key against the live catalogue, falling back to the
  /// built-in definition (or an unknown-key placeholder) so old reports still
  /// open.
  IssueCategory resolve(String? key) {
    if (key == null || key.isEmpty) return IssueCategory.builtInOther;
    for (final category in catalog.value) {
      if (category.key == key) return category;
    }
    return IssueCategory.fromStoredKey(key);
  }

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  DocumentReference<Map<String, dynamic>> get _doc =>
      _firestore.doc(categoriesDocPath);

  /// Reads the catalogue once. Safe to call repeatedly.
  Future<void> load() async {
    try {
      final snapshot = await _doc.get();
      catalog.value = _read(snapshot.data());
    } catch (_) {
      // Offline or no Firebase: keep the built-ins.
    } finally {
      _loaded = true;
    }
  }

  /// Loads once, then keeps [catalog] live. Called from the app shell.
  Future<void> watch() async {
    if (_subscription != null) return;
    if (!_loaded) unawaited(load());
    try {
      _subscription = _doc.snapshots().listen(
        (snapshot) => catalog.value = _read(snapshot.data()),
        onError: (_) {},
      );
    } catch (_) {
      // Firebase is not configured; the built-ins stay in place.
    }
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    await load();
  }

  void dispose() {
    _subscription?.cancel();
    _subscription = null;
  }

  List<IssueCategory> _read(Map<String, dynamic>? data) {
    final items = data?['items'];
    if (items is! List || items.isEmpty) {
      return List<IssueCategory>.unmodifiable(IssueCategory.builtIns);
    }
    final categories = <IssueCategory>[];
    for (final item in items) {
      final category = IssueCategory.tryFromJson(item);
      if (category != null) categories.add(category);
    }
    if (categories.isEmpty) {
      return List<IssueCategory>.unmodifiable(IssueCategory.builtIns);
    }
    categories.sort((a, b) {
      final byOrder = a.order.compareTo(b.order);
      if (byOrder != 0) return byOrder;
      return a.key.compareTo(b.key);
    });
    return List<IssueCategory>.unmodifiable(categories);
  }

  /// Writes the whole catalogue. Super-admin only (enforced by Firestore
  /// rules).
  Future<void> save(List<IssueCategory> categories) async {
    final uid = _uid();
    final version = ((await _version()) ?? 0) + 1;
    try {
      await _doc.set({
        'items': [for (final category in categories) category.toJson()],
        'version': version,
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': ?uid,
      });
      catalog.value = _read({
        'items': [for (final category in categories) category.toJson()],
      });
    } on FirebaseException catch (error) {
      throw CategoryException(
        error.message?.trim().isNotEmpty == true
            ? error.message!.trim()
            : 'Could not save the category catalogue.',
      );
    } catch (_) {
      throw const CategoryException(
        'Could not save the category catalogue. Check your connection.',
      );
    }
  }

  /// Adds a subcategory under an existing parent group, appending it to the
  /// end of that group.
  Future<IssueCategory> add({
    required String enLabel,
    required String neLabel,
    required String desk,
    required String iconName,
  }) async {
    if (!issueCategoryDesks.contains(desk)) {
      throw const CategoryException('Choose a valid parent category.');
    }
    final en = enLabel.trim();
    final ne = neLabel.trim();
    if (en.isEmpty) {
      throw const CategoryException('Enter the subcategory name.');
    }
    final baseKey = _slug(en);
    if (baseKey.isEmpty) {
      throw const CategoryException('Use letters or numbers in the name.');
    }
    final existingKeys = {for (final category in catalog.value) category.key};
    var key = baseKey;
    var suffix = 2;
    while (existingKeys.contains(key)) {
      key = '${baseKey}_$suffix';
      suffix++;
    }
    final order = forDesk(desk).fold<int>(
      deskOrder(desk) - 1,
      (max, category) => category.order > max ? category.order : max,
    );
    final category = IssueCategory(
      key: key,
      desk: desk,
      iconName: iconName,
      enLabel: en,
      neLabel: ne.isEmpty ? null : ne,
      order: order + 1,
    );
    await save([...catalog.value, category]);
    return category;
  }

  Future<void> rename(
    IssueCategory category, {
    required String enLabel,
    required String neLabel,
  }) async {
    final en = enLabel.trim();
    if (en.isEmpty) {
      throw const CategoryException('Enter the subcategory name.');
    }
    final ne = neLabel.trim();
    await save([
      for (final item in catalog.value)
        if (item.key == category.key)
          item.copyWith(enLabel: en, neLabel: ne.isEmpty ? null : ne)
        else
          item,
    ]);
  }

  Future<void> setActive(IssueCategory category, bool active) async {
    if (!active && _activeCount() <= 1) {
      throw const CategoryException('At least one category must stay active.');
    }
    await save([
      for (final item in catalog.value)
        if (item.key == category.key) item.copyWith(active: active) else item,
    ]);
  }

  /// Turns a whole parent group on or off in one step. Deactivating a parent
  /// hides every subcategory under it from citizens.
  Future<void> setParentActive(String desk, bool active) async {
    final items = forDesk(desk);
    if (items.isEmpty) return;
    if (!active) {
      final remaining = catalog.value.where(
        (category) => category.active && category.desk != desk,
      );
      if (remaining.isEmpty) {
        throw const CategoryException(
          'At least one category must stay active.',
        );
      }
    }
    await save([
      for (final item in catalog.value)
        if (item.desk == desk) item.copyWith(active: active) else item,
    ]);
  }

  /// Restores the seeded subcategory catalogue and drops any added ones.
  Future<void> resetToBuiltIns() async {
    await save(IssueCategory.builtIns);
  }

  int _activeCount() =>
      catalog.value.where((category) => category.active).length;

  Future<int?> _version() async {
    try {
      final snapshot = await _doc.get();
      final version = snapshot.data()?['version'];
      return version is num ? version.toInt() : null;
    } catch (_) {
      return null;
    }
  }

  String? _uid() {
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  static String _slug(String value) {
    final lower = value.toLowerCase();
    final buffer = StringBuffer();
    for (final rune in lower.runes) {
      final character = String.fromCharCode(rune);
      if (RegExp(r'[a-z0-9]').hasMatch(character)) {
        buffer.write(character);
      } else if (buffer.isNotEmpty && !buffer.toString().endsWith('_')) {
        buffer.write('_');
      }
    }
    var slug = buffer.toString();
    while (slug.endsWith('_')) {
      slug = slug.substring(0, slug.length - 1);
    }
    return slug.length > 40 ? slug.substring(0, 40) : slug;
  }
}

/// Convenience for screens that only need the municipality's ward desks.
const issueCategoryDesks = <String>[
  'roads',
  'sanitation',
  'electricity',
  'water',
  'drainage',
  'parks',
  'general',
];

String issueCategoryDeskLabel(String desk) => switch (desk) {
  'roads' => 'Roads',
  'sanitation' => 'Sanitation',
  'electricity' => 'Electricity',
  'water' => 'Water',
  'drainage' => 'Drainage',
  'parks' => 'Parks',
  _ => 'General',
};

String issueCategoryDeskLabelNepali(String desk) => switch (desk) {
  'roads' => 'सडक',
  'sanitation' => 'सरसफाइ',
  'electricity' => 'विद्युत',
  'water' => 'खानेपानी',
  'drainage' => 'ढल निकास',
  'parks' => 'पार्क तथा हरियाली',
  _ => 'अन्य',
};

/// The icon shown for a parent group.
IconData issueCategoryDeskIcon(String desk) => switch (desk) {
  'roads' => IssueCategoryIcons.resolve(IssueCategoryIcons.construction),
  'sanitation' => IssueCategoryIcons.resolve(IssueCategoryIcons.waste),
  'electricity' => IssueCategoryIcons.resolve(IssueCategoryIcons.lightbulb),
  'water' => IssueCategoryIcons.resolve(IssueCategoryIcons.water),
  'drainage' => IssueCategoryIcons.resolve(IssueCategoryIcons.plumbing),
  'parks' => IssueCategoryIcons.resolve(IssueCategoryIcons.park),
  _ => IssueCategoryIcons.resolve(IssueCategoryIcons.reportProblem),
};

/// The first catalogue order used by a parent group's items.
int deskOrder(String desk) {
  final index = issueCategoryDesks.indexOf(desk);
  return (index < 0 ? issueCategoryDesks.length : index) * 100;
}
