import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/models/app_notification.dart';
import 'package:projectnagarsathi/screens/home_screen.dart';
import 'package:projectnagarsathi/screens/notifications_screen.dart';
import 'package:projectnagarsathi/services/notification_store.dart';
import 'package:projectnagarsathi/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
