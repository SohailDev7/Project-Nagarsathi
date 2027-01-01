import 'package:flutter_test/flutter_test.dart';

import 'package:projectnagarsathi/model/civic_report.dart';
import 'package:projectnagarsathi/model/issue_category.dart';
import 'package:projectnagarsathi/repo/emergency_dispatch_sender.dart';
import 'package:projectnagarsathi/repo/notification_sender.dart';
import 'package:projectnagarsathi/repo/report_service.dart';

class _FakeNotificationSender extends NotificationSender {
  final List<Map<String, Object?>> calls = <Map<String, Object?>>[];

  @override
  Future<bool> send({
    required String event,
    String? toUid,
    String? reportId,
    String? title,
    String? body,
    String? version,
    String? dedupeKey,
  }) async {
    calls.add({
      'event': event,
      'reportId': reportId,
      'title': title,
      'body': body,
      'dedupeKey': dedupeKey,
    });
    return true;
  }
}

class _FakeEmergencyDispatcher extends EmergencyDispatchSender {
  final List<String> reportIds = <String>[];

  @override
  Future<bool> dispatch({
    required String reportId,
    int maxAttempts = 3,
  }) async {
    reportIds.add(reportId);
    return true;
  }
}

SubmittedReport _report({required bool emergency}) => SubmittedReport(
  id: emergency ? 'rep_em_1' : 'rep_1',
  category: IssueCategory.fromStoredKey(
    emergency ? 'emergency_live_wire' : 'waste',
  ),
  description: 'A live wire fell across the school gate.',
  createdAt: DateTime.utc(2026, 12, 28, 9),
  latitude: 27.717245,
  longitude: 85.324012,
  ward: 12,
  isEmergency: emergency,
);

void main() {
  test('an emergency report asks the central worker to dispatch responders',
      () async {
    final notifications = _FakeNotificationSender();
    final dispatcher = _FakeEmergencyDispatcher();
    final service = ReportService(
      notificationSender: notifications,
      emergencyDispatcher: dispatcher,
    );

    await service.afterReportCreated(_report(emergency: true));

    expect(dispatcher.reportIds, ['rep_em_1']);
    expect(notifications.calls.length, 1);
    expect(notifications.calls.single['event'], 'emergency_hazard');
    expect(notifications.calls.single['reportId'], 'rep_em_1');
    expect(notifications.calls.single['dedupeKey'], 'report_submitted_rep_em_1');
    expect(notifications.calls.single['title'], contains('EMERGENCY HAZARD'));
    expect(
      notifications.calls.single['body'],
      'A live wire fell across the school gate.',
    );
  });

  test('a normal report sends only the submitted confirmation', () async {
    final notifications = _FakeNotificationSender();
    final dispatcher = _FakeEmergencyDispatcher();
    final service = ReportService(
      notificationSender: notifications,
      emergencyDispatcher: dispatcher,
    );

    await service.afterReportCreated(_report(emergency: false));

    expect(dispatcher.reportIds, isEmpty);
    expect(notifications.calls.single['event'], 'report_submitted');
    expect(notifications.calls.single['reportId'], 'rep_1');
    expect(notifications.calls.single['title'], isNull);
    expect(notifications.calls.single['body'], isNull);
  });
}
