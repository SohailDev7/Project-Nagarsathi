import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../model/user_profile.dart';

/// Outcome of one push-token registration attempt.
///
/// It never carries the token itself, so a caller cannot log or show it by
/// accident. The token stays inside this service and in Firestore.
enum PushRegistrationStatus {
  /// The device token is saved and FCM can reach this device.
  registered,

  /// The citizen said no to the system notification prompt.
  denied,

  /// The citizen turned push notifications off in their profile.
  disabled,

  /// This platform has no push support in this build (iOS, web, desktop).
  unsupported,

  /// This is a staff session, which never stores a citizen device token.
  staffSession,

  /// No signed-in citizen, or Firebase refused the write.
  unavailable,

  /// The device has no FCM token yet.
  failed,
}

class PushRegistration {
  const PushRegistration(this.status);

  final PushRegistrationStatus status;

  bool get isRegistered => status == PushRegistrationStatus.registered;

  @override
  String toString() => 'PushRegistration(${status.name})';
}

/// One saved device token.
///
/// The document id is the token itself, so registering the same phone twice
/// overwrites one row instead of adding a second copy. [deviceId] says which
/// installation the row belongs to, so a rotated token replaces only its own
/// installation's old row and never another phone's row.
class PushTokenRecord {
  const PushTokenRecord({
    required this.uid,
    required this.token,
    required this.deviceId,
    required this.platform,
    required this.updatedAt,
  });

  static const String android = 'android';

  final String uid;
  final String token;

  /// Stable identifier for this installation, kept across sign-ins.
  final String deviceId;

  final String platform;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
    'uid': uid,
    'token': token,
    'deviceId': deviceId,
    'platform': platform,
    'updatedAt': Timestamp.fromDate(updatedAt),
  };

  /// Copy for debug output that leaves the token out.
  @override
  String toString() =>
      'PushTokenRecord(uid: $uid, device: $deviceId, platform: $platform, '
      'saved: ${updatedAt.toIso8601String()})';
}

/// The parts of FCM this service needs, kept small so a test can replace them.
abstract class PushMessagingGateway {
  /// Asks for the Android 13+ notification permission. Null means the platform
  /// does not report an answer.
  Future<bool?> requestPermission();

  /// The current FCM token for this device, or null when there is none yet.
  Future<String?> currentToken();

  /// New tokens, emitted when FCM rotates the token.
  Stream<String> tokenRefreshes();
}

/// Talks to the real Firebase Messaging plugin.
class FirebasePushMessaging implements PushMessagingGateway {
  const FirebasePushMessaging();

  @override
  Future<bool?> requestPermission() async {
    final settings = await FirebaseMessaging.instance.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    return switch (settings.authorizationStatus) {
      AuthorizationStatus.authorized || AuthorizationStatus.provisional => true,
      AuthorizationStatus.denied ||
      AuthorizationStatus.deniedPermanently => false,
      AuthorizationStatus.notDetermined => null,
    };
  }

  // The newer register()/onRegistered pair reports a Firebase Installation ID,
  // but the worker sends with FCM HTTP v1, whose `token` field takes the
  // registration token. Keep the registration token until the worker switches.
  @override
  // ignore: deprecated_member_use
  Future<String?> currentToken() => FirebaseMessaging.instance.getToken();

  @override
  // ignore: deprecated_member_use
  Stream<String> tokenRefreshes() => FirebaseMessaging.instance.onTokenRefresh;
}

/// A stable identifier for this app installation.
///
/// Replaced in tests. The real one is created once and saved on the device, so
/// it survives sign-out and sign-in and identifies only this installation.
abstract class PushDeviceIdProvider {
  Future<String> deviceId();
}

/// Stores the installation identifier in shared preferences.
class PrefsPushDeviceIdProvider implements PushDeviceIdProvider {
  const PrefsPushDeviceIdProvider();

  static const storageKey = 'push_device_id_v1';

  @override
  Future<String> deviceId() async {
    final preferences = await SharedPreferences.getInstance();
    final existing = preferences.getString(storageKey)?.trim() ?? '';
    if (existing.isNotEmpty) return existing;

    final created = _randomId();
    await preferences.setString(storageKey, created);
    return created;
  }

  static String _randomId() {
    final random = Random.secure();
    final buffer = StringBuffer('dev-');
    for (var index = 0; index < 16; index++) {
      buffer.write(random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }
}

/// Where device tokens are written. Replaced in tests.
abstract class PushTokenStore {
  /// False when the citizen turned push notifications off in their profile.
  Future<bool> pushEnabled(String uid);

  /// Saves [record] and drops the older token of the same installation only.
  Future<void> save(PushTokenRecord record);

  /// Deletes the token rows of one installation. Other devices of the same
  /// citizen keep their rows, so signing out on one phone does not stop alerts
  /// on the others.
  Future<void> removeDevice({required String uid, required String deviceId});

  /// Deletes every token of [uid], used when push is turned off for the whole
  /// account.
  Future<void> removeAll(String uid);
}

/// Stores tokens in `{rootCollection}/{uid}/devices/{token}`.
///
/// Citizens use the default `users` root. Responders (active ward officers and
/// field workers) use the separate `responder_devices` root, so a staff phone
/// never receives a citizen's report alerts.
class FirestorePushTokenStore implements PushTokenStore {
  const FirestorePushTokenStore({this.rootCollection = 'users'});

  final String rootCollection;

  CollectionReference<Map<String, dynamic>> _devices(String uid) =>
      FirebaseFirestore.instance
          .collection(rootCollection)
          .doc(uid)
          .collection('devices');

  @override
  Future<bool> pushEnabled(String uid) async {
    final snapshot = await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .get();
    final raw = snapshot.data()?['notificationChannels'];
    if (raw is! List) {
      // An older profile without the field keeps the default, which is push on.
      return true;
    }
    return raw
        .whereType<String>()
        .map((value) => value.trim().toLowerCase())
        .contains(NotificationChannel.push.key);
  }

  @override
  Future<void> save(PushTokenRecord record) async {
    final devices = _devices(record.uid);
    await devices.doc(record.token).set(record.toJson());

    // Remove the rows this installation left behind when FCM rotated its
    // token. The query is scoped to this deviceId, so another phone's row is
    // never touched.
    final mine = await devices
        .where('deviceId', isEqualTo: record.deviceId)
        .get();
    final stale = mine.docs.where((doc) => doc.id != record.token).toList();
    if (stale.isEmpty) return;
    final batch = FirebaseFirestore.instance.batch();
    for (final doc in stale) {
      batch.delete(doc.reference);
    }
    await batch.commit();
  }

  @override
  Future<void> removeDevice({
    required String uid,
    required String deviceId,
  }) async {
    final devices = _devices(uid);
    final rows = await devices.where('deviceId', isEqualTo: deviceId).get();
    if (rows.docs.isEmpty) return;
    final batch = FirebaseFirestore.instance.batch();
    for (final doc in rows.docs) {
      batch.delete(doc.reference);
    }
    await batch.commit();
  }

  @override
  Future<void> removeAll(String uid) async {
    final existing = await _devices(uid).get();
    if (existing.docs.isEmpty) return;
    final batch = FirebaseFirestore.instance.batch();
    for (final doc in existing.docs) {
      batch.delete(doc.reference);
    }
    await batch.commit();
  }
}

/// Reads the signed-in citizen's UID. Replaced in tests.
typedef CurrentUid = String? Function();

/// Registers this Android device for push notifications (US-27).
///
/// The service only collects the permission and the FCM token. Sending a
/// notification for a report change belongs to the worker.
class PushTokenService {
  PushTokenService({
    PushMessagingGateway? messaging,
    PushTokenStore? store,
    PushTokenStore? responderStore,
    PushDeviceIdProvider? deviceId,
    CurrentUid? currentUid,
    this.supportedOverride,
  }) : _messaging = messaging ?? const FirebasePushMessaging(),
       _store = store ?? const FirestorePushTokenStore(),
       _responderStore =
           responderStore ??
           const FirestorePushTokenStore(rootCollection: 'responder_devices'),
       _deviceId = deviceId ?? const PrefsPushDeviceIdProvider(),
       _currentUid = currentUid ?? _firebaseUid;

  static final PushTokenService instance = PushTokenService();

  final PushMessagingGateway _messaging;
  final PushTokenStore _store;
  final PushTokenStore _responderStore;
  final PushDeviceIdProvider _deviceId;
  final CurrentUid _currentUid;

  /// Set by a test to stand in for the platform check.
  final bool? supportedOverride;

  StreamSubscription<String>? _refreshSubscription;
  String? _listenedUid;
  PushTokenStore? _listenedStore;

  /// Bumped whenever the listener is replaced or stopped, so a callback from
  /// an older session cannot write a token.
  int _generation = 0;

  static String? _firebaseUid() {
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  /// Android is the only platform wired for push in this build.
  bool get isSupported =>
      supportedOverride ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  /// Registers the device for a session that just signed in.
  ///
  /// A staff session cancels any old citizen listener and stores no citizen
  /// token. When [isResponder] is true, an active ward officer or field worker
  /// registers under `responder_devices` for emergency responder alerts.
  Future<PushRegistration> startForSignedInUser({
    required bool isStaff,
    bool isResponder = false,
  }) async {
    if (isStaff) {
      if (isResponder) return startForSignedInResponder();
      await stop();
      return const PushRegistration(PushRegistrationStatus.staffSession);
    }
    return startForCurrentCitizen();
  }

  /// Registers the signed-in citizen and keeps listening for a token rotation.
  ///
  /// Safe to call on every start-up and after every citizen sign-in: an
  /// unchanged token overwrites the same document.
  Future<PushRegistration> startForCurrentCitizen() async {
    final registration = await syncForCurrentCitizen();
    if (registration.isRegistered) _listenForTokenRefresh(_store);
    return registration;
  }

  /// Registers an active responder device and keeps listening for rotation.
  ///
  /// The server rules accept the write only for an active `field_workers`
  /// account or an active `ward_officers` account.
  static const Duration _tokenTimeout = Duration(seconds: 15);
  static const Duration _firestoreTimeout = Duration(seconds: 15);

  Future<PushRegistration> startForSignedInResponder() async {
    debugPrint('[US38] startForSignedInResponder: entry');
    final registration = await syncForCurrentResponder();
    debugPrint(
      '[US38] startForSignedInResponder: exit status=${registration.status.name}',
    );
    if (registration.isRegistered) {
      _listenForTokenRefresh(_responderStore);
    }
    return registration;
  }

  Future<PushRegistration> syncForCurrentResponder({String? uid}) async {
    debugPrint('[US38] syncForCurrentResponder: start');
    if (!isSupported) {
      debugPrint(
        '[US38] early return: unsupported (platform is not Android)',
      );
      return const PushRegistration(PushRegistrationStatus.unsupported);
    }

    final responder = (uid ?? _currentUid())?.trim() ?? '';
    debugPrint(
      '[US38] signed-in uid: ${responder.isEmpty ? '(none)' : responder}',
    );
    if (responder.isEmpty) {
      debugPrint('[US38] early return: unavailable (no signed-in uid)');
      return const PushRegistration(PushRegistrationStatus.unavailable);
    }

    bool? granted;
    debugPrint('[US38] permission request: start');
    try {
      granted = await _messaging.requestPermission();
      debugPrint('[US38] permission request: result=$granted');
    } catch (error) {
      debugPrint('[US38] permission request: exception $error');
      debugPrint('Push permission request failed: $error');
      return const PushRegistration(PushRegistrationStatus.unavailable);
    }
    if (granted == false) {
      debugPrint(
        '[US38] early return: denied (notification permission refused)',
      );
      await _removeDeviceFrom(_responderStore, responder);
      return const PushRegistration(PushRegistrationStatus.denied);
    }

    try {
      debugPrint('[US38] FCM token retrieval: start');
      final String? rawToken;
      try {
        rawToken = await _messaging.currentToken().timeout(_tokenTimeout);
      } on TimeoutException {
        debugPrint(
          '[US38] FCM token retrieval: timed out after '
          '${_tokenTimeout.inSeconds}s',
        );
        return const PushRegistration(PushRegistrationStatus.unavailable);
      } catch (error) {
        debugPrint('[US38] FCM token retrieval: exception $error');
        return const PushRegistration(PushRegistrationStatus.unavailable);
      }
      final token = (rawToken ?? '').trim();
      debugPrint(
        '[US38] FCM token retrieval: completed, empty=${token.isEmpty}',
      );
      if (token.isEmpty) {
        debugPrint('[US38] early return: failed (empty FCM token)');
        return const PushRegistration(PushRegistrationStatus.failed);
      }

      debugPrint('[US38] device id retrieval: start');
      final deviceId = (await _deviceId.deviceId()).trim();
      debugPrint(
        '[US38] device id retrieval: done, empty=${deviceId.isEmpty}',
      );
      if (deviceId.isEmpty) {
        debugPrint('[US38] early return: unavailable (empty device id)');
        return const PushRegistration(PushRegistrationStatus.unavailable);
      }

      debugPrint(
        '[US38] Firestore responder write: start '
        'responder_devices/$responder/devices (deviceId=$deviceId)',
      );
      try {
        await _responderStore
            .save(
              PushTokenRecord(
                uid: responder,
                token: token,
                deviceId: deviceId,
                platform: PushTokenRecord.android,
                updatedAt: DateTime.now(),
              ),
            )
            .timeout(_firestoreTimeout);
      } on TimeoutException {
        debugPrint(
          '[US38] Firestore responder write: timed out after '
          '${_firestoreTimeout.inSeconds}s',
        );
        return const PushRegistration(PushRegistrationStatus.unavailable);
      } catch (error) {
        debugPrint('[US38] Firestore responder write: failed $error');
        return const PushRegistration(PushRegistrationStatus.unavailable);
      }
      debugPrint(
        '[US38] Firestore responder write: success '
        'responder_devices/$responder/devices',
      );
      return const PushRegistration(PushRegistrationStatus.registered);
    } catch (error) {
      debugPrint('[US38] responder registration failed: $error');
      debugPrint('Responder push registration failed: $error');
      return const PushRegistration(PushRegistrationStatus.unavailable);
    }
  }

  /// Deletes this installation's responder token rows. Called on staff sign-out.
  Future<void> unregisterResponder({String? uid}) async {
    final responder = (uid ?? _currentUid())?.trim() ?? '';
    if (responder.isEmpty) return;
    await _removeDeviceFrom(_responderStore, responder);
  }

  Future<PushRegistration> syncForCurrentCitizen({String? uid}) async {
    if (!isSupported) {
      return const PushRegistration(PushRegistrationStatus.unsupported);
    }

    final citizen = (uid ?? _currentUid())?.trim() ?? '';
    if (citizen.isEmpty) {
      return const PushRegistration(PushRegistrationStatus.unavailable);
    }

    bool? granted;
    try {
      granted = await _messaging.requestPermission();
    } catch (error) {
      debugPrint('Push permission request failed: $error');
      return const PushRegistration(PushRegistrationStatus.unavailable);
    }
    if (granted == false) {
      // Permission was revoked, so this device cannot show an alert. Drop its
      // rows instead of leaving a token the worker keeps sending to.
      await _removeDeviceQuietly(citizen);
      return const PushRegistration(PushRegistrationStatus.denied);
    }

    try {
      if (!await _store.pushEnabled(citizen)) {
        await _store.removeAll(citizen);
        return const PushRegistration(PushRegistrationStatus.disabled);
      }

      final token = (await _messaging.currentToken())?.trim() ?? '';
      if (token.isEmpty) {
        return const PushRegistration(PushRegistrationStatus.failed);
      }

      final deviceId = (await _deviceId.deviceId()).trim();
      if (deviceId.isEmpty) {
        return const PushRegistration(PushRegistrationStatus.unavailable);
      }

      await _store.save(
        PushTokenRecord(
          uid: citizen,
          token: token,
          deviceId: deviceId,
          platform: PushTokenRecord.android,
          updatedAt: DateTime.now(),
        ),
      );
      return const PushRegistration(PushRegistrationStatus.registered);
    } catch (error) {
      // Firebase may be unavailable, offline, or the rules may refuse the write.
      debugPrint('Push token registration failed: $error');
      return const PushRegistration(PushRegistrationStatus.unavailable);
    }
  }

  /// Deletes this installation's saved token rows. Called on sign-out.
  ///
  /// The rows are found by device id, so this works even when FCM has no token
  /// for the session. Another phone of the same citizen keeps its rows.
  Future<void> unregister({String? uid}) async {
    final citizen = (uid ?? _currentUid())?.trim() ?? '';
    if (citizen.isEmpty) return;

    try {
      final deviceId = (await _deviceId.deviceId()).trim();
      if (deviceId.isEmpty) return;
      await _store.removeDevice(uid: citizen, deviceId: deviceId);
    } catch (error) {
      debugPrint('Push token cleanup failed: $error');
    }
  }

  Future<void> _removeDeviceQuietly(String citizen) async {
    await _removeDeviceFrom(_store, citizen);
  }

  Future<void> _removeDeviceFrom(PushTokenStore store, String uid) async {
    try {
      final deviceId = (await _deviceId.deviceId()).trim();
      if (deviceId.isEmpty) return;
      await store
          .removeDevice(uid: uid, deviceId: deviceId)
          .timeout(_firestoreTimeout);
    } catch (error) {
      debugPrint('Push token cleanup failed: $error');
    }
  }

  /// Stops listening for token rotations, and invalidates any callback that is
  /// already in flight.
  Future<void> stop() async {
    _generation += 1;
    _listenedUid = null;
    _listenedStore = null;
    final subscription = _refreshSubscription;
    _refreshSubscription = null;
    await subscription?.cancel();
  }

  void _listenForTokenRefresh(PushTokenStore store) {
    final uid = (_currentUid() ?? '').trim();
    if (uid.isEmpty) return;
    if (_refreshSubscription != null &&
        _listenedUid == uid &&
        identical(_listenedStore, store)) {
      return;
    }

    // A different account or token store is active: drop the old listener.
    _refreshSubscription?.cancel();
    _refreshSubscription = null;

    final generation = ++_generation;
    _listenedUid = uid;
    _listenedStore = store;

    _refreshSubscription = _messaging.tokenRefreshes().listen(
      (token) async {
        if (generation != _generation) return;
        final current = (_currentUid() ?? '').trim();
        if (current != uid) return;

        final trimmed = token.trim();
        if (trimmed.isEmpty) return;
        try {
          final deviceId = (await _deviceId.deviceId()).trim();
          if (deviceId.isEmpty) return;
          if (generation != _generation) return;
          await store.save(
            PushTokenRecord(
              uid: uid,
              token: trimmed,
              deviceId: deviceId,
              platform: PushTokenRecord.android,
              updatedAt: DateTime.now(),
            ),
          );
        } catch (error) {
          debugPrint('Push token refresh could not be saved: $error');
        }
      },
      onError: (Object error) {
        debugPrint('Push token refresh stream failed: $error');
      },
    );
  }
}
