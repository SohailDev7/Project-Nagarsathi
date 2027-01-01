import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:projectnagarsathi/viewmodel/notifications_view_model.dart';
import 'package:projectnagarsathi/model/app_notification.dart';
import 'package:projectnagarsathi/repo/notification_history_service.dart';

class _FakeHistoryService extends NotificationHistoryService {
  _FakeHistoryService({this.streams = const []});

  final List<Stream<List<ReportNotification>>> streams;
  final List<(String, String)> markReadCalls = [];
  final List<String> markAllReadCalls = [];
  int watchCalls = 0;
  bool failRead = false;
  bool failAll = false;

  @override
  Stream<List<ReportNotification>> watch(String uid) {
    final index = watchCalls < streams.length ? watchCalls : streams.length - 1;
    watchCalls++;
    return streams[index];
  }

  @override
  Future<void> markRead(String uid, String notificationId) async {
    if (failRead) throw Exception('network');
    markReadCalls.add((uid, notificationId));
  }

  @override
  Future<void> markAllRead(String uid) async {
    if (failAll) throw Exception('network');
    markAllReadCalls.add(uid);
  }
}

ReportNotification _notification(
  String id, {
  bool read = false,
  String type = reportStatusNotificationType,
  String reportId = 'rep_1',
  String? commentId,
}) {
  return ReportNotification(
    id: id,
    title: 'Report update $id',
    body: 'Body $id',
    type: type,
    reportId: reportId,
    trackingCode: 'NS-MGK31S',
    read: read,
    createdAt: DateTime.utc(2026, 12, 15, 9),
    commentId: commentId,
  );
}

void main() {
  test('loads notifications from the signed-in citizen stream', () async {
    final controller = StreamController<List<ReportNotification>>();
    final service = _FakeHistoryService(streams: [controller.stream]);
    final vm = NotificationsViewModel(
      service: service,
      providedUid: 'citizen-1',
    );
    addTearDown(vm.dispose);

    vm.start();
    expect(vm.loading, isTrue);

    controller.add([
      _notification('newest'),
      _notification('older'),
      _notification('oldest', read: true),
    ]);
    await Future<void>.delayed(Duration.zero);

    expect(vm.loading, isFalse);
    expect(vm.loadError, isNull);
    expect(vm.notifications.map((e) => e.id), ['newest', 'older', 'oldest']);
    expect(vm.unreadCount, 2);
    expect(vm.hasUnread, isTrue);
    expect(service.watchCalls, 1);
    await controller.close();
  });

  test('shows an auth error when no citizen is signed in', () async {
    final service = _FakeHistoryService();
    final vm = NotificationsViewModel(service: service, providedUid: '');
    addTearDown(vm.dispose);

    vm.start();
    await Future<void>.delayed(Duration.zero);

    expect(vm.loading, isFalse);
    expect(vm.loadError, NotificationsViewModel.unauthenticatedError);
    expect(vm.isUnauthenticated, isTrue);
    expect(service.watchCalls, 0);
  });

  test('shows a load error and retries on a fresh subscription', () async {
    final failed = Stream<List<ReportNotification>>.error(Exception('offline'));
    final service = _FakeHistoryService(
      streams: [failed, Stream.value([_notification('row')])],
    );
    final vm = NotificationsViewModel(
      service: service,
      providedUid: 'citizen-1',
    );
    addTearDown(vm.dispose);

    vm.start();
    await Future<void>.delayed(Duration.zero);
    expect(vm.loading, isFalse);
    expect(vm.loadError, NotificationsViewModel.loadFailedError);

    vm.retry();
    await Future<void>.delayed(Duration.zero);
    expect(vm.loadError, isNull);
    expect(vm.notifications.map((e) => e.id), ['row']);
    expect(service.watchCalls, 2);
  });

  test('markRead updates the row at once and calls the service for own uid', () async {
    final controller = StreamController<List<ReportNotification>>();
    final service = _FakeHistoryService(streams: [controller.stream]);
    final vm = NotificationsViewModel(
      service: service,
      providedUid: 'citizen-1',
    );
    addTearDown(vm.dispose);

    vm.start();
    controller.add([_notification('row_1'), _notification('row_2')]);
    await Future<void>.delayed(Duration.zero);

    final ok = await vm.markRead('row_1');
    expect(ok, isTrue);
    expect(service.markReadCalls, [('citizen-1', 'row_1')]);
    expect(vm.notifications.first.read, isTrue);
    expect(vm.notifications.last.read, isFalse);
    expect(vm.unreadCount, 1);
    expect(vm.actionError, isNull);

    // Already read: no second write.
    expect(await vm.markRead('row_1'), isTrue);
    expect(service.markReadCalls.length, 1);
    await controller.close();
  });

  test('markRead rolls back and reports failure when the write fails', () async {
    final controller = StreamController<List<ReportNotification>>();
    final service = _FakeHistoryService(streams: [controller.stream]);
    final vm = NotificationsViewModel(
      service: service,
      providedUid: 'citizen-1',
    );
    addTearDown(vm.dispose);

    vm.start();
    controller.add([_notification('row_1')]);
    await Future<void>.delayed(Duration.zero);
    service.failRead = true;

    final ok = await vm.markRead('row_1');
    expect(ok, isFalse);
    expect(vm.notifications.single.read, isFalse);
    expect(vm.actionError, NotificationsViewModel.actionFailedError);
    expect(await vm.markRead('missing'), isFalse);
    await controller.close();
  });

  test('markAllRead marks every unread row and calls the service once', () async {
    final controller = StreamController<List<ReportNotification>>();
    final service = _FakeHistoryService(streams: [controller.stream]);
    final vm = NotificationsViewModel(
      service: service,
      providedUid: 'citizen-1',
    );
    addTearDown(vm.dispose);

    vm.start();
    controller.add([
      _notification('row_1'),
      _notification('row_2'),
      _notification('row_3', read: true),
    ]);
    await Future<void>.delayed(Duration.zero);

    expect(await vm.markAllRead(), isTrue);
    expect(service.markAllReadCalls, ['citizen-1']);
    expect(vm.notifications.every((item) => item.read), isTrue);
    expect(vm.unreadCount, 0);
    expect(vm.hasUnread, isFalse);

    // Nothing unread left: no extra write.
    expect(await vm.markAllRead(), isTrue);
    expect(service.markAllReadCalls.length, 1);
    await controller.close();
  });

  test('markAllRead restores the previous state on failure', () async {
    final controller = StreamController<List<ReportNotification>>();
    final service = _FakeHistoryService(streams: [controller.stream]);
    final vm = NotificationsViewModel(
      service: service,
      providedUid: 'citizen-1',
    );
    addTearDown(vm.dispose);

    vm.start();
    controller.add([_notification('row_1'), _notification('row_2')]);
    await Future<void>.delayed(Duration.zero);
    service.failAll = true;

    expect(await vm.markAllRead(), isFalse);
    expect(vm.notifications.every((item) => item.isUnread), isTrue);
    expect(vm.unreadCount, 2);
    expect(vm.actionError, NotificationsViewModel.actionFailedError);
    await controller.close();
  });
}
