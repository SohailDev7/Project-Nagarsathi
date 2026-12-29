import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Remembers a citizen's answer to "Is this issue satisfactorily resolved?"
/// on this device (US-39), one answer per report.
class ResolutionFeedbackService {
  ResolutionFeedbackService({Future<SharedPreferences> Function()? prefs})
    : _prefs = prefs ?? SharedPreferences.getInstance;

  static final ResolutionFeedbackService instance =
      ResolutionFeedbackService();

  /// SharedPreferences key holding every report's rating on this device.
  static const storageKey = 'resolution_feedback_v1';

  final Future<SharedPreferences> Function() _prefs;

  /// True when the citizen said the issue was resolved well, false when not,
  /// and null when this report has no answer yet.
  Future<bool?> loadRating(String reportId) async {
    final id = reportId.trim();
    if (id.isEmpty) return null;
    try {
      final prefs = await _prefs();
      final raw = prefs.getString(storageKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final entry = decoded[id];
      if (entry is! Map) return null;
      final value = entry['satisfied'];
      return value is bool ? value : null;
    } catch (_) {
      return null;
    }
  }

  /// Stores the citizen's answer for [reportId].
  Future<void> saveRating(String reportId, {required bool satisfied}) async {
    final id = reportId.trim();
    if (id.isEmpty) return;
    try {
      final prefs = await _prefs();
      var all = <String, dynamic>{};
      final raw = prefs.getString(storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) all = Map<String, dynamic>.from(decoded);
      }
      all[id] = {
        'satisfied': satisfied,
        'ratedAt': DateTime.now().toUtc().toIso8601String(),
      };
      await prefs.setString(storageKey, jsonEncode(all));
    } catch (_) {
      // A full disk must not block the citizen from giving feedback.
    }
  }
}
