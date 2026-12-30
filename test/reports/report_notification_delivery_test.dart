import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectnagarsathi/model/app_notification.dart';
import 'package:projectnagarsathi/repo/notification_store.dart';
import 'package:projectnagarsathi/repo/release_notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _statuses = [
  'under_review',
  'accepted',
  'assigned',
  'in_progress',
  'resolved',
];

String _bodyFor(String status) => switch (status) {
  'under_review' => 'Your report is now under review.',
  'accepted' => 'Your report is now accepted by the ward.',
  'assigned' => 'Your report is now assigned to a field team.',
  'in_progress' => 'Your report is now in progress.',
  _ => 'Your report is now resolved.',
};

RemoteMessage _statusMessage(String status, {bool withNotification = true}) {
  return RemoteMessage(
    notification: withNotification
        ? RemoteNotification(
            title: 'Report NS-MGK31S update',
            body: _bodyFor(status),
          )
        : null,
    data: {
      'type': 'report_status',
      'reportId': 'rep_1',
      'trackingCode': 'NS-MGK31S',
      'status': status,
      'phase': status == 'accepted' || status == 'under_review'
          ? 'assigned'
          : status,
      'notificationId': 'report_status_rep_1_${status}_stamp',
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final service = ReleaseNotificationService.instance;
  late List<ReportNotificationPayload> banners;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'notif_push_enabled': true,
    });
    NotificationStore.instance.resetForTest();
    banners = <ReportNotificationPayload>[];
    service.debugReportBannerShower =
        (payload, {bool background = false}) async {
          banners.add(payload);
        };
  });

  tearDown(() {
    service.debugReportBannerShower = null;
  });

  test(
    'each of the five phases shows an immediate banner and fills the bell',
    () async {
      for (final status in _statuses) {
        final handled = await service.handleForegroundMessage(
          _statusMessage(status),
        );
        expect(handled, isTrue, reason: status);
      }

      expect(banners.map((item) => item.status).toList(), _statuses);
      expect(banners.map((item) => item.body).toList(), [
        for (final status in _statuses) _bodyFor(status),
      ]);
      expect(NotificationStore.instance.items.map((item) => item.id).toSet(), {
        for (final status in _statuses) 'report_status_rep_1_${status}_stamp',
      });
      expect(NotificationStore.instance.items.length, 5);
      expect(NotificationStore.instance.unreadCount, 5);
    },
  );

  test(
    'a repeated delivery does not add a second bell row or banner',
    () async {
      await service.handleForegroundMessage(_statusMessage('in_progress'));
      await service.handleForegroundMessage(_statusMessage('in_progress'));

      expect(banners.length, 1);
      expect(NotificationStore.instance.items.length, 1);
    },
  );

  test('push off keeps the bell row but shows no banner', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'notif_push_enabled': false,
    });

    final handled = await service.handleForegroundMessage(
      _statusMessage('in_progress'),
    );

    expect(handled, isTrue);
    expect(banners, isEmpty);
    expect(NotificationStore.instance.items.length, 1);
    expect(
      NotificationStore.instance.items.single.body,
      contains('in progress'),
    );
  });

  test(
    'data-only legacy report_update message still fills bell and banner',
    () async {
      final message = RemoteMessage(
        notification: null,
        messageId: 'msg-legacy-1',
        data: const {
          'type': 'report_update',
          'reportId': 'rep_1',
          'title': 'Work started on your report',
          'body': 'Your report is now In Progress.',
        },
      );

      final handled = await service.handleForegroundMessage(message);

      expect(handled, isTrue);
      expect(banners.length, 1);
      expect(banners.single.type, reportStatusNotificationType);
      expect(NotificationStore.instance.items.single.id, 'msg-legacy-1');
    },
  );

  test('local popup ids are unique per phase and stable per event', () {
    final ids = <int>[];
    for (final status in _statuses) {
      final message = _statusMessage(status);
      final payload = ReleaseNotificationService.reportPayloadFromMessage(
        message,
      )!;
      ids.add(
        ReleaseNotificationService.notificationIdForLocalPayload(
          payload.toLocalPayload(),
        ),
      );
    }
    expect(ids.toSet().length, _statuses.length);

    final first = ReleaseNotificationService.reportPayloadFromMessage(
      _statusMessage('in_progress'),
    )!;
    final repeat = ReportNotificationPayload(
      type: first.type,
      reportId: first.reportId,
      title: 'Updated copy',
      body: 'Updated copy',
      notificationId: first.notificationId,
    );
    expect(
      ReleaseNotificationService.notificationIdForLocalPayload(
        repeat.toLocalPayload(),
      ),
      ids[_statuses.indexOf('in_progress')],
    );
  });
}
