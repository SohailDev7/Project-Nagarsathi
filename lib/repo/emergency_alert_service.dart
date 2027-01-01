import 'dart:async';
import 'dart:ui' show Color;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding, WidgetsBindingObserver;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../model/emergency_alert.dart';
import 'emergency_alert_coordinator.dart';
import 'firebase_bootstrap.dart';
import 'release_notification_service.dart';

/// Dedicated Android channel for emergency responder alerts (US-38).
///
/// The sound file lives in `android/app/src/main/res/raw/emergency_alarm.wav`.
/// Android fixes the sound and importance when the channel is first created,
/// so an upgraded channel needs a new channel id to change its sound.
const String emergencyChannelId = 'emergency_alerts';
const String emergencyChannelName = 'Emergency Alerts';
const String emergencyChannelDescription =
    'Loud alerts for emergency hazards in your ward or assigned jobs.';
const String emergencyAlarmSound = 'emergency_alarm';

typedef EmergencyAlertHandler = void Function(EmergencyAlertPayload payload);

/// Owns the emergency notification channel, local emergency notifications, and
/// foreground/background/cold-start emergency message handling.
class EmergencyAlertService {
  EmergencyAlertService._();

  static final EmergencyAlertService instance = EmergencyAlertService._();

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  bool _localReady = false;
  bool _fullScreenPermissionRequested = false;
  StreamSubscription<RemoteMessage>? _foregroundSub;
  StreamSubscription<RemoteMessage>? _openedAppSub;
  EmergencyAlertHandler? _onAlert;
  WidgetsBindingObserver? _lifecycleObserver;
  EmergencyAlertPayload? _lastTapPayload;
  bool _launchDetailsConsumed = false;

  /// Test hook that replaces the Android local banner call.
  @visibleForTesting
  Future<void> Function(EmergencyAlertPayload payload, {bool background})?
  debugEmergencyBannerShower;

  static bool get isSupportedPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static AndroidNotificationChannel buildChannel() =>
      AndroidNotificationChannel(
        emergencyChannelId,
        emergencyChannelName,
        description: emergencyChannelDescription,
        importance: Importance.max,
        playSound: true,
        sound: const RawResourceAndroidNotificationSound(emergencyAlarmSound),
        enableVibration: true,
        vibrationPattern: Int64List.fromList(<int>[0, 800, 400, 800, 400, 800]),
        enableLights: true,
        ledColor: const Color(0xFFFF0000),
        audioAttributesUsage: AudioAttributesUsage.alarm,
      );

  static AndroidNotificationDetails buildDetails() =>
      AndroidNotificationDetails(
        emergencyChannelId,
        emergencyChannelName,
        channelDescription: emergencyChannelDescription,
        icon: notificationIconName,
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
        sound: const RawResourceAndroidNotificationSound(emergencyAlarmSound),
        enableVibration: true,
        vibrationPattern: Int64List.fromList(<int>[
          0,
          800,
          400,
          800,
          400,
          800,
        ]),
        category: AndroidNotificationCategory.alarm,
        visibility: NotificationVisibility.public,
        fullScreenIntent: true,
        ongoing: true,
        autoCancel: false,
        audioAttributesUsage: AudioAttributesUsage.alarm,
        additionalFlags: Int32List.fromList(<int>[4]), // FLAG_INSISTENT
        color: const Color(0xFFDC2626),
      );

  /// Stable notification id for one report, so a repeated delivery replaces
  /// the same alert instead of stacking duplicates.
  static int notificationIdFor(String reportId) {
    var hash = 2166136261;
    for (final unit in reportId.codeUnits) {
      hash ^= unit;
      hash = (hash * 16777619) & 0x7fffffff;
    }
    return 5100 + (hash % 100000);
  }

  /// Sets up the channel and FCM listeners. Safe to call more than once.
  Future<void> initialize({EmergencyAlertHandler? onAlert}) async {
    if (onAlert != null) _onAlert = onAlert;
    if (!isSupportedPlatform) return;

    if (_lifecycleObserver == null) {
      _lifecycleObserver = _EmergencyAlertLifecycleObserver(this);
      WidgetsBinding.instance.addObserver(_lifecycleObserver!);
    }

    if (!_initialized) {
      _initialized = true;
      await _initLocalNotifications();
    }
    if (FirebaseBootstrap.isReady && _foregroundSub == null) {
      await _initMessaging();
    }
  }

  Future<void> _initLocalNotifications({bool background = false}) async {
    if (_localReady) return;
    try {
      await _localNotifications.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings(notificationIconName),
        ),
        onDidReceiveNotificationResponse: background
            ? null
            : _handleLocalResponse,
      );
      final android = _localNotifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await android?.createNotificationChannel(buildChannel());
      _localReady = true;
    } catch (error) {
      debugPrint('Emergency notification channel unavailable: $error');
      return;
    }

    if (background) return;
    await _handleColdStartLocalTap();
  }

  Future<void> _handleColdStartLocalTap() async {
    try {
      final launchDetails = await _localNotifications
          .getNotificationAppLaunchDetails();
      if (!(launchDetails?.didNotificationLaunchApp ?? false)) return;
      final payload = EmergencyAlertPayload.tryParseLocalPayload(
        launchDetails?.notificationResponse?.payload,
      );
      if (payload != null) {
        _lastTapPayload = payload;
        _launchDetailsConsumed = true;
        await cancelNotification(payload.reportId);
        _dispatch(payload);
      }
    } catch (error) {
      debugPrint('Emergency notification launch details unavailable: $error');
    }
  }

  Future<void> _initMessaging() async {
    try {
      final messaging = FirebaseMessaging.instance;

      await _foregroundSub?.cancel();
      _foregroundSub = FirebaseMessaging.onMessage.listen((message) async {
        final payload = EmergencyAlertPayload.fromRemoteMessage(message);
        if (payload == null) return;
        await handleForegroundMessage(payload);
      });

      await _openedAppSub?.cancel();
      _openedAppSub = FirebaseMessaging.onMessageOpenedApp.listen((message) {
        final payload = EmergencyAlertPayload.fromRemoteMessage(message);
        if (payload == null) return;
        _lastTapPayload = payload;
        unawaited(cancelNotification(payload.reportId));
        _dispatch(payload);
      });

      // A cold-start tap on an FCM message arrives here. A data-only message
      // that was shown by the background isolate usually arrives through the
      // local notification launch details instead.
      final initialMessage = await messaging.getInitialMessage();
      if (initialMessage != null) {
        final payload = EmergencyAlertPayload.fromRemoteMessage(
          initialMessage,
        );
        if (payload != null) {
          _lastTapPayload = payload;
          unawaited(cancelNotification(payload.reportId));
          _dispatch(payload);
        }
      }
    } catch (error) {
      debugPrint('Emergency FCM listeners unavailable: $error');
    }
  }

  /// Handles one foreground emergency message: shows the loud high-priority
  /// notification and opens the in-app alert modal while the siren plays.
  Future<void> handleForegroundMessage(EmergencyAlertPayload payload) async {
    await showEmergencyNotification(payload);
    _dispatch(payload);
  }

  /// Handles one background or terminated data-only emergency message.
  ///
  /// Android backgrounds restrict full-screen intents on some versions and
  /// allow the user to revoke them. When full-screen launch is refused, the
  /// notification still arrives as a loud high-priority heads-up alert.
  Future<void> handleBackgroundMessage(RemoteMessage message) async {
    final payload = EmergencyAlertPayload.fromRemoteMessage(message);
    if (payload == null) return;
    await showEmergencyNotification(payload, background: true);
  }

  /// Shows the emergency notification on the dedicated loud channel.
  Future<void> showEmergencyNotification(
    EmergencyAlertPayload payload, {
    bool background = false,
  }) async {
    final shower = debugEmergencyBannerShower;
    if (shower != null) {
      await shower(payload, background: background);
      return;
    }
    if (!isSupportedPlatform) return;

    if (!_localReady) {
      await _initLocalNotifications(background: background);
    }
    if (!_localReady) return;

    try {
      await _localNotifications.show(
        id: notificationIdFor(payload.reportId),
        title: payload.title,
        body: payload.body,
        notificationDetails: NotificationDetails(android: buildDetails()),
        payload: payload.toLocalPayload(),
      );
    } catch (error) {
      debugPrint('Could not show emergency notification: $error');
    }
  }

  /// Clears the ongoing emergency notification for one report.
  Future<void> cancelNotification(String reportId) async {
    try {
      await _localNotifications.cancel(id: notificationIdFor(reportId));
    } catch (_) {
      // The notification may already be gone.
    }
  }

  /// Creates the emergency channel and asks for notification and full-screen
  /// intent permission on the Android versions that require them.
  Future<void> prepareForResponder() async {
    if (!isSupportedPlatform) return;
    if (!_localReady) await _initLocalNotifications();
    try {
      final android = _localNotifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android == null) return;
      await android.createNotificationChannel(buildChannel());
      await android.requestNotificationsPermission();
      if (!_fullScreenPermissionRequested) {
        _fullScreenPermissionRequested = true;
        await android.requestFullScreenIntentPermission();
      }
    } catch (error) {
      debugPrint('Emergency responder permissions unavailable: $error');
    }
  }

  void _handleLocalResponse(NotificationResponse response) {
    final payload = EmergencyAlertPayload.tryParseLocalPayload(
      response.payload,
    );
    if (payload == null) return;
    _lastTapPayload = payload;
    unawaited(cancelNotification(payload.reportId));
    _dispatch(payload);
  }

  void _dispatch(EmergencyAlertPayload payload) {
    final handler = _onAlert ?? EmergencyAlertCoordinator.instance.handleAlert;
    handler(payload);
  }

  /// Resume-time recovery for a notification tap that did not fire the warm
  /// callback (common with high-priority/full-screen Android alerts). Re-reads
  /// the launch details once per launch and re-dispatches any stored tap
  /// payload. The coordinator de-duplicates by reportId, so repeated calls are
  /// safe.
  Future<void> recoverPendingTap() async {
    if (!isSupportedPlatform) return;
    EmergencyAlertPayload? toDispatch;
    if (!_launchDetailsConsumed) {
      try {
        final launchDetails = await _localNotifications
            .getNotificationAppLaunchDetails();
        if (launchDetails?.didNotificationLaunchApp ?? false) {
          final payload = EmergencyAlertPayload.tryParseLocalPayload(
            launchDetails?.notificationResponse?.payload,
          );
          if (payload != null) {
            toDispatch = payload;
            _launchDetailsConsumed = true;
            unawaited(cancelNotification(payload.reportId));
          }
        }
      } catch (error) {
        debugPrint('Emergency notification launch details unavailable: $error');
      }
    }
    toDispatch ??= _lastTapPayload;
    _lastTapPayload = null;
    if (toDispatch != null) {
      _dispatch(toDispatch);
    }
  }

  Future<void> dispose() async {
    if (_lifecycleObserver != null) {
      WidgetsBinding.instance.removeObserver(_lifecycleObserver!);
      _lifecycleObserver = null;
    }
    await _foregroundSub?.cancel();
    await _openedAppSub?.cancel();
    _foregroundSub = null;
    _openedAppSub = null;
  }
}

class _EmergencyAlertLifecycleObserver extends WidgetsBindingObserver {
  _EmergencyAlertLifecycleObserver(this.service);

  final EmergencyAlertService service;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(service.recoverPendingTap());
    }
  }
}
