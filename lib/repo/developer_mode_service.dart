import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Credentials for one dev test account loaded from `dev_credentials.json`.
class DevCredential {
  const DevCredential({required this.email, required this.password});

  final String email;
  final String password;
}

/// All three test accounts loaded from the gitignored `dev_credentials.json`
/// sitting at the project root (served as a Flutter asset via `assets/`).
class DevCredentials {
  const DevCredentials({
    required this.citizen,
    required this.staff,
    required this.superAdmin,
  });

  final DevCredential citizen;
  final DevCredential staff;
  final DevCredential superAdmin;
}

/// Persists the developer-mode toggle and loads the gitignored credentials
/// file. All failures are silent so a missing file never crashes the app.
class DeveloperModeService {
  const DeveloperModeService();

  static const _prefKey = 'developer_mode_enabled';

  /// The last value read from or written to storage. Account sheets read this
  /// synchronously so they can open without waiting on a plugin call.
  static bool _cachedEnabled = false;

  static bool get cachedEnabled => _cachedEnabled;

  // ── Persistence ───────────────────────────────────────────────────────────

  Future<bool> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _cachedEnabled = prefs.getBool(_prefKey) ?? false;
      return _cachedEnabled;
    } catch (_) {
      return _cachedEnabled;
    }
  }

  /// Reads the stored flag into [cachedEnabled] without returning it.
  Future<void> refresh() async {
    await load();
  }

  Future<void> save(bool enabled) async {
    _cachedEnabled = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefKey, enabled);
    } catch (_) {
      // Best effort.
    }
  }

  // ── Credentials ───────────────────────────────────────────────────────────

  /// Reads `dev_credentials.json` from the app's asset bundle.
  ///
  /// Returns `null` when the file is missing (not added to assets yet or
  /// intentionally omitted in CI). The UI shows a warning in that case.
  static Future<DevCredentials?> loadCredentials() async {
    try {
      final raw = await rootBundle.loadString('dev_credentials.json');
      final map = jsonDecode(raw) as Map<String, dynamic>;

      DevCredential parse(String key) {
        final section = map[key] as Map<String, dynamic>;
        return DevCredential(
          email: section['email'] as String,
          password: section['password'] as String,
        );
      }

      return DevCredentials(
        citizen: parse('citizen'),
        staff: parse('staff'),
        superAdmin: parse('superAdmin'),
      );
    } catch (_) {
      return null;
    }
  }
}
