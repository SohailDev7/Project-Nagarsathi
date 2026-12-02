import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../../../l10n/app_locale.dart';
import '../../../l10n/app_strings.dart';
import '../../../models/ward_officer.dart';
import '../../../services/admin_officer_service.dart';

/// A toast the view should show after an admin action.
class OfficerActionFeedback {
  const OfficerActionFeedback(
    this.message, {
    this.isError = false,
    this.showAuditAction = false,
    this.reasonLog,
  });

  final String message;
  final bool isError;
  final bool showAuditAction;

  /// When set, the toast offers to annotate this audit entry with a reason.
  final OfficerAuditLog? reasonLog;
}

/// US-08 – App Admin ward officer management state: the roster, the audit
/// trail, filters and every admin write.
class WardOfficerManagementViewModel extends ChangeNotifier {
  WardOfficerManagementViewModel({
    AdminOfficerService? service,
    int initialTab = 0,
  }) : service = service ?? AdminOfficerService(),
       _tabIndex = initialTab;

  final AdminOfficerService service;

  List<WardOfficer> _officers = const [];
  List<OfficerAuditLog> _auditLogs = const [];
  bool _isLoading = true;
  bool _isRefreshing = false;
  bool _isUpdatingReason = false;
  final Set<String> _busyOfficerIds = <String>{};
  int _tabIndex;
  String _query = '';
  String _auditQuery = '';
  int? _wardFilter;
  OfficerStatus? _statusFilter;
  AppStrings? _strings;
  String? _loadError;
  bool _disposed = false;

  List<WardOfficer> get officers => _officers;
  List<OfficerAuditLog> get auditLogs => _auditLogs;
  bool get isLoading => _isLoading;
  bool get isRefreshing => _isRefreshing;
  bool get isUpdatingReason => _isUpdatingReason;
  Set<String> get busyOfficerIds => _busyOfficerIds;
  int get tabIndex => _tabIndex;
  String get query => _query;
  String get auditQuery => _auditQuery;
  int? get wardFilter => _wardFilter;
  OfficerStatus? get statusFilter => _statusFilter;

  /// A load failure the view should surface as a toast, then clear.
  String? get loadError => _loadError;

  void clearLoadError() {
    _loadError = null;
    _notify();
  }

  Set<String> get existingEmails =>
      _officers.map((officer) => officer.email.toLowerCase()).toSet();

  void start(AppStrings strings) {
    _strings = strings;
    loadData();
  }

  AppStrings get _l10n => _strings ?? AppStrings.forLocale(AppLocale.en);

  List<WardOfficer> get filteredOfficers {
    final query = _query.trim().toLowerCase();
    return _officers.where((officer) {
      final matchesQuery =
          query.isEmpty ||
          officer.fullName.toLowerCase().contains(query) ||
          officer.email.toLowerCase().contains(query) ||
          officer.phoneNumber.toLowerCase().contains(query) ||
          officer.wardLabel.toLowerCase().contains(query);
      final matchesWard =
          _wardFilter == null || officer.assignedWard == _wardFilter;
      final matchesStatus =
          _statusFilter == null || officer.status == _statusFilter;
      return matchesQuery && matchesWard && matchesStatus;
    }).toList();
  }

  /// Audit entries matching the search box, newest first.
  List<OfficerAuditLog> get filteredAuditLogs {
    final query = _auditQuery.trim().toLowerCase();
    if (query.isEmpty) return _auditLogs;
    return _auditLogs.where((log) {
      return log.targetOfficerName.toLowerCase().contains(query) ||
          log.actionType.value.toLowerCase().contains(query) ||
          log.reason.toLowerCase().contains(query) ||
          log.adminId.toLowerCase().contains(query) ||
          log.newValue.toLowerCase().contains(query) ||
          (log.previousValue ?? '').toLowerCase().contains(query);
    }).toList();
  }

  bool get hasActiveFilters =>
      _query.trim().isNotEmpty || _wardFilter != null || _statusFilter != null;

  /// The Firebase admin's email when available, otherwise their UID.
  ///
  /// Falls back to the service's mock admin ID in local/widget tests where
  /// Firebase Auth is not initialised or no user is signed in.
  String get adminLabel {
    try {
      final user = FirebaseAuth.instance.currentUser;
      final email = user?.email?.trim();
      if (email != null && email.isNotEmpty) return email;
      final uid = user?.uid.trim();
      if (uid != null && uid.isNotEmpty) return uid;
    } catch (_) {
      // Firebase Auth is not available in local/widget tests.
    }
    return service.adminId;
  }

  void setQuery(String value) {
    if (value == _query) return;
    _query = value;
    _notify();
  }

  void setAuditQuery(String value) {
    if (value == _auditQuery) return;
    _auditQuery = value;
    _notify();
  }

  void setTab(int index) {
    if (index == _tabIndex) return;
    _tabIndex = index;
    _notify();
  }

  void setWardFilter(int? ward) {
    _wardFilter = ward;
    _notify();
  }

  void setStatusFilter(OfficerStatus? status) {
    _statusFilter = status;
    _notify();
  }

  void clearFilters() {
    _query = '';
    _wardFilter = null;
    _statusFilter = null;
    _notify();
  }

  Future<void> loadData() async {
    try {
      final officers = await service.getOfficers();
      final logs = await service.getAuditLogs();
      _officers = officers;
      _auditLogs = logs;
    } catch (error) {
      _loadError = friendlyOfficerErrorMessage(
        error,
        _l10n.couldNotLoadOfficerData,
      );
    } finally {
      _isLoading = false;
      _notify();
    }
  }

  Future<OfficerActionFeedback?> refreshData() async {
    _isRefreshing = true;
    _notify();
    try {
      final officers = await service.getOfficers();
      final logs = await service.getAuditLogs();
      _officers = officers;
      _auditLogs = logs;
      return null;
    } catch (error) {
      return OfficerActionFeedback(
        friendlyOfficerErrorMessage(error, _l10n.couldNotRefreshOfficerData),
        isError: true,
      );
    } finally {
      _isRefreshing = false;
      _notify();
    }
  }

  /// Adds an officer created by the sheet; returns the toast to show.
  Future<OfficerActionFeedback> completeAddOfficer(
    OfficerActionResult result,
  ) async {
    await refreshData();
    final strings = _l10n;
    final message = result.notification.isSent
        ? strings.officerAddedMessage(
            result.officer.fullName,
            result.officer.wardLabel,
            result.notification.message,
          )
        : '${result.officer.fullName} was added to ${result.officer.wardLabel}, '
              'but the invitation email could not be sent. '
              'Temporary password: ${result.officer.tempPassword ?? 'not available'}.';
    return OfficerActionFeedback(
      message,
      showAuditAction: strings.viewAudit.isNotEmpty,
    );
  }

  Future<OfficerActionFeedback?> toggleStatus(WardOfficer officer) async {
    if (_busyOfficerIds.contains(officer.id)) return null;
    _busyOfficerIds.add(officer.id);
    _notify();

    try {
      final result = officer.isActive
          ? await service.suspendOfficer(
              officer.id,
              reason: 'Status toggled by admin',
            )
          : await service.reactivateOfficer(
              officer.id,
              reason: 'Status toggled by admin',
            );
      await refreshData();
      final strings = _l10n;
      return OfficerActionFeedback(
        strings.officerStatusChangedMessage(
          result.officer.fullName,
          result.officer.status.value,
          result.notification.message,
        ),
        showAuditAction: true,
        reasonLog: result.auditLog,
      );
    } catch (error) {
      return OfficerActionFeedback(
        friendlyOfficerErrorMessage(error, _l10n.couldNotUpdateOfficerStatus),
        isError: true,
      );
    } finally {
      _busyOfficerIds.remove(officer.id);
      _notify();
    }
  }

  Future<OfficerActionFeedback?> deleteOfficer(WardOfficer officer) async {
    _busyOfficerIds.add(officer.id);
    _notify();

    try {
      await service.deleteOfficer(
        officer.id,
        reason: 'Officer account deleted by admin.',
      );
      await refreshData();
      return OfficerActionFeedback(
        '${officer.fullName} has been permanently deleted.',
        showAuditAction: true,
      );
    } catch (error) {
      return OfficerActionFeedback(
        friendlyOfficerErrorMessage(error, 'Could not delete the officer.'),
        isError: true,
      );
    } finally {
      _busyOfficerIds.remove(officer.id);
      _notify();
    }
  }

  Future<OfficerActionFeedback?> updateAuditReason(
    OfficerAuditLog log,
    String reason,
  ) async {
    _isUpdatingReason = true;
    _notify();
    try {
      await service.updateAuditLogReason(log.id, reason: reason);
      await refreshData();
      return OfficerActionFeedback(
        _l10n.auditReasonUpdated(log.targetOfficerName),
      );
    } catch (error) {
      return OfficerActionFeedback(
        friendlyOfficerErrorMessage(error, _l10n.couldNotUpdateAuditReason),
        isError: true,
      );
    } finally {
      _isUpdatingReason = false;
      _notify();
    }
  }

  static String _csvCell(Object? value) {
    final text = '${value ?? ''}'.replaceAll('"', '""');
    return '"$text"';
  }

  /// Writes the visible audit rows to a CSV file and opens it, so the report
  /// can be shared or archived outside the app. Returns false on failure.
  Future<bool> exportAuditCsv() async {
    final logs = filteredAuditLogs;
    final buffer = StringBuffer(
      'timestamp,action,officer,previous,new,reason,admin\n',
    );
    for (final log in logs) {
      buffer.writeln(
        [
          log.timestamp.toIso8601String(),
          log.actionType.value,
          log.targetOfficerName,
          log.previousValue ?? '',
          log.newValue,
          log.reason,
          log.adminId,
        ].map(_csvCell).join(','),
      );
    }

    try {
      final directory = await getTemporaryDirectory();
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final file = File('${directory.path}/nagarsathi_audit_$stamp.csv');
      await file.writeAsString(buffer.toString());
      await OpenFilex.open(file.path);
      return true;
    } catch (_) {
      return false;
    }
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Maps Firestore and service failures onto admin-facing copy.
String friendlyOfficerErrorMessage(Object error, String fallback) {
  if (error is FirebaseException) {
    return switch (error.code) {
      'permission-denied' =>
        'You do not have permission to manage ward officers. '
            'Contact a super admin.',
      'unauthenticated' =>
        'Your admin session expired. Sign in again to continue.',
      'unavailable' =>
        'The server is taking too long to respond. Check your connection '
            'and try again.',
      'deadline-exceeded' =>
        'The request timed out. Check your connection and try again.',
      'not-found' => 'That record no longer exists. Refresh and try again.',
      'resource-exhausted' =>
        'Too many requests right now. Wait a moment and try again.',
      _ => fallback,
    };
  }

  if (error is AdminOfficerException) {
    final message = error.message.trim();
    if (message.isEmpty) return fallback;

    final lower = message.toLowerCase();
    if (lower.contains('permission-denied') ||
        lower.contains('insufficient permissions') ||
        lower.contains('missing or insufficient')) {
      return 'You do not have permission to manage ward officers. '
          'Contact a super admin.';
    }
    if (lower.contains('unauthenticated') || lower.contains('not signed in')) {
      return 'Your admin session expired. Sign in again to continue.';
    }
    if (lower.contains('unavailable') || lower.contains('network')) {
      return 'No connection. Check your internet and try again.';
    }
    if (lower.contains('firebase is not configured')) {
      return 'Firebase is not configured for this build.';
    }
    if (message.startsWith('[')) return fallback;
    return message;
  }

  return fallback;
}
