import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectnagarsathi/model/app_notification.dart';
import 'package:projectnagarsathi/repo/release_notification_service.dart';

void main() {
  group('ReportNotificationPayload', () {
    test('parses status, comment and supporter payloads', () {
      final status = ReportNotificationPayload.tryParseData({
        'type': 'report_status',
        'reportId': 'rep_1',
        'trackingCode': 'NS-MGK31S',
      });
      expect(status, isNotNull);
      expect(status!.type, reportStatusNotificationType);
      expect(status.reportId, 'rep_1');
      expect(status.trackingCode, 'NS-MGK31S');
      expect(status.isComment, isFalse);
      expect(status.isSupporter, isFalse);

      final comment = ReportNotificationPayload.tryParseData({
        'type': 'report_comment',
        'reportId': 'rep_2',
        'trackingCode': 'NS-ABC123',
        'commentId': 'comment_9',
      });
      expect(comment!.isComment, isTrue);
      expect(comment.commentId, 'comment_9');

      final supporter = ReportNotificationPayload.tryParseData({
        'type': 'report_status_supporter',
        'reportId': 'rep_3',
      });
      expect(supporter!.isSupporter, isTrue);
      expect(supporter.isComment, isFalse);
      expect(supporter.trackingCode, isNull);

      final statusEvent = ReportNotificationPayload.tryParseData({
        'type': 'report_status',
        'reportId': 'rep_1',
        'notificationId': 'report_status_rep_1_in_progress_abc',
        'status': 'in_progress',
        'phase': 'in_progress',
      });
      expect(statusEvent, isNotNull);
      expect(
        statusEvent!.notificationId,
        'report_status_rep_1_in_progress_abc',
      );
      expect(statusEvent.status, 'in_progress');
      expect(statusEvent.phase, 'in_progress');

      // Legacy push-worker event names still parse as a report status.
      final legacy = ReportNotificationPayload.tryParseData({
        'type': 'report_resolved',
        'reportId': 'rep_1',
      });
      expect(legacy, isNotNull);
      expect(legacy!.type, reportStatusNotificationType);
    });

    test('rejects unknown types and missing or malformed report ids', () {
      expect(
        ReportNotificationPayload.tryParseData({
          'type': 'chat_message',
          'reportId': 'rep_1',
        }),
        isNull,
      );
      expect(
        ReportNotificationPayload.tryParseData({'type': 'report_status'}),
        isNull,
      );
      expect(
        ReportNotificationPayload.tryParseData({
          'type': 'report_status',
          'reportId': '../users/other',
        }),
        isNull,
      );
      expect(
        ReportNotificationPayload.tryParseData({
          'type': 'report_status',
          'reportId': 'ab',
        }),
        isNull,
      );
      expect(ReportNotificationPayload.tryParseData(const {}), isNull);
    });

    test('local payload round-trips and rejects other payloads', () {
      const payload = ReportNotificationPayload(
        type: reportCommentNotificationType,
        reportId: 'rep_1',
        trackingCode: 'NS-MGK31S',
        commentId: 'comment_7',
        title: 'New official comment',
        body: 'Official comment: We are on it.',
        notificationId: 'report_comment_rep_1_7',
        status: 'in_progress',
        phase: 'in_progress',
      );
      final encoded = payload.toLocalPayload();
      expect(encoded.startsWith(ReportNotificationPayload.localPrefix), isTrue);

      final decoded = ReportNotificationPayload.tryParseLocalPayload(encoded);
      expect(decoded, isNotNull);
      expect(decoded!.type, reportCommentNotificationType);
      expect(decoded.reportId, 'rep_1');
      expect(decoded.commentId, 'comment_7');
      expect(decoded.trackingCode, 'NS-MGK31S');
      expect(decoded.title, 'New official comment');
      expect(decoded.body, 'Official comment: We are on it.');
      expect(decoded.notificationId, 'report_comment_rep_1_7');
      expect(decoded.status, 'in_progress');
      expect(decoded.phase, 'in_progress');

      expect(
        ReportNotificationPayload.tryParseLocalPayload('github_release:v1.2'),
        isNull,
      );
      expect(
        ReportNotificationPayload.tryParseLocalPayload(
          '${ReportNotificationPayload.localPrefix}{bad json',
        ),
        isNull,
      );
      expect(ReportNotificationPayload.tryParseLocalPayload(null), isNull);
    });
  });

  group('ReportNotification', () {
    test('reads a stored history row with all display fields', () {
      final item = ReportNotification.tryFromMap(
        'report_status_rep_1_assigned',
        {
          'title': 'Report NS-MGK31S update',
          'body': 'Your report is now under review.',
          'type': 'report_status',
          'reportId': 'rep_1',
          'trackingCode': 'NS-MGK31S',
          'status': 'under_review',
          'phase': 'assigned',
          'read': false,
          'createdAt': Timestamp.fromDate(DateTime.utc(2026, 12, 15, 9, 30)),
        },
      );

      expect(item, isNotNull);
      expect(item!.id, 'report_status_rep_1_assigned');
      expect(item.title, 'Report NS-MGK31S update');
      expect(item.body, 'Your report is now under review.');
      expect(item.type, reportStatusNotificationType);
      expect(item.reportId, 'rep_1');
      expect(item.trackingCode, 'NS-MGK31S');
      expect(item.read, isFalse);
      expect(item.isUnread, isTrue);
      expect(item.hasReport, isTrue);
      expect(item.status, 'under_review');
      expect(item.createdAt!.toUtc(), DateTime.utc(2026, 12, 15, 9, 30));
      expect(item.toPayload()!.reportId, 'rep_1');
    });

    test('keeps comment context and copy on the routing payload', () {
      final item = ReportNotification.tryFromMap('comment_row', {
        'title': 'New official comment on report NS-MGK31S',
        'body': 'Official comment: We are on it.',
        'type': 'report_comment_supporter',
        'reportId': 'rep_1',
        'trackingCode': 'NS-MGK31S',
        'commentId': 'comment_7',
        'read': true,
        'createdAt': '2026-12-15T09:30:00.000Z',
      });

      expect(item!.read, isTrue);
      expect(item.isUnread, isFalse);
      final payload = item.toPayload()!;
      expect(payload.isComment, isTrue);
      expect(payload.isSupporter, isTrue);
      expect(payload.commentId, 'comment_7');
      expect(payload.title, item.title);
      expect(payload.body, item.body);
    });

    test('drops a row without copy and keeps a row without a valid report', () {
      expect(ReportNotification.tryFromMap('empty', const {}), isNull);
      expect(
        ReportNotification.tryFromMap('', {'title': 'Only title'}),
        isNull,
      );

      final orphan = ReportNotification.tryFromMap('orphan', {
        'title': 'Report update',
        'body': 'Body',
        'type': 'report_status',
        'reportId': 'bad/id',
      });
      expect(orphan, isNotNull);
      expect(orphan!.hasReport, isFalse);
      expect(orphan.toPayload(), isNull);
    });

    test('copyWith only changes the read state', () {
      final item = ReportNotification.tryFromMap('row', {
        'title': 'Report update',
        'body': 'Body',
        'type': 'report_status',
        'reportId': 'rep_1',
        'read': false,
      })!;
      final updated = item.copyWith(read: true);
      expect(updated.read, isTrue);
      expect(updated.id, item.id);
      expect(updated.title, item.title);
      expect(updated.reportId, item.reportId);
    });
  });

  group('ReleaseNotificationService report payload detection', () {
    test('extracts report payloads from FCM messages and leaves releases', () {
      final message = RemoteMessage(
        notification: const RemoteNotification(
          title: 'Report NS-MGK31S update',
          body: 'Your report is now under review.',
        ),
        data: const {
          'type': 'report_status',
          'reportId': 'rep_1',
          'trackingCode': 'NS-MGK31S',
        },
      );
      final payload = ReleaseNotificationService.reportPayloadFromMessage(
        message,
      );
      expect(payload, isNotNull);
      expect(payload!.type, reportStatusNotificationType);
      expect(payload.reportId, 'rep_1');
      expect(payload.title, 'Report NS-MGK31S update');
      expect(payload.body, 'Your report is now under review.');

      final release = RemoteMessage(
        notification: const RemoteNotification(
          title: 'NagarSathi v2.0.0 is available',
          body: 'Tap to update.',
        ),
        data: const {'type': 'github_release', 'tag': 'v2.0.0'},
      );
      expect(
        ReleaseNotificationService.reportPayloadFromMessage(release),
        isNull,
      );

      final badReport = RemoteMessage(data: const {'type': 'report_status'});
      expect(
        ReleaseNotificationService.reportPayloadFromMessage(badReport),
        isNull,
      );
    });
  });
}
