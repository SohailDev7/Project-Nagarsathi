import 'package:material_ui/material_ui.dart';

import '../model/app_notification.dart';
import '../view/report_timeline_screen.dart';
import '../widgets/ns_route.dart';

typedef ReportNotificationScreenBuilder =
    Widget Function(ReportNotificationPayload payload);

/// Routes a report notification tap to the correct report timeline (US-27).
///
/// A tap can arrive before the navigator, Firebase or the citizen session is
/// ready (for example on a cold start). In that case the payload is stored and
/// opened once [markReady] is called from the signed-in citizen home. Staff
/// screens never call [markReady], so a citizen push cannot open staff screens.
/// Every push opens the public report timeline, which is also readable by the
/// report owner and by any signed-in citizen under US-26 rules.
class ReportNotificationCoordinator {
  ReportNotificationCoordinator({ReportNotificationScreenBuilder? screenBuilder})
    : _screenBuilder = screenBuilder ?? _defaultScreen;

  static final ReportNotificationCoordinator instance =
      ReportNotificationCoordinator();

  ReportNotificationScreenBuilder _screenBuilder;

  GlobalKey<NavigatorState>? _navigatorKey;
  bool _ready = false;
  bool _appLockActive = false;
  ReportNotificationPayload? _pending;

  bool get isReady => _ready;

  bool get isAppLockActive => _appLockActive;

  bool get _canOpen => _ready && !_appLockActive;

  ReportNotificationPayload? get pendingPayload => _pending;

  /// Replaces the timeline builder (used by tests only).
  @visibleForTesting
  set screenBuilder(ReportNotificationScreenBuilder builder) {
    _screenBuilder = builder;
  }

  /// Gives the coordinator the app navigator. Safe to call before Firebase or
  /// the signed-in home is ready.
  void attach(GlobalKey<NavigatorState> navigatorKey) {
    _navigatorKey = navigatorKey;
  }

  /// Called after the citizen home is mounted, Firebase is initialized, the
  /// user is signed in and the email-verification gate is cleared.
  /// Opens a stored tap once the app lock is not active.
  void markReady() {
    _ready = true;
    _flushPending();
  }

  /// Called when the citizen home is gone (sign-out, unresolved auth, staff
  /// screens, email verification).
  void markNotReady() {
    _ready = false;
  }

  /// Called by the app-lock gate while the lock screen is visible. A pending
  /// tap waits until the lock screen closes, then opens exactly once.
  void setAppLockActive(bool active) {
    if (_appLockActive == active) return;
    _appLockActive = active;
    if (!active) _flushPending();
  }

  /// Handles one tap. Returns false for a missing or malformed payload, so the
  /// caller can show a quiet message. Returns true when the tap is accepted,
  /// even if it waits for the gates to clear.
  bool handleTap(ReportNotificationPayload? payload) {
    if (payload == null || payload.reportId.isEmpty) return false;
    if (!_canOpen) {
      _pending = payload;
      return true;
    }
    if (!_open(payload)) {
      _pending = payload;
    }
    return true;
  }

  void _flushPending() {
    if (!_canOpen) return;
    final pending = _pending;
    if (pending == null) return;
    // Take the pending tap before pushing. A second flush or markReady call
    // then finds nothing and cannot open the same report twice.
    _pending = null;
    if (!_open(pending) && _pending == null) {
      _pending = pending;
    }
  }

  /// Handles the payload stored on a local foreground notification.
  bool handleLocalPayload(String? payload) =>
      handleTap(ReportNotificationPayload.tryParseLocalPayload(payload));

  bool _open(ReportNotificationPayload payload) {
    final navigator = _navigatorKey?.currentState;
    if (navigator == null) return false;
    try {
      navigator.push(
        NsPageRoute<void>(builder: (_) => _screenBuilder(payload)),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  static Widget _defaultScreen(ReportNotificationPayload payload) {
    return ReportTimelineScreen(
      reportId: payload.reportId,
      initialTitle: payload.title,
      initialTrackingCode: payload.trackingCode,
      focusCommentId: payload.commentId,
    );
  }
}
