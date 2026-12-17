import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:projectnagarsathi/repo/push_token_service.dart';

class _FakeMessaging implements PushMessagingGateway {
  bool? permission = true;
  String? token = 'token-alpha';
  bool permissionAsked = false;

  final StreamController<String> refreshes =
      StreamController<String>.broadcast();

  @override
  Future<bool?> requestPermission() async {
    permissionAsked = true;
    return permission;
  }

  @override
  Future<String?> currentToken() async => token;

  @override
  Stream<String> tokenRefreshes() => refreshes.stream;

  Future<void> rotate(String next) async {
    token = next;
    refreshes.add(next);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
  }
}

/// In-memory stand-in for `users/{uid}/devices`.
///
/// `save` prunes only the rows of the same device id, exactly like
/// `FirestorePushTokenStore`, so a second device keeps its row.
class _FakeStore implements PushTokenStore {
  bool enabled = true;
  bool failSaves = false;
  int removeAllCalls = 0;
  int removeDeviceCalls = 0;
  final Map<String, PushTokenRecord> saved = <String, PushTokenRecord>{};

  @override
  Future<bool> pushEnabled(String uid) async => enabled;

  @override
  Future<void> save(PushTokenRecord record) async {
    if (failSaves) throw StateError('offline');
    saved[record.token] = record;
    saved.removeWhere(
      (token, value) =>
          token != record.token && value.deviceId == record.deviceId,
    );
  }

  @override
  Future<void> removeDevice({
    required String uid,
    required String deviceId,
  }) async {
    removeDeviceCalls++;
    saved.removeWhere((token, value) => value.deviceId == deviceId);
  }

  @override
  Future<void> removeAll(String uid) async {
    removeAllCalls++;
    saved.clear();
  }
}

class _FixedDeviceId implements PushDeviceIdProvider {
  _FixedDeviceId(this.value);

  final String value;

  @override
  Future<String> deviceId() async => value;
}

void main() {
  const citizen = 'citizen-1';

  late _FakeMessaging messaging;
  late _FakeStore store;
  late String? signedInUid;
  late PushTokenService service;

  PushTokenService build({String deviceId = 'device-a'}) => PushTokenService(
    messaging: messaging,
    store: store,
    deviceId: _FixedDeviceId(deviceId),
    currentUid: () => signedInUid,
    supportedOverride: true,
  );

  setUp(() {
    messaging = _FakeMessaging();
    store = _FakeStore();
    signedInUid = citizen;
    service = build();
  });

  tearDown(() async {
    await service.stop();
    await messaging.refreshes.close();
  });

  group('PushTokenService registration', () {
    test('saves the device token and its installation id', () async {
      final result = await service.startForCurrentCitizen();

      expect(result.status, PushRegistrationStatus.registered);
      expect(result.isRegistered, isTrue);
      expect(messaging.permissionAsked, isTrue);
      expect(store.saved.keys, ['token-alpha']);
      expect(store.saved['token-alpha']!.uid, citizen);
      expect(store.saved['token-alpha']!.deviceId, 'device-a');
      expect(store.saved['token-alpha']!.platform, PushTokenRecord.android);
    });

    test('saves nothing when the citizen denies permission', () async {
      messaging.permission = false;

      final result = await service.startForCurrentCitizen();

      expect(result.status, PushRegistrationStatus.denied);
      expect(store.saved, isEmpty);
    });

    test('removes this device rows when permission was revoked', () async {
      await service.startForCurrentCitizen();
      expect(store.saved, hasLength(1));

      messaging.permission = false;
      final result = await service.syncForCurrentCitizen();

      expect(result.status, PushRegistrationStatus.denied);
      expect(store.removeDeviceCalls, 1);
      expect(store.saved, isEmpty);
    });

    test('removes saved tokens when push is off in the profile', () async {
      store.enabled = false;

      final result = await service.startForCurrentCitizen();

      expect(result.status, PushRegistrationStatus.disabled);
      expect(store.removeAllCalls, 1);
      expect(store.saved, isEmpty);
    });

    test('does nothing on an unsupported platform', () async {
      final androidOnly = PushTokenService(
        messaging: messaging,
        store: store,
        deviceId: _FixedDeviceId('device-a'),
        currentUid: () => citizen,
        supportedOverride: false,
      );

      final result = await androidOnly.startForCurrentCitizen();

      expect(result.status, PushRegistrationStatus.unsupported);
      expect(messaging.permissionAsked, isFalse);
      expect(store.saved, isEmpty);
    });

    test('reports unavailable when no citizen is signed in', () async {
      signedInUid = null;

      final result = await service.startForCurrentCitizen();

      expect(result.status, PushRegistrationStatus.unavailable);
      expect(store.saved, isEmpty);
    });

    test('reports failed when the device has no token yet', () async {
      messaging.token = null;

      final result = await service.startForCurrentCitizen();

      expect(result.status, PushRegistrationStatus.failed);
      expect(store.saved, isEmpty);
    });

    test('reports unavailable when the token cannot be saved', () async {
      store.failSaves = true;

      final result = await service.startForCurrentCitizen();

      expect(result.status, PushRegistrationStatus.unavailable);
    });
  });

  group('PushTokenService multiple devices', () {
    test('two devices keep two token documents', () async {
      await service.startForCurrentCitizen();
      final tablet = build(deviceId: 'device-b');
      messaging.token = 'token-tablet';
      await tablet.startForCurrentCitizen();

      expect(store.saved.keys.toSet(), {'token-alpha', 'token-tablet'});
      expect(store.saved['token-alpha']!.deviceId, 'device-a');
      expect(store.saved['token-tablet']!.deviceId, 'device-b');
      await tablet.stop();
    });

    test('a rotation on device A leaves device B untouched', () async {
      await service.startForCurrentCitizen();
      final tablet = build(deviceId: 'device-b');
      messaging.token = 'token-tablet';
      await tablet.startForCurrentCitizen();
      await tablet.stop();

      await messaging.rotate('token-alpha-2');

      expect(
        store.saved.keys.toSet(),
        {'token-alpha-2', 'token-tablet'},
      );
      expect(store.saved['token-tablet']!.deviceId, 'device-b');
    });

    test('signing out on device A keeps device B token', () async {
      await service.startForCurrentCitizen();
      final tablet = build(deviceId: 'device-b');
      messaging.token = 'token-tablet';
      await tablet.startForCurrentCitizen();
      await tablet.stop();

      await service.stop();
      await service.unregister();

      expect(store.saved.keys, ['token-tablet']);
      expect(store.removeAllCalls, 0);
    });
  });

  group('PushTokenService session lifecycle', () {
    test('an in-session sign-in registers the device', () async {
      signedInUid = null;
      final signedOut = await service.startForSignedInUser(isStaff: false);
      expect(signedOut.status, PushRegistrationStatus.unavailable);
      expect(store.saved, isEmpty);

      signedInUid = citizen;
      final result = await service.startForSignedInUser(isStaff: false);

      expect(result.status, PushRegistrationStatus.registered);
      expect(store.saved.keys, ['token-alpha']);
    });

    test('a staff session stores no citizen token', () async {
      await service.startForCurrentCitizen();
      store.saved.clear();

      final result = await service.startForSignedInUser(isStaff: true);

      expect(result.status, PushRegistrationStatus.staffSession);
      expect(store.saved, isEmpty);
      await messaging.rotate('token-after-staff');
      expect(store.saved, isEmpty);
    });

    test('sign-out stops the listener, so a later rotation writes nothing', () async {
      await service.startForCurrentCitizen();
      store.saved.clear();

      await service.stop();
      await messaging.rotate('token-after-signout');

      expect(store.saved, isEmpty);
    });

    test('a rotation after the uid changes writes nothing for the old uid', () async {
      await service.startForCurrentCitizen();
      store.saved.clear();

      // No stop(): the callback itself must check the current session.
      signedInUid = null;
      await messaging.rotate('token-late');

      expect(store.saved, isEmpty);
    });

    test('a new citizen gets a fresh listener', () async {
      await service.startForCurrentCitizen();
      await service.unregister();

      const other = 'citizen-2';
      signedInUid = other;
      messaging.token = 'token-other';
      final result = await service.startForCurrentCitizen();
      expect(result.status, PushRegistrationStatus.registered);

      await messaging.rotate('token-other-2');

      expect(store.saved.keys, ['token-other-2']);
      expect(store.saved['token-other-2']!.uid, other);
    });
  });

  group('PushTokenService sign-out', () {
    test('unregister deletes only this device rows', () async {
      await service.startForCurrentCitizen();

      await service.unregister();

      expect(store.removeDeviceCalls, 1);
      expect(store.removeAllCalls, 0);
      expect(store.saved, isEmpty);
    });

    test('unregister works without an FCM token', () async {
      await service.startForCurrentCitizen();
      messaging.token = null;

      await service.unregister();

      expect(store.removeDeviceCalls, 1);
      expect(store.saved, isEmpty);
    });

    test('unregister keeps its own failures quiet', () async {
      final failing = PushTokenService(
        messaging: messaging,
        store: _ThrowingStore(),
        deviceId: _FixedDeviceId('device-a'),
        currentUid: () => citizen,
        supportedOverride: true,
      );

      await expectLater(failing.unregister(), completes);
    });

    test('unregister does nothing when nobody is signed in', () async {
      signedInUid = null;

      await service.unregister();

      expect(store.removeDeviceCalls, 0);
      expect(store.removeAllCalls, 0);
    });
  });

  group('PushTokenRecord', () {
    test('stores uid, device id, platform and a server timestamp', () {
      final record = PushTokenRecord(
        uid: citizen,
        token: 'token-alpha',
        deviceId: 'device-a',
        platform: PushTokenRecord.android,
        updatedAt: DateTime.utc(2026, 12, 14, 9, 30),
      );

      final json = record.toJson();

      expect(json['uid'], citizen);
      expect(json['token'], 'token-alpha');
      expect(json['deviceId'], 'device-a');
      expect(json['platform'], 'android');
      expect(json['updatedAt'], isA<Timestamp>());
    });

    test('debug output leaves the token out', () {
      final record = PushTokenRecord(
        uid: citizen,
        token: 'token-alpha',
        deviceId: 'device-a',
        platform: PushTokenRecord.android,
        updatedAt: DateTime.utc(2026, 12, 14),
      );

      expect(record.toString(), isNot(contains('token-alpha')));
      expect(record.toString(), contains(citizen));
    });
  });
}

class _ThrowingStore implements PushTokenStore {
  @override
  Future<bool> pushEnabled(String uid) async => true;

  @override
  Future<void> save(PushTokenRecord record) async {
    throw StateError('write refused');
  }

  @override
  Future<void> removeDevice({
    required String uid,
    required String deviceId,
  }) async {
    throw StateError('delete refused');
  }

  @override
  Future<void> removeAll(String uid) async {
    throw StateError('delete refused');
  }
}
