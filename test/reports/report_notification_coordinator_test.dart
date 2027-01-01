import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/model/app_notification.dart';
import 'package:projectnagarsathi/model/report_timeline.dart';
import 'package:projectnagarsathi/view/report_timeline_screen.dart';
import 'package:projectnagarsathi/repo/release_notification_service.dart';
import 'package:projectnagarsathi/repo/report_notification_service.dart';
import 'package:projectnagarsathi/repo/report_timeline_service.dart';
import 'package:projectnagarsathi/constants/app_theme.dart';

class _StubReportTimelineService extends ReportTimelineService {
  _StubReportTimelineService({this.result});

  final ReportTimeline? result;

  @override
  Future<ReportTimeline?> loadTimeline(String reportId) async => result;
}

const _statusPayload = ReportNotificationPayload(
  type: reportStatusNotificationType,
  reportId: 'rep_1',
  trackingCode: 'NS-MGK31S',
  title: 'Report NS-MGK31S update',
  body: 'Your report is now under review.',
);

const _commentPayload = ReportNotificationPayload(
  type: reportCommentNotificationType,
  reportId: 'rep_1',
  trackingCode: 'NS-MGK31S',
  commentId: 'comment_7',
  title: 'New official comment on report NS-MGK31S',
  body: 'Official comment: We will check it today.',
);

const _supporterPayload = ReportNotificationPayload(
  type: reportStatusSupporterNotificationType,
  reportId: 'rep_2',
  title: 'Report NS-ABC123 update',
  body: 'A report you supported is now under review.',
);

Future<void> _pumpNav(
  WidgetTester tester,
  GlobalKey<NavigatorState> navKey,
) async {
  tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(
    tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
  );
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: navKey,
      theme: buildAppTheme(),
      home: const Scaffold(body: Text('home')),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('status notification tap opens the report timeline', (
    tester,
  ) async {
    final navKey = GlobalKey<NavigatorState>();
    final opened = <ReportNotificationPayload>[];
    final coordinator = ReportNotificationCoordinator(
      screenBuilder: (payload) {
        opened.add(payload);
        return Scaffold(body: Text('report:${payload.reportId}'));
      },
    );
    coordinator.attach(navKey);
    coordinator.markReady();
    await _pumpNav(tester, navKey);

    expect(coordinator.handleTap(_statusPayload), isTrue);
    await tester.pumpAndSettle();

    expect(opened.single.reportId, 'rep_1');
    expect(find.text('report:rep_1'), findsOneWidget);
  });

  testWidgets('comment notification tap opens the report with comment context', (
    tester,
  ) async {
    final navKey = GlobalKey<NavigatorState>();
    final opened = <ReportNotificationPayload>[];
    final coordinator = ReportNotificationCoordinator(
      screenBuilder: (payload) {
        opened.add(payload);
        return const Scaffold(body: Text('comment report'));
      },
    );
    coordinator.attach(navKey);
    coordinator.markReady();
    await _pumpNav(tester, navKey);

    expect(coordinator.handleTap(_commentPayload), isTrue);
    await tester.pumpAndSettle();

    expect(opened.single.type, reportCommentNotificationType);
    expect(opened.single.commentId, 'comment_7');
    expect(find.text('comment report'), findsOneWidget);
  });

  testWidgets('supporter notification tap opens the report timeline', (
    tester,
  ) async {
    final navKey = GlobalKey<NavigatorState>();
    final opened = <ReportNotificationPayload>[];
    final coordinator = ReportNotificationCoordinator(
      screenBuilder: (payload) {
        opened.add(payload);
        return const Scaffold(body: Text('supporter report'));
      },
    );
    coordinator.attach(navKey);
    coordinator.markReady();
    await _pumpNav(tester, navKey);

    expect(coordinator.handleTap(_supporterPayload), isTrue);
    await tester.pumpAndSettle();

    expect(opened.single.type, reportStatusSupporterNotificationType);
    expect(opened.single.reportId, 'rep_2');
    expect(find.text('supporter report'), findsOneWidget);
  });

  testWidgets('a tap before the home is ready waits and then opens once', (
    tester,
  ) async {
    final navKey = GlobalKey<NavigatorState>();
    final opened = <ReportNotificationPayload>[];
    final coordinator = ReportNotificationCoordinator(
      screenBuilder: (payload) {
        opened.add(payload);
        return const Scaffold(body: Text('waiting report'));
      },
    );
    coordinator.attach(navKey);
    await _pumpNav(tester, navKey);

    // Cold start tap arrives while auth/home are not ready yet.
    expect(coordinator.handleTap(_statusPayload), isTrue);
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    expect(find.text('waiting report'), findsNothing);
    expect(coordinator.pendingPayload, isNotNull);

    coordinator.markReady();
    await tester.pumpAndSettle();

    expect(opened.length, 1);
    expect(find.text('waiting report'), findsOneWidget);
    expect(coordinator.pendingPayload, isNull);

    // A second markReady does not open the same report again.
    coordinator.markReady();
    await tester.pumpAndSettle();
    expect(opened.length, 1);
  });

  testWidgets('taps are held while signed out or on staff screens', (
    tester,
  ) async {
    final navKey = GlobalKey<NavigatorState>();
    final opened = <ReportNotificationPayload>[];
    final coordinator = ReportNotificationCoordinator(
      screenBuilder: (payload) {
        opened.add(payload);
        return const Scaffold(body: Text('citizen report'));
      },
    );
    coordinator.attach(navKey);
    coordinator.markReady();
    await _pumpNav(tester, navKey);
    coordinator.markNotReady();

    expect(coordinator.handleTap(_supporterPayload), isTrue);
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    expect(find.text('citizen report'), findsNothing);

    // After the citizen home is mounted again, the stored tap opens.
    coordinator.markReady();
    await tester.pumpAndSettle();
    expect(opened.length, 1);
    expect(find.text('citizen report'), findsOneWidget);
  });

  testWidgets('duplicate pending tap processing opens the report only once', (
    tester,
  ) async {
    final navKey = GlobalKey<NavigatorState>();
    var openCalls = 0;
    final coordinator = ReportNotificationCoordinator(
      screenBuilder: (_) {
        openCalls++;
        return const Scaffold(body: Text('single report'));
      },
    );
    coordinator.attach(navKey);
    await _pumpNav(tester, navKey);

    // The same pending tap can arrive from two FCM callbacks on cold start.
    expect(coordinator.handleTap(_statusPayload), isTrue);
    expect(coordinator.handleTap(_statusPayload), isTrue);
    expect(coordinator.pendingPayload, isNotNull);

    coordinator.markReady();
    coordinator.markReady();
    coordinator.markReady();
    await tester.pumpAndSettle();

    expect(openCalls, 1);
    expect(find.text('single report'), findsOneWidget);
  });

  testWidgets('an active app-lock blocks the tap until the lock clears', (
    tester,
  ) async {
    final navKey = GlobalKey<NavigatorState>();
    final opened = <ReportNotificationPayload>[];
    final coordinator = ReportNotificationCoordinator(
      screenBuilder: (payload) {
        opened.add(payload);
        return const Scaffold(body: Text('locked report'));
      },
    );
    coordinator.attach(navKey);
    coordinator.markReady();
    await _pumpNav(tester, navKey);

    // Resume lock screen is visible over the still-mounted citizen home.
    coordinator.setAppLockActive(true);
    expect(coordinator.handleTap(_statusPayload), isTrue);
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    expect(find.text('locked report'), findsNothing);

    // markReady during the lock must keep the tap pending.
    coordinator.markReady();
    await tester.pumpAndSettle();
    expect(opened, isEmpty);

    coordinator.setAppLockActive(false);
    await tester.pumpAndSettle();
    expect(opened.length, 1);
    expect(find.text('locked report'), findsOneWidget);

    // Clearing the lock twice does not reopen the report.
    coordinator.setAppLockActive(false);
    await tester.pumpAndSettle();
    expect(opened.length, 1);
  });

  testWidgets('a tap before the navigator is attached opens after attach', (
    tester,
  ) async {
    final coordinator = ReportNotificationCoordinator(
      screenBuilder: (_) => const Scaffold(body: Text('late report')),
    );
    final navKey = GlobalKey<NavigatorState>();
    await _pumpNav(tester, navKey);

    coordinator.markReady();
    expect(coordinator.handleTap(_statusPayload), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('late report'), findsNothing);

    coordinator.attach(navKey);
    coordinator.markReady();
    await tester.pumpAndSettle();
    expect(find.text('late report'), findsOneWidget);
  });

  testWidgets('invalid or missing report ids are refused without navigation', (
    tester,
  ) async {
    final navKey = GlobalKey<NavigatorState>();
    var openCalls = 0;
    final coordinator = ReportNotificationCoordinator(
      screenBuilder: (_) {
        openCalls++;
        return const Scaffold(body: Text('never'));
      },
    );
    coordinator.attach(navKey);
    coordinator.markReady();
    await _pumpNav(tester, navKey);

    expect(coordinator.handleTap(null), isFalse);
    expect(
      coordinator.handleTap(
        const ReportNotificationPayload(type: reportStatusNotificationType, reportId: ''),
      ),
      isFalse,
    );
    expect(
      ReportNotificationPayload.tryParseData({
        'type': reportStatusNotificationType,
        'reportId': '',
      }),
      isNull,
    );
    expect(coordinator.handleLocalPayload(null), isFalse);
    expect(coordinator.handleLocalPayload('github_release:v1.0'), isFalse);
    await tester.pumpAndSettle();

    expect(openCalls, 0);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('a local foreground banner tap opens the report', (tester) async {
    final navKey = GlobalKey<NavigatorState>();
    final coordinator = ReportNotificationCoordinator(
      screenBuilder: (payload) =>
          Scaffold(body: Text('local:${payload.reportId}')),
    );
    coordinator.attach(navKey);
    coordinator.markReady();
    await _pumpNav(tester, navKey);

    expect(coordinator.handleLocalPayload(_commentPayload.toLocalPayload()), isTrue);
    await tester.pumpAndSettle();

    expect(find.text('local:rep_1'), findsOneWidget);
  });

  testWidgets('foreground FCM message becomes a tappable local report banner', (
    tester,
  ) async {
    final navKey = GlobalKey<NavigatorState>();
    final coordinator = ReportNotificationCoordinator(
      screenBuilder: (payload) =>
          Scaffold(body: Text('fg:${payload.reportId}:${payload.commentId}')),
    );
    coordinator.attach(navKey);
    coordinator.markReady();
    await _pumpNav(tester, navKey);

    // Foreground messages are shown as a local banner; the banner stores the
    // same report payload, and that tap opens the report.
    final message = RemoteMessage(
      notification: const RemoteNotification(
        title: 'New official comment on report NS-MGK31S',
        body: 'Official comment: We will check it today.',
      ),
      data: const {
        'type': 'report_comment',
        'reportId': 'rep_1',
        'trackingCode': 'NS-MGK31S',
        'commentId': 'comment_7',
      },
    );
    final payload = ReleaseNotificationService.reportPayloadFromMessage(message);
    expect(payload, isNotNull);
    expect(coordinator.handleLocalPayload(payload!.toLocalPayload()), isTrue);
    await tester.pumpAndSettle();

    expect(find.text('fg:rep_1:comment_7'), findsOneWidget);
  });

  testWidgets('background and terminated FCM messages route to the report', (
    tester,
  ) async {
    // Background tap: onMessageOpenedApp gives the RemoteMessage while ready.
    final bgKey = GlobalKey<NavigatorState>();
    final bgOpened = <ReportNotificationPayload>[];
    final bgCoordinator = ReportNotificationCoordinator(
      screenBuilder: (payload) {
        bgOpened.add(payload);
        return const Scaffold(body: Text('bg report'));
      },
    );
    bgCoordinator.attach(bgKey);
    bgCoordinator.markReady();
    await _pumpNav(tester, bgKey);

    final bgMessage = RemoteMessage(
      notification: const RemoteNotification(
        title: 'Report NS-MGK31S update',
        body: 'A report you supported is now under review.',
      ),
      data: const {
        'type': 'report_status_supporter',
        'reportId': 'rep_2',
        'trackingCode': 'NS-ABC123',
      },
    );
    final bgPayload = ReleaseNotificationService.reportPayloadFromMessage(
      bgMessage,
    );
    expect(bgCoordinator.handleTap(bgPayload), isTrue);
    await tester.pumpAndSettle();
    expect(bgOpened.single.reportId, 'rep_2');
    expect(find.text('bg report'), findsOneWidget);

    // Terminated tap: getInitialMessage arrives before auth/home is ready.
    final coldKey = GlobalKey<NavigatorState>();
    final coldOpened = <ReportNotificationPayload>[];
    final coldCoordinator = ReportNotificationCoordinator(
      screenBuilder: (payload) {
        coldOpened.add(payload);
        return const Scaffold(body: Text('cold report'));
      },
    );
    coldCoordinator.attach(coldKey);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: coldKey,
        theme: buildAppTheme(),
        home: const Scaffold(body: Text('signing in')),
      ),
    );
    await tester.pumpAndSettle();

    final initialMessage = RemoteMessage(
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
    final coldPayload = ReleaseNotificationService.reportPayloadFromMessage(
      initialMessage,
    );
    expect(coldCoordinator.handleTap(coldPayload), isTrue);
    await tester.pumpAndSettle();
    expect(coldOpened, isEmpty);
    expect(find.text('cold report'), findsNothing);

    coldCoordinator.markReady();
    await tester.pumpAndSettle();
    expect(coldOpened.single.reportId, 'rep_1');
    expect(find.text('cold report'), findsOneWidget);
  });

  testWidgets(
    'a comment tap shows comment context, and a deleted report shows empty state',
    (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final coordinator = ReportNotificationCoordinator(
        screenBuilder: (payload) => ReportTimelineScreen(
          reportId: payload.reportId,
          service: _StubReportTimelineService(),
          initialTitle: payload.title,
          initialTrackingCode: payload.trackingCode,
          focusCommentId: payload.commentId,
        ),
      );
      coordinator.attach(navKey);
      coordinator.markReady();
      await _pumpNav(tester, navKey);

      expect(coordinator.handleTap(_commentPayload), isTrue);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('timeline-comment-context')), findsOneWidget);
      expect(find.byKey(const Key('timeline-tracking-code')), findsOneWidget);
      // The report record is gone: the screen shows its empty state, no crash.
      expect(find.byKey(const Key('timeline-empty')), findsOneWidget);
    },
  );

  testWidgets('a status tap shows the timeline without comment context', (
    tester,
  ) async {
    final navKey = GlobalKey<NavigatorState>();
    final coordinator = ReportNotificationCoordinator(
      screenBuilder: (payload) => ReportTimelineScreen(
        reportId: payload.reportId,
        service: _StubReportTimelineService(
          result: ReportTimeline(
            reportId: 'rep_1',
            title: 'Overflowing bin',
            ward: 'KMC · Ward 16',
            currentPhase: ReportPhase.assigned,
            milestones: [
              ReportMilestone(
                phase: ReportPhase.submitted,
                occurredAt: DateTime(2026, 12, 1, 9, 30),
                officerDesignation: 'Citizen',
              ),
            ],
          ),
        ),
        initialTitle: payload.title,
        initialTrackingCode: payload.trackingCode,
        focusCommentId: payload.commentId,
      ),
    );
    coordinator.attach(navKey);
    coordinator.markReady();
    await _pumpNav(tester, navKey);

    expect(coordinator.handleTap(_statusPayload), isTrue);
    await tester.pumpAndSettle();

    expect(find.text('Overflowing bin'), findsOneWidget);
    expect(find.byKey(const Key('timeline-comment-context')), findsNothing);
    expect(find.byKey(const Key('timeline-tracking-code')), findsOneWidget);
  });
}
