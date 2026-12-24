import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../model/app_notification.dart';

/// Keeps the notification bell list on this phone.
///
/// Messages arrive from FCM data pushes and from the release tracker, so the
/// list works offline and needs no extra Firestore reads. Newest first, capped
/// at [maxItems].
class NotificationStore extends ChangeNotifier {
  NotificationStore._();

  static final NotificationStore instance = NotificationStore._();

  static const String storageKey = 'app_notifications_v1';
  static const int maxItems = 50;

  List<AppNotification> _items = const [];
  bool _loaded = false;

  List<AppNotification> get items => _items;

  bool get loaded => _loaded;

  int get unreadCount => _items.where((item) => !item.read).length;

  /// Loads the saved list once. Safe to call from a background isolate.
  Future<void> load({SharedPreferences? prefs}) async {
    if (_loaded) return;
    final store = prefs ?? await _prefs();
    final raw = store?.getString(storageKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _items = [
            for (final entry in decoded)
              if (entry is Map)
                ?AppNotification.fromJson(Map<String, dynamic>.from(entry)),
          ];
        }
      } catch (_) {
        _items = const [];
      }
    }
    _loaded = true;
    notifyListeners();
  }

  /// Re-reads the list, so messages stored by the background isolate appear.
  Future<void> reload({SharedPreferences? prefs}) async {
    _loaded = false;
    await load(prefs: prefs);
  }

  /// Adds one message at the top. A repeated [AppNotification.id] is ignored so
  /// a foreground and a background delivery cannot duplicate a row. Returns
  /// true only when a new row was added.
  Future<bool> add(
    AppNotification notification, {
    SharedPreferences? prefs,
  }) async {
    await load(prefs: prefs);
    if (_items.any((item) => item.id == notification.id)) return false;

    _items = [notification, ..._items].take(maxItems).toList();
    notifyListeners();
    await _persist(prefs: prefs);
    return true;
  }

  Future<void> markRead(String id, {SharedPreferences? prefs}) async {
    await load(prefs: prefs);
    var changed = false;
    _items = [
      for (final item in _items)
        if (item.id == id && !item.read)
          ...() {
            changed = true;
            return [item.copyWith(read: true)];
          }()
        else
          item,
    ];
    if (!changed) return;
    notifyListeners();
    await _persist(prefs: prefs);
  }

  Future<void> markAllRead({SharedPreferences? prefs}) async {
    await load(prefs: prefs);
    if (_items.every((item) => item.read)) return;
    _items = [for (final item in _items) item.copyWith(read: true)];
    notifyListeners();
    await _persist(prefs: prefs);
  }

  Future<void> clear({SharedPreferences? prefs}) async {
    await load(prefs: prefs);
    if (_items.isEmpty) return;
    _items = const [];
    notifyListeners();
    await _persist(prefs: prefs);
  }

  Future<void> _persist({SharedPreferences? prefs}) async {
    final store = prefs ?? await _prefs();
    if (store == null) return;
    try {
      await store.setString(
        storageKey,
        jsonEncode([for (final item in _items) item.toJson()]),
      );
    } catch (_) {
      // A full disk only loses the list, never the current app session.
    }
  }

  Future<SharedPreferences?> _prefs() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  /// Drops the cached list so a test starts from a clean state.
  @visibleForTesting
  void resetForTest() {
    _items = const [];
    _loaded = false;
  }

  /// Seeds the list directly for tests and previews.
  @visibleForTesting
  void setForTest(List<AppNotification> items) {
    _items = items;
    _loaded = true;
    notifyListeners();
  }
}
