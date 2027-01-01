import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/constants/app_theme.dart';
import 'package:projectnagarsathi/model/app_notification.dart';
import 'package:projectnagarsathi/model/civic_report.dart';
import 'package:projectnagarsathi/repo/moderation_service.dart';
import 'package:projectnagarsathi/repo/notification_store.dart';
import 'package:projectnagarsathi/view/notifications_screen.dart';
import 'package:projectnagarsathi/viewmodel/notifications_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeModerationService extends ModerationService {
  final List<String> disputeCalls = [];
  bool fail = false;

  @override
  Future<void> dispute({
    required String reportId,
    String reason = 'other',
    String? message,
  }) async {
    if (fail) throw const ModerationException('offline');
    disputeCalls.add(reportId);
  }
}

ReportNotification _warning({
  String id = 'moderation_rep_1_100',
  bool canDispute = true,
  String disputeStatus = 'none',
}) {
  return ReportNotification(
    id: id,
    title: 'Report NS-AAAAAA was hidden',
    body: 'Your report was flagged as spam and is hidden from public view.',
    type: reportModerationNotificationType,
    reportId: 'rep_1',
    trackingCode: 'NS-AAAAAA',
    read: false,
    createdAt: DateTime.utc(2026, 12, 21, 10),
    canDispute: canDispute,
    disputeStatus: disputeStatus,
    moderationReason: 'spam',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    NotificationStore.instance.resetForTest();
  });

  group('moderation fields on report and notification models', () {
    test('a flagged report is hidden and accepts a dispute', () {
      final report = SubmittedReport.tryFromJson({
        'id': 'rep_1',
        'category': 'sanitation',
        'subcategory': 'waste',
        'description': 'Garbage pile near the gate.',
        'createdAt': '2026-12-20T09:00:00.000Z',
        'hidden': true,
        'moderationStatus': 'flagged',
        'moderationReason': 'spam',
        'moderationNotificationId': 'moderation_rep_1_100',
        'disputeStatus': 'pending',
        'disputeMessage': 'This is a real issue.',
        'disputedAt': '2026-12-21T11:00:00.000Z',
      });

      expect(report, isNotNull);
      expect(report!.isHiddenFromPublic, isTrue);
      expect(report.isFlaggedSpam, isTrue);
      expect(report.isMerged, isFalse);
      expect(report.canDisputeFlag, isFalse);
      expect(report.isDisputePending, isTrue);
      expect(report.moderationReason, 'spam');
      expect(report.disputeMessage, 'This is a real issue.');
      expect(report.disputedAt, isNotNull);

      final restored = report.copyWith(
        hidden: false,
        moderationStatus: 'restored',
        disputeStatus: 'resolved',
      );
      expect(restored.isHiddenFromPublic, isFalse);
      expect(restored.isFlaggedSpam, isFalse);
      expect(restored.isDisputeResolved, isTrue);
      expect(restored.disputeStatus, 'resolved');
    });

    test('a merged duplicate is hidden and records its master report', () {
      final report = SubmittedReport.tryFromJson({
        'id': 'rep_2',
        'category': 'sanitation',
        'subcategory': 'waste',
        'description': 'Duplicate garbage report.',
        'createdAt': '2026-12-20T09:00:00.000Z',
        'hidden': true,
        'moderationStatus': 'merged',
        'mergedInto': 'rep_1',
        'mergedIntoCode': 'NS-AAAAAA',
        'mergedAt': '2026-12-21T10:00:00.000Z',
      });

      expect(report, isNotNull);
      expect(report!.isMerged, isTrue);
      expect(report.isHiddenFromPublic, isTrue);
      expect(report.isFlaggedSpam, isFalse);
      expect(report.mergedInto, 'rep_1');
      expect(report.mergedIntoCode, 'NS-AAAAAA');
      expect(report.mergedAt, isNotNull);
    });

    test('a warning row carries the dispute action and its state', () {
      final canDispute = ReportNotification.tryFromMap('row_1', {
        'title': 'Report NS-AAAAAA was hidden',
        'body': 'Flagged as spam.',
        'type': 'moderation_warning',
        'reportId': 'rep_1',
        'trackingCode': 'NS-AAAAAA',
        'canDispute': true,
        'disputeStatus': 'none',
        'moderationReason': 'spam',
        'read': false,
      });

      expect(canDispute, isNotNull);
      expect(canDispute!.isModerationWarning, isTrue);
      expect(canDispute.canDisputeNow, isTrue);
      expect(canDispute.moderationReason, 'spam');

      final pending = canDispute.copyWith(disputeStatus: 'pending');
      expect(pending.canDisputeNow, isFalse);
      expect(pending.hasPendingDispute, isTrue);

      final upheld = canDispute.copyWith(disputeStatus: 'upheld');
      expect(upheld.disputeUpheld, isTrue);

      final accepted = canDispute.copyWith(disputeStatus: 'resolved');
      expect(accepted.disputeAccepted, isTrue);
    });
  });

  group('NotificationsViewModel dispute', () {
    test('sends the dispute for the warning report', () async {
      final moderation = _FakeModerationService();
      final controller = StreamController<List<ReportNotification>>();
      final vm = NotificationsViewModel(
        providedUid: 'owner-1',
        stream: controller.stream,
        moderationService: moderation,
      );
      addTearDown(vm.dispose);
      vm.start();
      controller.add([_warning()]);
      await Future<void>.delayed(Duration.zero);

      expect(await vm.disputeFlag('rep_1'), isTrue);
      expect(moderation.disputeCalls, ['rep_1']);
      expect(vm.actionError, isNull);
      await controller.close();
    });

    test('reports a failed dispute without crashing', () async {
      final moderation = _FakeModerationService()..fail = true;
      final vm = NotificationsViewModel(
        providedUid: 'owner-1',
        stream: Stream.value([_warning()]),
        moderationService: moderation,
      );
      addTearDown(vm.dispose);
      vm.start();
      await Future<void>.delayed(Duration.zero);

      expect(await vm.disputeFlag('rep_1'), isFalse);
      expect(vm.actionError, NotificationsViewModel.actionFailedError);
    });
  });

  testWidgets('tapping Dispute on a warning sends the dispute', (tester) async {
    final moderation = _FakeModerationService();
    final vm = NotificationsViewModel(
      providedUid: 'owner-1',
      stream: Stream.value([_warning()]),
      moderationService: moderation,
    );
    addTearDown(vm.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: NotificationsScreen(viewModel: vm),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Report NS-AAAAAA was hidden'), findsOneWidget);
    expect(find.text('Dispute'), findsOneWidget);

    await tester.tap(find.byKey(const Key('notification-dispute-moderation_rep_1_100')));
    await tester.pumpAndSettle();
    expect(find.text('Dispute the flag'), findsOneWidget);
    await tester.tap(find.byKey(const Key('dispute-reason-wrong_photo')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('dispute-note-field')),
      'Wrong picture.',
    );
    await tester.tap(find.byKey(const Key('confirm-dispute')));
    await tester.pumpAndSettle();

    expect(moderation.disputeCalls, ['rep_1']);
    expect(find.textContaining('Dispute sent.'), findsOneWidget);
  });
}
