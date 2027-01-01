import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Result of turning "Notify me" on or off for one report.
enum ReportWatchStatus { watching, stopped, signedOut, failed }

/// Reports a citizen follows with "Notify me", kept on this phone per account.
///
/// The follow itself lives on the server at `reports/{id}/watchers/{uid}`, so
/// the ward's progress push still arrives when the app is closed. This service
/// stores only the report ids on the phone, to show the right menu label, and
/// asks the trusted worker to change the server row.
class ReportWatchService extends ChangeNotifier {
  ReportWatchService._();

  static final ReportWatchService instance = ReportWatchService._();

  /// SharedPreferences key holding every account's followed reports on this
  /// phone.
  static const String storageKey = 'report_watch_v1';

  static const String defaultEndpoint = String.fromEnvironment(
    'CENTRAL_WORKER_URL',
    defaultValue: 'https://nagarsathi-central.sohailk2064.workers.dev',
  );

  String? _uid;
  bool _loaded = false;
  Set<String> _ids = <String>{};

  Set<String> get watchedIds => Set<String>.unmodifiable(_ids);

  bool isWatching(String reportId) => _ids.contains(reportId);

  String get _base => defaultEndpoint.trim().replaceAll(RegExp(r'/+$'), '');

  /// Loads the followed list of [uid]. An account change swaps the list.
  Future<void> bind(String? uid) async {
    if (uid == _uid && _loaded) return;
    _uid = uid;
    _loaded = true;
    _ids = <String>{};
    if (uid != null && uid.trim().isNotEmpty) {
      final all = await _readAll();
      final rawIds = all[uid];
      if (rawIds is List) {
        _ids = {
          for (final item in rawIds)
            if (item is String && item.trim().isNotEmpty) item.trim(),
        };
      }
    }
    notifyListeners();
  }

  /// Turns "Notify me" on or off for one report. The server row is written
  /// first; the phone list changes only after the worker accepts it.
  Future<ReportWatchStatus> setWatching(
    String reportId, {
    required bool notify,
  }) async {
    String? token;
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return ReportWatchStatus.signedOut;
      token = await user.getIdToken();
      if (_uid == null || _uid!.trim().isEmpty) _uid = user.uid;
    } catch (_) {
      return ReportWatchStatus.signedOut;
    }
    if (token == null || token.isEmpty) return ReportWatchStatus.signedOut;

    final http.Response response;
    try {
      response = await http
          .post(
            Uri.parse('$_base/reports/notify'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({'reportId': reportId, 'notify': notify}),
          )
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      return ReportWatchStatus.failed;
    }
    if (response.statusCode != 200) {
      debugPrint(
        'Notify worker refused $reportId: ${response.statusCode} '
        '${response.body}',
      );
      return ReportWatchStatus.failed;
    }

    final next = Set<String>.of(_ids);
    if (notify) {
      next.add(reportId);
    } else {
      next.remove(reportId);
    }
    _ids = next;
    notifyListeners();
    await _prefsWrite();
    return notify ? ReportWatchStatus.watching : ReportWatchStatus.stopped;
  }

  Future<Map<String, dynamic>> _readAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw == null || raw.isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return Map<String, dynamic>.from(decoded);
    } catch (_) {
      return {};
    }
  }

  Future<void> _prefsWrite() async {
    final uid = _uid;
    if (uid == null || uid.trim().isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final all = await _readAll();
      all[uid] = _ids.toList()..sort();
      await prefs.setString(storageKey, jsonEncode(all));
    } catch (_) {
      // Losing the list on a full disk must not break the feed.
    }
  }

  /// Clears the in-memory list so a test starts clean.
  @visibleForTesting
  void resetForTest() {
    _uid = null;
    _loaded = false;
    _ids = <String>{};
    notifyListeners();
  }
}
