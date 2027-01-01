import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../model/app_notification.dart';
import '../model/emergency_alert.dart';
import '../model/user_profile.dart';
import 'auth_service.dart';
import 'emergency_alert_coordinator.dart';
import 'emergency_alert_service.dart';
import 'firebase_bootstrap.dart';
import 'notification_store.dart';
import 'profile_service.dart';
import 'release_notification_service.dart';
import 'report_notification_service.dart';

/// Storage key for the push channel switch, readable from the background
/// isolate without a Firestore round trip.
const String pushEnabledKey = 'notif_push_enabled';

/// Event channel used for all app notifications. It matches the channel used by
/// the FCM workers and by the GitHub release notifications.
const String reportChannelId = ReleaseNotificationService.channelId;
const String reportChannelName = ReleaseNotificationService.channelName;
const String reportChannelDescription =
    ReleaseNotificationService.channelDescription;

@pragma('vm:entry-point')
Future<void> nagarSathiBackgroundPush(RemoteMessage message) async {
  await FirebaseBootstrap.initialize();

  // US-38: emergency responder alerts use their own loud channel and modal.
  if (EmergencyAlertPayload.isEmergencyData(message.data)) {
    await EmergencyAlertService.instance.handleBackgroundMessage(message);
    return;
  }

  // US-27 report notifications. Notification-block messages are displayed by
  // Android itself while the app is in the background, so only data-only
  // pushes need a local banner here.
  final report = ReleaseNotificationService.reportPayloadFromMessage(message);
  if (report != null) {
    // Keep the bell in sync even when Android shows the notification block.
    final added = await ReleaseNotificationService.instance.addReportToBell(
      report,
      messageId: message.messageId,
    );
    if (!added) return;
    if (message.notification != null) return;
    if (!await _pushEnabledInBackground()) return;
    await ReleaseNotificationService.instance.showLocalReportNotification(
      report,
      background: true,
    );
    return;
  }

  // Release notifications for data-only pushes. Notification-block messages
  // are again displayed by Android natively.
  if (ReleaseNotificationService.isReleaseMessage(message.data)) {
    if (message.notification != null) return;
    final copy = ReleaseNotificationService.copyFromRemoteMessage(message);
    await ReleaseNotificationService.instance.addToBell(copy);
    await ReleaseNotificationService.instance.showLocalReleaseNotification(
      title: copy.title,
      body: copy.body,
      version: copy.version,
      background: true,
    );
    return;
  }

  final notification = _notificationFromMessage(message);
  if (notification == null) return;

  final store = NotificationStore.instance;
  await store.add(notification);

  if (!await _pushEnabledInBackground()) return;
  await _showLocal(notification);
}

bool _isPushChannel(UserProfile profile) =>
    profile.notificationChannels.contains(NotificationChannel.push);

Future<bool> _pushEnabledInBackground() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(pushEnabledKey) ?? true;
  } catch (_) {
    return true;
  }
}

AppNotification? _notificationFromMessage(RemoteMessage message) {
  // US-38 emergency alerts are handled by EmergencyAlertService, not the bell.
  if (EmergencyAlertPayload.isEmergencyData(message.data)) return null;
  // US-27 report notifications are handled by ReleaseNotificationService and
  // the report notification coordinator, not by the local bell message parser.
  if (ReleaseNotificationService.reportPayloadFromMessage(message) != null) {
    return null;
  }
  // Release notifications are handled by ReleaseNotificationService so they
  // cannot show twice when both listeners are active.
  if (ReleaseNotificationService.isReleaseMessage(message.data)) {
    return null;
  }
  // Messages with a notification block are shown by ReleaseNotificationService
  // or by Android itself; handling them here too would show a duplicate popup.
  if (message.notification != null) {
    return null;
  }
  final data = message.data;
  if (data.isEmpty) return null;

  var type = AppNotificationType.fromKey(data['type'] as String?);
  final looksLikeRelease =
      data['type'] == 'github_release' ||
      data['type'] == 'app_update' ||
      (data['tag'] ?? data['version']) != null;
  if (type == AppNotificationType.general && looksLikeRelease) {
    type = AppNotificationType.update;
  }
  if (type == AppNotificationType.general) {
    return null;
  }
  if (looksLikeRelease) {
    final version = (data['version'] ?? data['tag'] ?? '').toString().trim();
    final clean = version.replaceFirst(RegExp(r'^[vV]'), '');
    final title = (data['title'] ?? '').toString().trim();
    final body = (data['body'] ?? '').toString().trim();

    return AppNotification(
      id: 'update_${clean.isEmpty ? message.messageId ?? 'release' : clean}',
      type: AppNotificationType.update,
      title: title.isEmpty ? 'NagarSathi update available' : title,
      body: body.isEmpty
          ? 'A new version is ready. Tap to see what changed.'
          : body,
      createdAt: DateTime.now(),
      version: clean.isEmpty ? null : clean,
    );
  }

  final fallbacks = switch (type) {
    AppNotificationType.update => (
      'NagarSathi update available',
      'A new version is ready. Tap to see what changed.',
    ),
    _ => ('NagarSathi update', 'You have a new update.'),
  };

  final base = AppNotification.fromPushData(
    data,
    id: (message.messageId ?? '').trim().isNotEmpty
        ? message.messageId!.trim()
        : '${type.key}_${data['reportId'] ?? ''}_'
              '${DateTime.now().millisecondsSinceEpoch}',
    fallbackTitle: data['title'] ?? fallbacks.$1,
    fallbackBody: data['body'] ?? fallbacks.$2,
  );
  return base;
}

Future<void> _showLocal(AppNotification notification) async {
  try {
    final plugin = FlutterLocalNotificationsPlugin();
    await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings(notificationIconName),
      ),
    );
    final android = plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await android?.createNotificationChannel(
      const AndroidNotificationChannel(
        reportChannelId,
        reportChannelName,
        description: reportChannelDescription,
        importance: Importance.high,
        playSound: true,
        enableVibration: true,
      ),
    );
    final reportId = notification.reportId?.trim() ?? '';
    final payload = reportId.isEmpty
        ? (notification.version ?? '')
        : ReportNotificationPayload(
            type: notification.type == AppNotificationType.comment
                ? reportCommentNotificationType
                : reportStatusNotificationType,
            reportId: reportId,
            title: notification.title,
            body: notification.body,
          ).toLocalPayload();
    await plugin.show(
      id: notification.createdAt.millisecondsSinceEpoch.remainder(1 << 31),
      title: notification.title,
      body: notification.body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          reportChannelId,
          reportChannelName,
          channelDescription: reportChannelDescription,
          importance: Importance.high,
          priority: Priority.high,
          playSound: true,
          enableVibration: true,
          icon: notificationIconName,
        ),
      ),
      payload: payload,
    );
  } catch (error) {
    debugPrint('Could not show report notification: $error');
  }
}

/// Owns the FCM token, the notification permission and the incoming handlers.
class PushService {
  PushService._();

  static final PushService instance = PushService._();

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  StreamSubscription<RemoteMessage>? _foregroundSub;
  StreamSubscription<RemoteMessage>? _openedSub;
  StreamSubscription<String>? _tokenSub;
  bool _localReady = false;

  VoidCallback? _onOpenReports;
  VoidCallback? _onOpenUpdate;

  bool get initialized => _initialized;

  /// Starts the local channel, registers the device token and listens for
  /// messages. Safe to call more than once.
  Future<void> initialize({
    VoidCallback? onOpenReports,
    VoidCallback? onOpenUpdate,
  }) async {
    _onOpenReports = onOpenReports;
    _onOpenUpdate = onOpenUpdate;
    if (_initialized) return;
    if (kIsWeb || !FirebaseBootstrap.isReady) return;
    _initialized = true;

    await NotificationStore.instance.load();
    await _initLocalNotifications();
    await _listenToProfile();
    await _initMessaging();
  }

  Future<void> _initLocalNotifications() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _localNotifications.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings(notificationIconName),
        ),
        onDidReceiveNotificationResponse: _handleTap,
      );
      final android = _localNotifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          reportChannelId,
          reportChannelName,
          description: reportChannelDescription,
          importance: Importance.high,
          playSound: true,
          enableVibration: true,
        ),
      );
      _localReady = true;
      await android?.requestNotificationsPermission();
    } catch (error) {
      debugPrint('Local notification channel unavailable: $error');
    }
  }

  /// Keeps the background isolate and the next launch in sync with the switch
  /// in the profile screen.
  Future<void> _listenToProfile() async {
    final profile = ProfileService.instance.notifier.value;
    if (profile != null) await _savePushFlag(profile);
    ProfileService.instance.notifier.addListener(_onProfileChanged);
  }

  void _onProfileChanged() {
    final profile = ProfileService.instance.notifier.value;
    if (profile != null) unawaited(_savePushFlag(profile));
  }

  Future<void> _savePushFlag(UserProfile profile) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(pushEnabledKey, _isPushChannel(profile));
    } catch (_) {
      // The switch only affects local banners; never block on it.
    }
  }

  Future<void> _initMessaging() async {
    try {
      final messaging = FirebaseMessaging.instance;

      // Register every listener before asking for permission or a token, so a
      // slow or failed permission call cannot leave the app deaf to pushes.
      await _foregroundSub?.cancel();
      _foregroundSub = FirebaseMessaging.onMessage.listen((message) async {
        final notification = _notificationFromMessage(message);
        if (notification == null) return;
        await NotificationStore.instance.add(notification);
        final prefs = await SharedPreferences.getInstance();
        if (prefs.getBool(pushEnabledKey) ?? true) {
          await _showLocal(notification);
        }
      });

      await _openedSub?.cancel();
      _openedSub = FirebaseMessaging.onMessageOpenedApp.listen(
        _openFromMessage,
      );

      await _tokenSub?.cancel();
      // The replacement API yields a Firebase Installation ID, not the FCM
      // registration token this worker sends to, so keep the token stream.
      // ignore: deprecated_member_use
      _tokenSub = messaging.onTokenRefresh.listen((token) {
        unawaited(_saveToken(token));
      });

      try {
        await messaging.requestPermission();
      } catch (error) {
        debugPrint('Notification permission request failed: $error');
      }
      // The background handler is registered at app start in main.dart, so it
      // is ready for terminated launches before sign-in.
      await registerToken();
    } catch (error) {
      debugPrint('FCM unavailable: $error');
    }
  }

  /// Stores this device's FCM token on the citizen profile.
  Future<void> registerToken() async {
    if (!FirebaseBootstrap.isReady || !AuthService.isConfigured) return;
    try {
      // ignore: deprecated_member_use
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) await _saveToken(token);
    } catch (error) {
      debugPrint('Could not read the FCM token: $error');
    }
  }

  Future<void> _saveToken(String token) async {
    if (!FirebaseBootstrap.isReady || !AuthService.isConfigured) return;
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'fcmTokens': FieldValue.arrayUnion([token]),
        'fcmUpdatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (error) {
      debugPrint('Could not save the FCM token: $error');
    }
  }

  void _openFromMessage(RemoteMessage message) {
    if (EmergencyAlertPayload.isEmergencyData(message.data)) {
      return;
    }
    if (ReleaseNotificationService.reportPayloadFromMessage(message) != null) {
      return;
    }
    if (ReleaseNotificationService.isReleaseMessage(message.data)) {
      return;
    }
    final type = AppNotificationType.fromKey(message.data['type'] as String?);
    if (type == AppNotificationType.update) {
      _onOpenUpdate?.call();
    } else {
      _onOpenReports?.call();
    }
  }

  void _handleTap(NotificationResponse response) {
    final payload = response.payload?.trim() ?? '';
    if (payload.isEmpty) return;
    final emergency = EmergencyAlertPayload.tryParseLocalPayload(payload);
    if (emergency != null) {
      EmergencyAlertCoordinator.instance.handleAlert(emergency);
      return;
    }
    final report = ReportNotificationPayload.tryParseLocalPayload(payload);
    if (report != null) {
      ReportNotificationCoordinator.instance.handleTap(report);
      return;
    }
    if (payload.startsWith(ReleaseNotificationService.payloadPrefix) ||
        RegExp(r'^\d+\.\d+').hasMatch(payload)) {
      _onOpenUpdate?.call();
    } else {
      _onOpenReports?.call();
    }
  }

  /// Shows a local banner for an already stored notification.
  Future<void> showBanner(AppNotification notification) async {
    if (!_localReady) await _initLocalNotifications();
    await _showLocal(notification);
  }

  Future<void> dispose() async {
    await _foregroundSub?.cancel();
    await _openedSub?.cancel();
    await _tokenSub?.cancel();
    ProfileService.instance.notifier.removeListener(_onProfileChanged);
  }
}
