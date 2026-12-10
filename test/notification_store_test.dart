import 'package:flutter_test/flutter_test.dart';
import 'package:projectnagarsathi/models/app_notification.dart';
import 'package:projectnagarsathi/services/notification_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

AppNotification _note(
  String id, {
  bool read = false,
  AppNotificationType type = AppNotificationType.submitted,
}) {
  return AppNotification(
    id: id,
    type: type,
    title: 'Title $id',
    body: 'Body $id',
    createdAt: DateTime(2026, 12, 10, 9, 30),
    read: read,
    reportId: 'r-$id',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    NotificationStore.instance.resetForTest();
  });

  test('adds newest first and counts unread messages', () async {
    final store = NotificationStore.instance;
    await store.add(_note('a'));
    await store.add(_note('b'));

    expect(store.items.map((item) => item.id), ['b', 'a']);
    expect(store.unreadCount, 2);
  });

  test('ignores a repeated id', () async {
    final store = NotificationStore.instance;
    await store.add(_note('a'));
    await store.add(_note('a'));

    expect(store.items.length, 1);
  });

  test('marks one message and all messages as read', () async {
    final store = NotificationStore.instance;
    await store.add(_note('a'));
    await store.add(_note('b'));

    await store.markRead('a');
    expect(store.unreadCount, 1);

    await store.markAllRead();
    expect(store.unreadCount, 0);
  });

  test('keeps the list on the phone between loads', () async {
    await NotificationStore.instance.add(_note('a'));

    NotificationStore.instance.resetForTest();
    await NotificationStore.instance.reload();

    expect(NotificationStore.instance.items.single.id, 'a');
  });

  test('caps the list at fifty messages', () async {
    final store = NotificationStore.instance;
    for (var index = 0; index < 55; index++) {
      await store.add(_note('n$index'));
    }

    expect(store.items.length, NotificationStore.maxItems);
    expect(store.items.first.id, 'n54');
  });

  test('builds a message from push data', () {
    final message = AppNotification.fromPushData(
      {
        'type': 'report_resolved',
        'title': 'Report resolved',
        'body': 'Ward 16 marked it done.',
        'reportId': 'r-1',
      },
      id: 'm-1',
    );

    expect(message.type, AppNotificationType.resolved);
    expect(message.reportId, 'r-1');
    expect(message.title, 'Report resolved');
  });

  test('round-trips through JSON', () {
    final original = _note('a');
    final restored = AppNotification.fromJson(original.toJson());

    expect(restored, isNotNull);
    expect(restored!.id, original.id);
    expect(restored.type, original.type);
    expect(restored.reportId, original.reportId);
    expect(restored.createdAt, original.createdAt);
  });
}
