import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import 'firebase_bootstrap.dart';
import 'report_service.dart';

import 'session_service.dart';

import '../model/emergency_alert.dart';
import '../view/emergency_alert_modal.dart';
import '../widgets/ns_route.dart';
import 'emergency_siren.dart';

typedef EmergencyAlertScreenBuilder =
    Widget Function(EmergencyAlertPayload payload);

/// Cancels the Android notification for a closed alert.
typedef EmergencyAlertNotificationCanceller =
    Future<void> Function(String reportId);

/// Routes an emergency alert to the responder modal (US-38).
///
/// Only an active ward officer home or field worker home marks this
/// coordinator ready, so a responder tap opens the emergency modal on top of
/// the correct workspace. A cold-start tap waits until the responder screen is
/// ready, and then opens exactly once. Citizen screens never mark it ready.
class EmergencyAlertCoordinator {
  EmergencyAlertCoordinator({
    EmergencyAlertScreenBuilder? screenBuilder,
    EmergencySiren? siren,
    SessionService? sessionService,
    this.onAlertClosed,
  }) : _screenBuilder = screenBuilder ?? _defaultScreen,
       _siren = siren ?? JustAudioEmergencySiren(),
       sessionService = sessionService ?? const SessionService();

  static final EmergencyAlertCoordinator instance =
      EmergencyAlertCoordinator();

  EmergencyAlertScreenBuilder _screenBuilder;
  final EmergencySiren _siren;
  final SessionService sessionService;

  /// Removes the matching notification when the user closes an alert.
  EmergencyAlertNotificationCanceller? onAlertClosed;

  String? _responderUid;
  String? _intendedResponderUid;

  GlobalKey<NavigatorState>? _navigatorKey;
  bool _responderReady = false;
  bool _appLockActive = false;
  bool _flushScheduled = false;
  EmergencyAlertPayload? _pending;
  String? _presentingReportId;

  bool get isReady => _responderReady;

  bool get isAppLockActive => _appLockActive;

  bool get isShowingAlert => _presentingReportId != null;

  EmergencyAlertPayload? get pendingPayload => _pending;

  bool get _canOpen => _responderReady && !_appLockActive;

  /// Replaces the alert screen builder (used by tests only).
  @visibleForTesting
  set screenBuilder(EmergencyAlertScreenBuilder builder) {
    _screenBuilder = builder;
  }

  /// Gives the coordinator the app navigator. Safe to call before Firebase or
  /// the responder home is ready.
  void attach(GlobalKey<NavigatorState> navigatorKey) {
    _navigatorKey = navigatorKey;
  }

  /// Called when a ward officer or field worker workspace is mounted.
  ///
  /// [responderUid] is the Firebase uid of the signed-in responder. A change
  /// of uid means an account switch, so any pending alert from the previous
  /// account is discarded.
  void markResponderReady({String? responderUid}) {
    String? uid = responderUid;
    if (uid == null) {
      try {
        uid = FirebaseAuth.instance.currentUser?.uid;
      } catch (_) {
        uid = null;
      }
    }
    if (_responderUid != null && uid != null && uid != _responderUid) {
      final oldUid = _responderUid;
      unawaited(sessionService.clearPendingEmergencyReportId(oldUid!));
      // An account switch drops the previous account's queued alert.
      unawaited(sessionService.clearPendingEmergencyReportIdGlobal());
      _pending = null;
    }
    if (uid != null) {
      _responderUid = uid;
      unawaited(sessionService.saveLastResponderUid(uid));
    }
    _responderReady = true;
    unawaited(_restoreAndFlush());
  }

  Future<void> _restoreAndFlush() async {
    if (_pending == null) {
      EmergencyAlertPayload? restored;
      if (_responderUid != null) {
        restored = await _parseStoredPayload(
          await sessionService.loadPendingEmergencyPayload(_responderUid!),
        );
      }
      restored ??= await _parseStoredPayload(
        await sessionService.loadPendingEmergencyPayloadGlobal(),
      );
      if (restored == null) {
        String? reportId;
        if (_responderUid != null) {
          reportId = await sessionService.loadPendingEmergencyReportId(
            _responderUid!,
          );
        }
        reportId ??= await sessionService.loadPendingEmergencyReportIdGlobal();
        if (reportId != null && reportId.isNotEmpty) {
          restored = EmergencyAlertPayload(reportId: reportId);
        }
      }
      if (restored != null) {
        // Account isolation: a pending alert may only reopen for the responder
        // it was intended for. A different signed-in account must never see it.
        String? intended = _intendedResponderUid;
        intended ??= await sessionService
            .loadPendingEmergencyResponderUidGlobal();
        intended ??= await sessionService.loadLastResponderUid();
        if (intended != null &&
            intended.isNotEmpty &&
            _responderUid != null &&
            intended != _responderUid) {
          // Leave the alert for its intended responder; this account must not
          // see it or delete it.
          restored = null;
        } else {
          // Do not restore an alert whose report has already reached a terminal
          // state (resolved/rejected/cancelled). Clear its persisted state so it
          // cannot reappear after an app restart, while keeping valid alerts.
          var skip = false;
          if (FirebaseBootstrap.isReady) {
            try {
              final report = await ReportService.instance.fetchReport(
                restored.reportId,
              );
              if (report != null && report.isTerminal) skip = true;
            } catch (_) {
              // Keep the restored alert if the status cannot be checked.
            }
          }
          if (skip) {
            if (_responderUid != null) {
              await sessionService.clearPendingEmergencyReportId(_responderUid!);
            }
            await sessionService.clearPendingEmergencyReportIdGlobal();
            restored = null;
          } else {
            _pending = restored;
          }
        }
        if (restored != null && _responderUid != null) {
          _intendedResponderUid = _responderUid;
          final payload = jsonEncode(restored.toJson());
          unawaited(
            sessionService.savePendingEmergencyReportId(
              _responderUid!,
              restored.reportId,
            ),
          );
          unawaited(
            sessionService.savePendingEmergencyPayload(_responderUid!, payload),
          );
          unawaited(
            sessionService.savePendingEmergencyResponderUidGlobal(
              _responderUid!,
            ),
          );
          unawaited(sessionService.saveLastResponderUid(_responderUid!));
          unawaited(sessionService.clearPendingEmergencyReportIdGlobal());
          // The alert is now owned by this signed-in account.
          _intendedResponderUid = null;
          unawaited(
            sessionService.clearPendingEmergencyResponderUidGlobal(),
          );
        }
      }
    }
    _scheduleFlush();
  }

  Future<EmergencyAlertPayload?> _parseStoredPayload(String? raw) async {
    final text = raw?.trim() ?? '';
    if (text.isEmpty) return null;
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map) return null;
      return EmergencyAlertPayload.tryParseData(
        Map<String, dynamic>.from(decoded),
      );
    } catch (_) {
      return null;
    }
  }

  /// Called when the responder workspace is gone (sign-out or another role).
  ///
  /// The pending alert is kept so a tap that arrived just before sign-out can
  /// still be handled by the next responder session on this device. Call
  /// [clearPending] explicitly on sign-out or account switch to drop it.
  void markResponderNotReady() {
    _responderReady = false;
  }

  /// Drops any queued or persisted pending alert. Call on sign-out or account
  /// switch so a stale alert cannot open for another account.
  Future<void> clearPending() async {
    _pending = null;
    final uid = _responderUid;
    String? intended = _intendedResponderUid;
    intended ??= await sessionService.loadPendingEmergencyResponderUidGlobal();
    if (uid != null && uid.isNotEmpty) {
      if (intended == null || intended == uid) {
        _intendedResponderUid = uid;
        await sessionService.savePendingEmergencyResponderUidGlobal(uid);
      }
      await sessionService.saveLastResponderUid(uid);
      await sessionService.clearPendingEmergencyReportId(uid);
    }
    // Drop a queued alert only for the account that owns it. A different
    // account logging out must not delete another responder's pending alert.
    if (intended == null || intended == uid) {
      await sessionService.clearPendingEmergencyReportIdGlobal();
    }
    _responderUid = null;
  }

  /// Drops a pending or open alert for one report that is no longer active
  /// (resolved, rejected or otherwise terminal). Persisted state for that
  /// report is cleared without touching valid emergency history.
  void dismissRejectedReport(String reportId) {
    final id = reportId.trim();
    if (id.isEmpty) return;
    if (_pending?.reportId == id) {
      _pending = null;
      unawaited(_clearPersisted());
    }
    if (_presentingReportId == id) {
      _navigatorKey?.currentState?.maybePop();
    }
  }

  /// Alias kept for callers that describe the action generically.
  void dismissReportIfInactive(String reportId) =>
      dismissRejectedReport(reportId);

  /// Alias kept for callers that describe the action generically.
  void clearPendingForReport(String reportId) =>
      dismissRejectedReport(reportId);

  /// Alias kept for callers that describe the action generically.
  void dismissReport(String reportId) => dismissRejectedReport(reportId);

  /// Called by the app-lock gate while the lock screen is visible. A pending
  /// alert waits until the lock screen closes, then opens exactly once.
  void setAppLockActive(bool active) {
    if (_appLockActive == active) return;
    _appLockActive = active;
    if (!active) _scheduleFlush();
  }

  /// Handles one incoming alert or notification tap. Returns false only for a
  /// missing payload.
  bool handleAlert(EmergencyAlertPayload? payload) {
    if (payload == null || payload.reportId.isEmpty) return false;
    if (_presentingReportId != null) {
      if (_presentingReportId == payload.reportId) return true;
      // Do not stack two alert routes. Show the next alert after this one
      // closes, and keep it persisted in case the app restarts first.
      if (_pending?.reportId != payload.reportId) {
        _pending = payload;
      }
      _persistPending(payload);
      return true;
    }
    if (_pending?.reportId == payload.reportId) {
      // A repeated delivery or tap for the same report must not create a
      // duplicate queued alert.
      _persistPending(payload);
      unawaited(_persistIntendedResponderUid());
      if (_canOpen) _scheduleFlush();
      return true;
    }
    if (!_canOpen) {
      // The responder screen or navigator is not ready yet (including when
      // the responder is logged out). Queue the alert and retry until it can
      // open, so an early FCM delivery or a tap that arrives before readiness
      // is not silently dropped. The alert stays persisted for login restore.
      _pending = payload;
      _persistPending(payload);
      unawaited(_persistIntendedResponderUid());
      _scheduleFlush();
      return true;
    }
    if (!_open(payload)) {
      _pending = payload;
      _persistPending(payload);
      unawaited(_persistIntendedResponderUid());
      _scheduleFlush();
    }
    return true;
  }

  Future<void> _persistIntendedResponderUid() async {
    var uid = _intendedResponderUid;
    if (uid == null || uid.isEmpty) {
      uid = await sessionService.loadPendingEmergencyResponderUidGlobal();
    }
    if (uid == null || uid.isEmpty) {
      uid = await sessionService.loadLastResponderUid();
    }
    if (uid != null && uid.isNotEmpty) {
      _intendedResponderUid = uid;
      await sessionService.savePendingEmergencyResponderUidGlobal(uid);
    }
  }

  void _persistPending(EmergencyAlertPayload payload) {
    final encoded = jsonEncode(payload.toJson());
    if (_responderUid != null) {
      unawaited(
        sessionService.savePendingEmergencyReportId(
          _responderUid!,
          payload.reportId,
        ),
      );
      unawaited(
        sessionService.savePendingEmergencyPayload(_responderUid!, encoded),
      );
    } else {
      unawaited(
        sessionService.savePendingEmergencyReportIdGlobal(payload.reportId),
      );
      unawaited(
        sessionService.savePendingEmergencyPayloadGlobal(encoded),
      );
    }
  }

  Future<void> _clearPersisted() async {
    if (_responderUid != null) {
      await sessionService.clearPendingEmergencyReportId(_responderUid!);
    }
    await sessionService.clearPendingEmergencyReportIdGlobal();
  }

  /// Opens a queued alert after the current frame, so a restore that runs
  /// during startup or a route transition never pushes while the navigator is
  /// busy.
  void _scheduleFlush() {
    if (_flushScheduled) return;
    _flushScheduled = true;
    // Push in the next frame callback, so startup restore and route
    // transitions never push while the navigator is locked.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _flushScheduled = false;
      _flushPending();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _flushPending() {
    if (_pending == null) return;
    if (!_canOpen) return;
    final pending = _pending;
    if (pending == null) return;
    _pending = null;
    if (!_open(pending)) {
      _pending ??= pending;
      if (_navigatorKey != null) _scheduleFlush();
    }
  }

  Future<void> _onAlertRouteClosed(EmergencyAlertPayload payload) async {
    // Keep the current alert marked as presenting until storage cleanup ends.
    // A new alert that arrives now waits in [_pending] instead of racing the
    // clear.
    try {
      await onAlertClosed?.call(payload.reportId);
    } catch (_) {
      // The notification may already be gone.
    }
    await _clearPersisted();
    if (_presentingReportId == payload.reportId) {
      _presentingReportId = null;
    }
    _scheduleFlush();
  }

  bool _open(EmergencyAlertPayload payload) {
    final navigator = _navigatorKey?.currentState;
    if (navigator == null) return false;
    if (_presentingReportId == payload.reportId) return true;

    _presentingReportId = payload.reportId;
    // Keep the alert persisted while it is open. If Android kills the app
    // before the user dismisses it, the next launch restores the same alert.
    _persistPending(payload);
    unawaited(_siren.start());
    try {
      final route = NsPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => _screenBuilder(payload),
      );
      unawaited(
        navigator.push(route).whenComplete(() {
          if (_presentingReportId != payload.reportId) return;
          unawaited(_siren.stop());
          unawaited(_onAlertRouteClosed(payload));
        }),
      );
      return true;
    } catch (_) {
      _presentingReportId = null;
      unawaited(_siren.stop());
      return false;
    }
  }

  static Widget _defaultScreen(EmergencyAlertPayload payload) {
    return EmergencyAlertModal(alert: payload);
  }
}
