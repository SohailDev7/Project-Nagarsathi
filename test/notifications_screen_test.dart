import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/model/app_notification.dart';
import 'package:projectnagarsathi/view/home_screen.dart';
import 'package:projectnagarsathi/view/notifications_screen.dart';
import 'package:projectnagarsathi/repo/notification_history_service.dart';
import 'package:projectnagarsathi/repo/notification_store.dart';
import 'package:projectnagarsathi/viewmodel/notifications_view_model.dart';
import 'package:projectnagarsathi/constants/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeHistoryService extends NotificationHistoryService {
  _FakeHistoryService(this.items);

  final List<ReportNotification> items;
  bool markedAll = false;

  @override
  Stream<List<ReportNotification>> watch(String uid) => Stream.value(items);

  @override
  Future<void> markRead(String uid, String notificationId) async {}

  @override
  Future<void> markAllRead(String uid) async {
    markedAll = true;
  }
}

AppNotification _note(String id, {bool read = false}) {
  return AppNotification(
    id: id,
    type: AppNotificationType.accepted,
    title: 'Ward accepted $id',
    body: 'Ward 16 is working on it.',
    createdAt: DateTime.now(),
    read: read,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    NotificationStore.instance.resetForTest();
  });

  testWidgets('lists messages and marks all as read', (tester) async {
    NotificationStore.instance.setForTest([_note('a'), _note('b', read: true)]);

    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const NotificationsScreen()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ward accepted a'), findsOneWidget);
    expect(find.text('Ward accepted b'), findsOneWidget);

    await tester.tap(find.text('Mark all read'));
    await tester.pumpAndSettle();

    expect(NotificationStore.instance.unreadCount, 0);
  });

  testWidgets('shows the empty state when the bell is empty', (tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const NotificationsScreen()),
    );
    await tester.pumpAndSettle();

    expect(find.text('No notifications yet'), findsOneWidget);
  });

  testWidgets('merges the local bell with server history for all five phases', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final now = DateTime.now();
    NotificationStore.instance.setForTest([
      AppNotification(
        id: 'local-submitted',
        type: AppNotificationType.submitted,
        title: 'Report NS-MGK31S submitted',
        body: 'Your report was sent to the ward office.',
        createdAt: now.subtract(const Duration(minutes: 5)),
        reportId: 'rep_1',
      ),
    ]);
    final history = _FakeHistoryService([
      ReportNotification(
        id: 'report_status_rep_1_resolved',
        title: 'Report NS-MGK31S update',
        body: 'Your report is now resolved.',
        type: 'report_status',
        reportId: 'rep_1',
        trackingCode: 'NS-MGK31S',
        read: false,
        createdAt: now.subtract(const Duration(minutes: 1)),
      ),
      ReportNotification(
        id: 'report_status_rep_1_in_progress',
        title: 'Report NS-MGK31S update',
        body: 'Your report is now in progress.',
        type: 'report_status',
        reportId: 'rep_1',
        trackingCode: 'NS-MGK31S',
        read: false,
        createdAt: now.subtract(const Duration(minutes: 2)),
      ),
      ReportNotification(
        id: 'report_status_rep_1_assigned',
        title: 'Report NS-MGK31S update',
        body: 'Your report is now assigned to a field team.',
        type: 'report_status',
        reportId: 'rep_1',
        trackingCode: 'NS-MGK31S',
        read: false,
        createdAt: now.subtract(const Duration(minutes: 3)),
      ),
      ReportNotification(
        id: 'report_status_rep_1_under_review',
        title: 'Report NS-MGK31S update',
        body: 'Your report is now under review.',
        type: 'report_status',
        reportId: 'rep_1',
        trackingCode: 'NS-MGK31S',
        read: false,
        createdAt: now.subtract(const Duration(minutes: 4)),
      ),
    ]);
    final viewModel = NotificationsViewModel(
      service: history,
      providedUid: 'citizen-1',
    );
    addTearDown(viewModel.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: NotificationsScreen(viewModel: viewModel),
      ),
    );
    await tester.pumpAndSettle();

    // The initial local notification stays visible and does not hide the
    // server history rows written for later phases.
    expect(find.text('Report NS-MGK31S submitted'), findsOneWidget);
    expect(find.text('Your report is now under review.'), findsOneWidget);
    expect(
      find.text('Your report is now assigned to a field team.'),
      findsOneWidget,
    );
    expect(find.text('Your report is now in progress.'), findsOneWidget);
    expect(find.text('Your report is now resolved.'), findsOneWidget);

    await tester.tap(find.text('Mark all read'));
    await tester.pumpAndSettle();

    expect(NotificationStore.instance.unreadCount, 0);
    expect(history.markedAll, isTrue);
  });

  testWidgets('a local and server row with the same id merge into one entry', (
    tester,
  ) async {
    final now = DateTime.now();
    final id = 'report_status_rep_1_resolved_stamp';
    NotificationStore.instance.setForTest([
      AppNotification(
        id: id,
        type: AppNotificationType.resolved,
        title: 'Report NS-MGK31S update',
        body: 'Your report is now resolved.',
        createdAt: now,
        reportId: 'rep_1',
      ),
    ]);
    final history = _FakeHistoryService([
      ReportNotification(
        id: id,
        title: 'Report NS-MGK31S update',
        body: 'Your report is now resolved.',
        type: reportStatusNotificationType,
        reportId: 'rep_1',
        trackingCode: 'NS-MGK31S',
        read: false,
        createdAt: now,
      ),
    ]);
    final viewModel = NotificationsViewModel(
      service: history,
      providedUid: 'citizen-1',
    );
    addTearDown(viewModel.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: NotificationsScreen(viewModel: viewModel),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(ValueKey('notification-$id')), findsOneWidget);
    expect(find.byKey(ValueKey('local-notification-$id')), findsNothing);
    expect(find.text('Your report is now resolved.'), findsOneWidget);
  });

  testWidgets('home bell shows the unread count', (tester) async {
    NotificationStore.instance.setForTest([_note('a'), _note('b')]);

    tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(
      tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomeScreen()),
    );
    await tester.pumpAndSettle();

    expect(find.text('2'), findsOneWidget);
  });
}
