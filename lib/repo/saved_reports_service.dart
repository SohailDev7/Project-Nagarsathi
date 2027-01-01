import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../model/app_notification.dart';
import '../model/civic_report.dart';
import '../model/ward_triage_decision.dart';
import 'notification_store.dart';
import 'push_service.dart';

/// Reports a citizen saved to follow, kept on this phone per account.
///
/// Saving a report stores its current status. When the feed later sees a
/// different status for a saved report, the citizen gets an in-app
/// notification (and a banner when push is on) with the new status, and the
/// ward's reason when the report was rejected.
class SavedReportsService extends ChangeNotifier {
  SavedReportsService._();

  static final SavedReportsService instance = SavedReportsService._();

  /// SharedPreferences key holding every account's saved lists on this phone.
  static const String storageKey = 'saved_reports_v1';

  String? _uid;
  bool _loaded = false;
  Set<String> _ids = <String>{};
  Map<String, String> _statuses = <String, String>{};

  Set<String> get savedIds => Set<String>.unmodifiable(_ids);

  bool isSaved(String reportId) => _ids.contains(reportId);

  /// Loads the saved list of [uid]. An account change swaps the list.
  Future<void> bind(String? uid) async {
    if (uid == _uid && _loaded) return;
    _uid = uid;
    _loaded = true;
    _ids = <String>{};
    _statuses = <String, String>{};
    if (uid != null && uid.trim().isNotEmpty) {
      final all = await _readAll();
      final entry = all[uid];
      final rawIds = entry?['ids'];
      if (rawIds is List) {
        _ids = {
          for (final item in rawIds)
            if (item is String && item.trim().isNotEmpty) item.trim(),
        };
      }
      final rawStatuses = entry?['statuses'];
      if (rawStatuses is Map) {
        _statuses = {
          for (final item in rawStatuses.entries)
            if (item.key is String && item.value is String)
              item.key as String: item.value as String,
        };
      }
    }
    notifyListeners();
  }

  /// Saves or unsaves one report. [status] is its status at the moment of the
  /// tap, so only later changes raise a notification.
  Future<void> toggle(String reportId, {String? status}) async {
    if (_uid == null || _uid!.trim().isEmpty) return;
    final next = Set<String>.of(_ids);
    if (next.contains(reportId)) {
      next.remove(reportId);
      _statuses.remove(reportId);
    } else {
      next.add(reportId);
      if (status != null && status.trim().isNotEmpty) {
        _statuses[reportId] = status.trim();
      }
    }
    _ids = next;
    notifyListeners();
    await _prefsWrite();
  }

  /// Removes one report from the saved list without needing its status.
  Future<void> remove(String reportId) async {
    if (!_ids.contains(reportId)) return;
    _ids = Set<String>.of(_ids)..remove(reportId);
    _statuses.remove(reportId);
    notifyListeners();
    await _prefsWrite();
  }

  /// Compares the current status of saved reports with the stored one. A
  /// changed status raises an in-app bell row and, when push is on, a banner.
  /// Call it with a fresh list of reports from the feed.
  Future<void> syncStatuses(String? uid, List<SubmittedReport> reports) async {
    await bind(uid);
    if (_uid == null || _ids.isEmpty) return;

    var changed = false;
    for (final report in reports) {
      if (!_ids.contains(report.id)) continue;
      final previous = _statuses[report.id];
      if (previous == null) {
        _statuses[report.id] = report.status;
        changed = true;
        continue;
      }
      if (previous == report.status) continue;
      _statuses[report.id] = report.status;
      changed = true;
      await _notifyStatusChange(report);
    }
    if (changed) {
      notifyListeners();
      await _prefsWrite();
    }
  }

  Future<void> _notifyStatusChange(SubmittedReport report) async {
    final rejection = report.isRejected ? _rejectionInfo(report) : null;
    final statusLabel = _statusLabel(report.status);
    final body = rejection != null
        ? 'Report ${report.trackingCode} was rejected. '
              'Reason: ${rejection.label}'
              '${rejection.detail.isEmpty ? '' : '. ${rejection.detail}'}'
        : 'Report ${report.trackingCode} is now $statusLabel.';
    final notification = AppNotification(
      id:
          'saved_${report.id}_${report.status}_'
          '${DateTime.now().millisecondsSinceEpoch}',
      type: _notificationType(report.status),
      title: 'Saved report updated',
      body: body,
      createdAt: DateTime.now(),
      reportId: report.id,
    );
    try {
      await NotificationStore.instance.add(notification);
    } catch (_) {}

    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(pushEnabledKey) ?? true) {
        await PushService.instance.showBanner(notification);
      }
    } catch (_) {
      // A missing banner never blocks the status update.
    }
  }

  static AppNotificationType _notificationType(String status) {
    return switch (status) {
      SubmittedReport.statusRejected => AppNotificationType.rejected,
      SubmittedReport.statusAccepted => AppNotificationType.accepted,
      SubmittedReport.statusResolved => AppNotificationType.resolved,
      _ => AppNotificationType.general,
    };
  }

  static String _statusLabel(String status) {
    return switch (status) {
      SubmittedReport.statusPending => 'Pending',
      SubmittedReport.statusReported => 'Reported',
      SubmittedReport.statusUnderReview => 'Under review',
      SubmittedReport.statusAccepted => 'Accepted',
      SubmittedReport.statusAssigned => 'Assigned',
      SubmittedReport.statusInProgress => 'In progress',
      SubmittedReport.statusResolved => 'Resolved',
      SubmittedReport.statusDisputed => 'Disputed / Re-opened',
      SubmittedReport.statusRejected => 'Rejected',
      SubmittedReport.statusCancelled => 'Cancelled',
      _ => 'Updated',
    };
  }

  static ({String label, String detail}) _rejectionInfo(
    SubmittedReport report,
  ) {
    final reason = TriageRejectionReason.tryFromWire(report.rejectionReason);
    final note = report.rejectionNote?.trim() ?? '';
    return (
      label: reason?.label ?? 'No reason recorded',
      detail: note.isNotEmpty ? note : (reason?.citizenMessage ?? ''),
    );
  }

  Future<Map<String, Map<String, dynamic>>> _readAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw == null || raw.isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final result = <String, Map<String, dynamic>>{};
      for (final entry in decoded.entries) {
        if (entry.key is String && entry.value is Map) {
          result[entry.key as String] = Map<String, dynamic>.from(
            entry.value as Map,
          );
        }
      }
      return result;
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
      all[uid] = <String, dynamic>{
        'ids': _ids.toList()..sort(),
        'statuses': _statuses,
      };
      await prefs.setString(storageKey, jsonEncode(all));
    } catch (_) {
      // Losing the saved list on a full disk must not break the feed.
    }
  }

  /// Clears the in-memory list so a test starts clean.
  @visibleForTesting
  void resetForTest() {
    _uid = null;
    _loaded = false;
    _ids = <String>{};
    _statuses = <String, String>{};
    notifyListeners();
  }
}
