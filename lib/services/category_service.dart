import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../models/issue_category.dart';

/// Thrown when the issue-category catalogue cannot be read or written.
class CategoryException implements Exception {
  const CategoryException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The Firestore-driven list of issue categories citizens can pick from.
///
/// The catalogue lives in `config/categories` as a list of [IssueCategory]
/// items. When the document is missing the seven built-in categories are used,
/// so a fresh install behaves exactly as before. Every citizen client listens
/// to the document, so a rename, an added category or a deactivation reaches
/// open apps immediately.
class CategoryService {
  CategoryService({FirebaseFirestore? firestore}) : _firestoreOverride = firestore;

  static const categoriesDocPath = 'config/categories';

  static final CategoryService instance = CategoryService();

  final FirebaseFirestore? _firestoreOverride;

  /// Current catalogue, seeded with the built-ins.
  final ValueNotifier<List<IssueCategory>> catalog = ValueNotifier(
    List<IssueCategory>.unmodifiable(IssueCategory.builtIns),
  );

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _subscription;
  bool _loaded = false;

  /// Every category the citizen picker shows, in catalogue order.
  List<IssueCategory> get active => [
    for (final category in catalog.value)
      if (category.active) category,
  ];

  /// Resolves a key against the live catalogue, falling back to the built-in
  /// definition (or an unknown-key placeholder) so old reports still open.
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

  /// Adds a category under an existing desk, appending it to the picker.
  Future<IssueCategory> add({
    required String enLabel,
    required String neLabel,
    required String desk,
    required String iconName,
  }) async {
    final en = enLabel.trim();
    final ne = neLabel.trim();
    if (en.isEmpty) {
      throw const CategoryException('Enter the category name.');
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
    final order = catalog.value.fold<int>(
      0,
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
      throw const CategoryException('Enter the category name.');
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
      throw const CategoryException(
        'At least one category must stay active.',
      );
    }
    await save([
      for (final item in catalog.value)
        if (item.key == category.key) item.copyWith(active: active) else item,
    ]);
  }

  /// Restores the built-in catalogue, keeping any categories an admin added
  /// deactivated? No: resetting intentionally returns to the shipped set.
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
