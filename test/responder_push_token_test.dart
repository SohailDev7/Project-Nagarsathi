import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:projectnagarsathi/repo/push_token_service.dart';

class _FakeMessaging implements PushMessagingGateway {
  bool? permission = true;
  String? token = 'token-responder';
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

class _FakeStore implements PushTokenStore {
  bool enabled = true;
  int removeDeviceCalls = 0;
  int removeAllCalls = 0;
  final Map<String, PushTokenRecord> saved = <String, PushTokenRecord>{};

  @override
  Future<bool> pushEnabled(String uid) async => enabled;

  @override
  Future<void> save(PushTokenRecord record) async {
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
  const _FixedDeviceId(this.value);

  final String value;

  @override
  Future<String> deviceId() async => value;
}

void main() {
  late _FakeMessaging messaging;
  late _FakeStore citizenStore;
  late _FakeStore responderStore;
  late String? signedInUid;
  late PushTokenService service;

  setUp(() {
    messaging = _FakeMessaging();
    citizenStore = _FakeStore();
    responderStore = _FakeStore();
    signedInUid = 'officer-1';
    service = PushTokenService(
      messaging: messaging,
      store: citizenStore,
      responderStore: responderStore,
      deviceId: const _FixedDeviceId('device-staff'),
      currentUid: () => signedInUid,
      supportedOverride: true,
    );
  });

  tearDown(() async {
    await service.stop();
    await messaging.refreshes.close();
  });

  test('responder registration saves only in the responder store', () async {
    final result = await service.startForSignedInResponder();

    expect(result.status, PushRegistrationStatus.registered);
    expect(messaging.permissionAsked, isTrue);
    expect(citizenStore.saved, isEmpty);
    expect(responderStore.saved.keys, ['token-responder']);
    expect(responderStore.saved['token-responder']!.uid, 'officer-1');
    expect(responderStore.saved['token-responder']!.deviceId, 'device-staff');
  });

  test('a responder registers even when citizen push pref is off', () async {
    citizenStore.enabled = false;

    final result = await service.startForSignedInResponder();

    expect(result.status, PushRegistrationStatus.registered);
    expect(citizenStore.removeAllCalls, 0);
    expect(responderStore.saved, hasLength(1));
  });

  test('token rotation updates the responder store', () async {
    await service.startForSignedInResponder();

    await messaging.rotate('token-responder-2');

    expect(responderStore.saved.keys, ['token-responder-2']);
    expect(citizenStore.saved, isEmpty);
  });

  test('staff session without responder flag still stores no token', () async {
    final result = await service.startForSignedInUser(isStaff: true);

    expect(result.status, PushRegistrationStatus.staffSession);
    expect(citizenStore.saved, isEmpty);
    expect(responderStore.saved, isEmpty);
  });

  test('unregisterResponder removes only this device from responder store',
      () async {
    await service.startForSignedInResponder();

    await service.unregisterResponder();

    expect(responderStore.removeDeviceCalls, 1);
    expect(responderStore.removeAllCalls, 0);
    expect(responderStore.saved, isEmpty);
    expect(citizenStore.removeDeviceCalls, 0);
  });

  test('a denied permission removes this responder device row', () async {
    await service.startForSignedInResponder();
    messaging.permission = false;

    final result = await service.startForSignedInResponder();

    expect(result.status, PushRegistrationStatus.denied);
    expect(responderStore.saved, isEmpty);
  });
}
