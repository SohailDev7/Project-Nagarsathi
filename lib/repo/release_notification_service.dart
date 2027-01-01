import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../model/app_notification.dart';
import '../model/app_update.dart';
import '../model/emergency_alert.dart';
import 'emergency_alert_coordinator.dart';
import 'firebase_bootstrap.dart';
import 'notification_store.dart';

/// Small notification icon that exists in `res/drawable`. The plugin resolves
/// notification icons as drawable resources, not as launcher mipmap aliases.
const String notificationIconName = 'ic_stat_notification';

/// Handles push and local notifications when a new GitHub release is published.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await FirebaseBootstrap.initialize();
  if (!ReleaseNotificationService.isReleaseMessage(message.data)) return;

  // Messages that include a `notification` block are displayed natively by FCM
  // while backgrounded; only render locally for data-only push payloads.
  if (message.notification != null) return;

  final copy = ReleaseNotificationService.copyFromRemoteMessage(message);
  await ReleaseNotificationService.instance.addToBell(copy);
  await ReleaseNotificationService.instance.showLocalReleaseNotification(
    title: copy.title,
    body: copy.body,
    version: copy.version,
    background: true,
  );
}

class ReleaseNotificationCopy {
  const ReleaseNotificationCopy({
    required this.title,
    required this.body,
    required this.version,
  });

  final String title;
  final String body;
  final String version;
}

class ReleaseNotificationService {
  ReleaseNotificationService._();

  static final ReleaseNotificationService instance =
      ReleaseNotificationService._();

  static const String updatesTopic = 'app_updates';
  static const String channelId = 'app_updates';
  static const String channelName = 'App Updates';
  static const String channelDescription =
      'Notifies you when a new NagarSathi release is published on GitHub.';
  static const String payloadPrefix = 'github_release';

  static const AndroidNotificationChannel updatesChannel =
      AndroidNotificationChannel(
        channelId,
        channelName,
        description: channelDescription,
        importance: Importance.high,
        playSound: true,
        enableVibration: true,
      );

  static const AndroidNotificationDetails _androidDetails =
      AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDescription,
        importance: Importance.high,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
        icon: notificationIconName,
      );

  static const int _notificationId = 4107;
  static const int _avatarRejectedNotificationId = 4108;
  static const String _lastNotifiedTagKey = 'github_update_last_notified_tag';
  // Matches pushEnabledKey in push_service.dart without a circular import.
  static const String _pushEnabledPrefsKey = 'notif_push_enabled';

  /// Test hook that replaces the Android local banner call.
  @visibleForTesting
  Future<void> Function(ReportNotificationPayload payload, {bool background})?
  debugReportBannerShower;

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  bool _localReady = false;
  bool _topicSubscribed = false;
  StreamSubscription<RemoteMessage>? _foregroundSub;
  StreamSubscription<RemoteMessage>? _openedAppSub;

  VoidCallback? _onUpdateNotificationTap;
  void Function(ReportNotificationPayload payload)? _onReportNotificationTap;
  Future<void> Function()? _onForegroundReleasePush;

  /// Extracts a US-27 report payload from an FCM message, or null when the
  /// message is not one of the report notification types.
  static ReportNotificationPayload? reportPayloadFromMessage(
    RemoteMessage message,
  ) {
    final data = Map<String, dynamic>.from(message.data);
    final title = (message.notification?.title ?? '').trim().isNotEmpty
        ? message.notification!.title!.trim()
        : (data['title'] ?? '').toString();
    final body = (message.notification?.body ?? '').trim().isNotEmpty
        ? message.notification!.body!.trim()
        : (data['body'] ?? '').toString();
    return ReportNotificationPayload.tryParseData(
      data,
      title: title,
      body: body,
    );
  }

  /// Whether FCM [data] represents a GitHub release update payload.
  static bool isReleaseMessage(Map<String, dynamic> data) {
    final type = (data['type'] ?? '').toString().trim().toLowerCase();
    if (type == payloadPrefix) return true;
    final tag = (data['tag'] ?? data['version'] ?? '').toString().trim();
    return tag.isNotEmpty;
  }

  /// Extracts readable notification title/body for a GitHub [AppUpdate].
  static ReleaseNotificationCopy copyFromAppUpdate(AppUpdate update) {
    final versionLabel = update.version.display;
    final summaryLine = update.notes
        .split('\n')
        .map((line) => line.replaceFirst(RegExp(r'^[\s\-#*•]+'), '').trim())
        .firstWhere((line) => line.isNotEmpty, orElse: () => '');

    final body = summaryLine.isNotEmpty
        ? '$summaryLine — Tap to update NagarSathi.'
        : 'A new version is ready on GitHub Releases. Tap to update.';

    return ReleaseNotificationCopy(
      title: 'NagarSathi v$versionLabel is available',
      body: body,
      version: versionLabel,
    );
  }

  /// Extracts notification copy from an incoming FCM [RemoteMessage].
  static ReleaseNotificationCopy copyFromRemoteMessage(RemoteMessage message) {
    final rawVersion = (message.data['version'] ?? message.data['tag'] ?? '')
        .toString()
        .trim();
    final version = rawVersion.startsWith(RegExp(r'[vV]'))
        ? rawVersion.substring(1)
        : rawVersion;
    final title = (message.notification?.title ?? '').trim().isNotEmpty
        ? message.notification!.title!.trim()
        : (version.isNotEmpty
              ? 'NagarSathi v$version is available'
              : 'NagarSathi update available');
    final body = (message.notification?.body ?? '').trim().isNotEmpty
        ? message.notification!.body!.trim()
        : ((message.data['notes'] ?? '').toString().trim().isNotEmpty
              ? message.data['notes'].toString().trim()
              : 'Tap to review what\'s new and install the latest release.');

    return ReleaseNotificationCopy(title: title, body: body, version: version);
  }

  /// Initializes local notification channels, Android 13+ permission, and FCM
  /// topic subscription for GitHub release broadcasts.
  Future<void> initialize({
    required VoidCallback onUpdateNotificationTap,
    Future<void> Function()? onForegroundReleasePush,
    void Function(ReportNotificationPayload payload)? onReportNotificationTap,
  }) async {
    _onUpdateNotificationTap = onUpdateNotificationTap;
    _onForegroundReleasePush = onForegroundReleasePush;
    _onReportNotificationTap = onReportNotificationTap;

    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return;
    }

    if (!_initialized) {
      _initialized = true;
      await _initLocalNotifications();
    }

    if (FirebaseBootstrap.isReady && !_topicSubscribed) {
      await _initFirebaseMessaging();
    }
  }

  Future<void> _initLocalNotifications({bool background = false}) async {
    if (_localReady) return;
    try {
      const androidSettings = AndroidInitializationSettings(
        notificationIconName,
      );
      const initSettings = InitializationSettings(android: androidSettings);
      await _localNotifications.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: background
            ? null
            : _handleNotificationResponse,
      );
      _localReady = true;
    } catch (error) {
      debugPrint('Local release notifications unavailable: $error');
      return;
    }

    try {
      final androidPlugin = _localNotifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (androidPlugin != null) {
        await androidPlugin.createNotificationChannel(updatesChannel);
        if (!background) {
          await androidPlugin.requestNotificationsPermission();
        }
      }
    } catch (error) {
      debugPrint('Local notification channel unavailable: $error');
    }

    if (background) return;

    try {
      final launchDetails = await _localNotifications
          .getNotificationAppLaunchDetails();
      final response = launchDetails?.notificationResponse;
      if ((launchDetails?.didNotificationLaunchApp ?? false) &&
          response != null) {
        if (_handleEmergencyLocalPayload(response.payload)) return;
        if (_handleReportLocalPayload(response.payload)) return;
        if (_isUpdatePayload(response.payload)) {
          _onUpdateNotificationTap?.call();
        }
      }
    } catch (error) {
      debugPrint('Local notification launch details unavailable: $error');
    }
  }

  Future<void> _initFirebaseMessaging() async {
    try {
      // The background entry point is registered once in main.dart, so both
      // report and release messages reach the same handler.
      final messaging = FirebaseMessaging.instance;
      // A topic subscription failure must never stop the foreground listener.
      try {
        await messaging.subscribeToTopic(updatesTopic);
        _topicSubscribed = true;
      } catch (error) {
        debugPrint('Release topic subscription failed: $error');
      }

      await _foregroundSub?.cancel();
      _foregroundSub = FirebaseMessaging.onMessage.listen((message) async {
        // US-27 report notifications are stored in the bell and shown as a
        // local banner in the foreground.
        await handleForegroundMessage(message);
      });

      await _openedAppSub?.cancel();
      _openedAppSub = FirebaseMessaging.onMessageOpenedApp.listen((message) {
        if (EmergencyAlertPayload.isEmergencyData(message.data)) return;
        final report = reportPayloadFromMessage(message);
        if (report != null) {
          _onReportNotificationTap?.call(report);
          return;
        }
        if (isReleaseMessage(message.data) || message.notification != null) {
          _onUpdateNotificationTap?.call();
        }
      });

      final initialMessage = await messaging.getInitialMessage();
      if (initialMessage != null &&
          EmergencyAlertPayload.isEmergencyData(initialMessage.data)) {
        return;
      }
      if (initialMessage != null) {
        final report = reportPayloadFromMessage(initialMessage);
        if (report != null) {
          _onReportNotificationTap?.call(report);
        } else if (isReleaseMessage(initialMessage.data) ||
            initialMessage.notification != null) {
          _onUpdateNotificationTap?.call();
        }
      }
    } catch (error) {
      debugPrint('FCM release subscription unavailable: $error');
    }
  }

  void _handleNotificationResponse(NotificationResponse response) {
    if (_handleEmergencyLocalPayload(response.payload)) return;
    if (_handleReportLocalPayload(response.payload)) return;
    if (_isUpdatePayload(response.payload)) {
      _onUpdateNotificationTap?.call();
    }
  }

  bool _handleReportLocalPayload(String? payload) {
    final report = ReportNotificationPayload.tryParseLocalPayload(payload);
    if (report == null) return false;
    _onReportNotificationTap?.call(report);
    return true;
  }

  bool _handleEmergencyLocalPayload(String? payload) {
    final alert = EmergencyAlertPayload.tryParseLocalPayload(payload);
    if (alert == null) return false;
    EmergencyAlertCoordinator.instance.handleAlert(alert);
    return true;
  }

  static bool _isUpdatePayload(String? payload) =>
      payload != null && payload.startsWith(payloadPrefix);

  /// A stable ID for one report payload, so a repeated delivery replaces the
  /// same notification instead of creating a second popup. The server
  /// notification id wins when present, so every phase gets its own popup and
  /// the same event never creates two.
  static int notificationIdForLocalPayload(String payload) {
    final parsed = ReportNotificationPayload.tryParseLocalPayload(payload);
    final key = parsed?.notificationId?.trim().isNotEmpty == true
        ? parsed!.notificationId!.trim()
        : payload;
    var hash = 2166136261;
    for (final unit in key.codeUnits) {
      hash ^= unit;
      hash = (hash * 16777619) & 0x7fffffff;
    }
    return 4120 + (hash % 100000);
  }

  /// Adds one report notification to the local bell. The id matches the
  /// server history row when the push carries `notificationId`, so the bell
  /// merges both copies instead of showing two rows.
  Future<bool> addReportToBell(
    ReportNotificationPayload payload, {
    String? messageId,
  }) async {
    final explicitId = payload.notificationId?.trim() ?? '';
    final fallbackMessageId = messageId?.trim() ?? '';
    final id = explicitId.isNotEmpty
        ? explicitId
        : (fallbackMessageId.isNotEmpty
              ? fallbackMessageId
              : '${payload.type}_${payload.reportId}_'
                    '${payload.status ?? ''}_'
                    '${DateTime.now().millisecondsSinceEpoch}');
    final type = switch (payload.status) {
      'accepted' => AppNotificationType.accepted,
      'rejected' => AppNotificationType.rejected,
      'resolved' => AppNotificationType.resolved,
      _ when payload.isComment => AppNotificationType.comment,
      _ => AppNotificationType.general,
    };
    return NotificationStore.instance.add(
      AppNotification(
        id: id,
        type: type,
        title: payload.title?.trim().isNotEmpty == true
            ? payload.title!.trim()
            : 'Report update',
        body: payload.body?.trim() ?? '',
        createdAt: DateTime.now(),
        reportId: payload.reportId,
      ),
    );
  }

  /// Handles one foreground FCM message: stores it in the local bell and shows
  /// an immediate local banner. Returns true when the message was handled here.
  Future<bool> handleForegroundMessage(RemoteMessage message) async {
    // US-38 emergency alerts are handled by EmergencyAlertService.
    if (EmergencyAlertPayload.isEmergencyData(message.data)) return true;
    final report = reportPayloadFromMessage(message);
    if (report != null) {
      final added = await addReportToBell(report, messageId: message.messageId);
      if (added && await _pushEnabled()) {
        await showLocalReportNotification(report);
      }
      return true;
    }
    if (!isReleaseMessage(message.data) && message.notification == null) {
      return false;
    }
    final copy = copyFromRemoteMessage(message);
    if (copy.version.isNotEmpty) {
      await markVersionNotified(copy.version);
    }
    await addToBell(copy);
    await showLocalReleaseNotification(
      title: copy.title,
      body: copy.body,
      version: copy.version,
    );
    final callback = _onForegroundReleasePush;
    if (callback != null) {
      await callback();
    }
    return true;
  }

  Future<bool> _pushEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_pushEnabledPrefsKey) ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Shows a local banner for a report notification received in the foreground
  /// or from a data-only background push. Its payload opens the report through
  /// [_handleNotificationResponse] or the launch details on a cold start.
  Future<void> showLocalReportNotification(
    ReportNotificationPayload payload, {
    bool background = false,
  }) async {
    final shower = debugReportBannerShower;
    if (shower != null) {
      await shower(payload, background: background);
      return;
    }
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    if (!_localReady) {
      await _initLocalNotifications(background: background);
    }
    if (!_localReady) return;

    try {
      final localPayload = payload.toLocalPayload();
      await _localNotifications.show(
        id: notificationIdForLocalPayload(localPayload),
        title: payload.title ?? 'Report update',
        body: payload.body ?? '',
        notificationDetails: const NotificationDetails(
          android: _androidDetails,
        ),
        payload: localPayload,
      );
    } catch (error) {
      debugPrint('Could not show report notification: $error');
    }
  }

  /// Shows a local banner when the profile photo check removes a photo that
  /// does not show a person.
  Future<void> showLocalAvatarRejectedNotification({
    required String title,
    required String body,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    if (!_localReady) {
      await _initLocalNotifications(background: true);
    }
    if (!_localReady) return;

    try {
      await _localNotifications.show(
        id: _avatarRejectedNotificationId,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: _androidDetails,
        ),
        payload: 'avatar_rejected',
      );
    } catch (error) {
      debugPrint('Could not show avatar notification: $error');
    }
  }

  /// Records [version] as already notified so repeat checks do not spam users.
  Future<void> markVersionNotified(
    String version, {
    Future<SharedPreferences> Function()? prefsLoader,
  }) async {
    final normalized = version.trim();
    if (normalized.isEmpty) return;
    final prefs = await (prefsLoader ?? SharedPreferences.getInstance)();
    await prefs.setString(_lastNotifiedTagKey, normalized);
  }

  /// Sends a local notification once per [update.version] when a new GitHub
  /// release is discovered and was not yet notified locally.
  Future<bool> notifyIfNewRelease(
    AppUpdate update, {
    Future<SharedPreferences> Function()? prefsLoader,
    Future<void> Function(ReleaseNotificationCopy copy)? showNotification,
    bool showBanner = true,
  }) async {
    final prefs = await (prefsLoader ?? SharedPreferences.getInstance)();
    final versionKey = update.version.display;
    if (prefs.getString(_lastNotifiedTagKey) == versionKey) {
      return false;
    }

    final copy = copyFromAppUpdate(update);
    await prefs.setString(_lastNotifiedTagKey, versionKey);
    await addToBell(copy);

    if (showNotification != null) {
      await showNotification(copy);
      return true;
    }

    if (showBanner) {
      await showLocalReleaseNotification(
        title: copy.title,
        body: copy.body,
        version: copy.version,
      );
    }
    return true;
  }

  /// Adds the release to the in-app bell, once per version.
  Future<void> addToBell(ReleaseNotificationCopy copy) async {
    await NotificationStore.instance.add(
      AppNotification(
        id: 'update_${copy.version.isEmpty ? copy.title : copy.version}',
        type: AppNotificationType.update,
        title: copy.title,
        body: copy.body,
        createdAt: DateTime.now(),
        version: copy.version.isEmpty ? null : copy.version,
      ),
    );
  }

  /// Displays an Android notification banner for a release update.
  Future<void> showLocalReleaseNotification({
    required String title,
    required String body,
    String version = '',
    bool background = false,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    if (!_localReady) {
      await _initLocalNotifications(background: background);
    }
    if (!_localReady) return;

    try {
      final payload = version.isEmpty
          ? payloadPrefix
          : '$payloadPrefix:$version';
      await _localNotifications.show(
        id: _notificationId,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: _androidDetails,
        ),
        payload: payload,
      );
    } catch (error) {
      debugPrint('Could not show release notification: $error');
    }
  }

  Future<void> dispose() async {
    await _foregroundSub?.cancel();
    await _openedAppSub?.cancel();
    _foregroundSub = null;
    _openedAppSub = null;
  }
}
