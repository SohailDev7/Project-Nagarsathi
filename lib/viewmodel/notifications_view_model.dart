import 'dart:async';

import 'package:flutter/foundation.dart';

import '../model/app_notification.dart';
import '../repo/moderation_service.dart';
import '../repo/notification_history_service.dart';

/// Loads and updates the signed-in citizen's own notification history.
class NotificationsViewModel extends ChangeNotifier {
  NotificationsViewModel({
    NotificationHistoryService? service,
    this.providedUid,
    Stream<List<ReportNotification>>? stream,
    ModerationService? moderationService,
  }) : _service = service ?? const NotificationHistoryService(),
       _streamOverride = stream,
       _moderation = moderationService ?? ModerationService.instance;

  final NotificationHistoryService _service;
  final ModerationService _moderation;
  final String? providedUid;
  final Stream<List<ReportNotification>>? _streamOverride;

  StreamSubscription<List<ReportNotification>>? _subscription;
  List<ReportNotification> _items = const [];
  bool _loading = true;
  bool _started = false;
  bool _disposed = false;
  String? _loadError;
  String? _actionError;

  List<ReportNotification> get notifications => List.unmodifiable(_items);

  bool get loading => _loading;

  String? get loadError => _loadError;

  String? get actionError => _actionError;

  bool get isUnauthenticated => _loadError == unauthenticatedError;

  static const String unauthenticatedError = 'unauthenticated';
  static const String loadFailedError = 'load_failed';
  static const String actionFailedError = 'action_failed';

  int get unreadCount => _items.where((item) => item.isUnread).length;

  bool get hasUnread => unreadCount > 0;

  /// The signed-in uid, or null when there is no citizen session.
  String? get uid {
    final explicit = providedUid;
    if (explicit != null) return explicit;
    return NotificationHistoryService.currentUid();
  }

  /// Starts listening once; repeated calls are ignored.
  void start() {
    if (_started) return;
    _started = true;
    _listen();
  }

  /// Retries after a load error.
  void retry() {
    _actionError = null;
    _listen();
  }

  void clearActionError() {
    if (_actionError == null) return;
    _actionError = null;
    _notify();
  }

  void _listen() {
    _subscription?.cancel();
    _loading = true;
    _loadError = null;
    _notify();

    final currentUid = uid;
    if (_streamOverride == null && (currentUid == null || currentUid.isEmpty)) {
      _loading = false;
      _loadError = unauthenticatedError;
      _notify();
      return;
    }

    final stream =
        _streamOverride ?? _service.watch(currentUid!);
    _subscription = stream.listen(
      (items) {
        if (_disposed) return;
        _items = List<ReportNotification>.from(items);
        _loading = false;
        _loadError = null;
        _notify();
      },
      onError: (Object _) {
        if (_disposed) return;
        _loading = false;
        _loadError = loadFailedError;
        _notify();
      },
    );
  }

  /// Marks one notification read. The UI updates at once; on failure the row
  /// goes back to unread so the user can try again.
  Future<bool> markRead(String notificationId) async {
    final index = _items.indexWhere((item) => item.id == notificationId);
    if (index < 0) return false;
    if (_items[index].read) return true;

    final currentUid = uid;
    if (currentUid == null || currentUid.isEmpty) return false;

    _actionError = null;
    final updated = List<ReportNotification>.from(_items);
    updated[index] = updated[index].copyWith(read: true);
    _items = updated;
    _notify();

    try {
      await _service.markRead(currentUid, notificationId);
      return true;
    } catch (_) {
      final rolledBack = List<ReportNotification>.from(_items);
      final rollbackIndex = rolledBack.indexWhere(
        (item) => item.id == notificationId,
      );
      if (rollbackIndex >= 0) {
        rolledBack[rollbackIndex] = rolledBack[rollbackIndex].copyWith(
          read: false,
        );
        _items = rolledBack;
      }
      _actionError = actionFailedError;
      _notify();
      return false;
    }
  }

  /// Marks every unread notification read. On failure the previous read states
  /// come back.
  Future<bool> markAllRead() async {
    if (!hasUnread) return true;
    final currentUid = uid;
    if (currentUid == null || currentUid.isEmpty) return false;

    _actionError = null;
    final previous = _items;
    _items = _items
        .map((item) => item.read ? item : item.copyWith(read: true))
        .toList(growable: false);
    _notify();

    try {
      await _service.markAllRead(currentUid);
      return true;
    } catch (_) {
      _items = previous;
      _actionError = actionFailedError;
      _notify();
      return false;
    }
  }

  /// Sends a dispute for a moderation warning from the bell.
  ///
  /// The worker marks the report and the warning row `pending`; the live bell
  /// stream then shows the new state without a manual refresh.
  Future<bool> disputeFlag(
    String reportId, {
    String reason = 'other',
    String? message,
  }) async {
    if (reportId.trim().isEmpty) return false;
    _actionError = null;
    try {
      await _moderation.dispute(
        reportId: reportId,
        reason: reason,
        message: message,
      );
      return true;
    } catch (_) {
      _actionError = actionFailedError;
      _notify();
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
    _subscription?.cancel();
    _subscription = null;
    super.dispose();
  }
}
