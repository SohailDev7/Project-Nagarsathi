import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/constants/app_theme.dart';
import 'package:projectnagarsathi/model/app_notification.dart';
import 'package:projectnagarsathi/model/civic_report.dart';
import 'package:projectnagarsathi/model/emergency_alert.dart';
import 'package:projectnagarsathi/model/issue_category.dart';
import 'package:projectnagarsathi/repo/emergency_alert_coordinator.dart';
import 'package:projectnagarsathi/repo/emergency_alert_service.dart';
import 'package:projectnagarsathi/repo/emergency_siren.dart';
import 'package:projectnagarsathi/repo/release_notification_service.dart';
import 'package:projectnagarsathi/repo/session_service.dart';
import 'package:projectnagarsathi/view/emergency_alert_modal.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSiren implements EmergencySiren {
  int starts = 0;
  int stops = 0;
  bool _playing = false;

  @override
  bool get isPlaying => _playing;

  @override
  Future<void> start() async {
    starts += 1;
    _playing = true;
  }

  @override
  Future<void> stop() async {
    stops += 1;
    _playing = false;
  }
}

const _alert = EmergencyAlertPayload(
  reportId: 'rep_em_1',
  trackingCode: 'NS-EM1234',
  category: 'emergency_live_wire',
  severity: 'critical',
  latitude: '27.717245',
  longitude: '85.324012',
  title: 'EMERGENCY: Live wire',
  body: 'Ward 12 • Severity: critical. Tap to respond.',
);

Map<String, dynamic> _emergencyData() => {
  'type': 'emergency_hazard',
  'emergency': '1',
  'reportId': 'rep_em_1',
  'trackingCode': 'NS-EM1234',
  'category': 'emergency_live_wire',
  'severity': 'critical',
  'latitude': '27.717245',
  'longitude': '85.324012',
  'title': 'EMERGENCY: Live wire',
  'body': 'Ward 12 • Severity: critical. Tap to respond.',
};

SubmittedReport _report() => SubmittedReport(
  id: 'rep_em_1',
  category: IssueCategory.fromStoredKey('emergency_live_wire'),
  description: 'A live wire fell across the school gate.',
  createdAt: DateTime.utc(2026, 12, 28, 9),
  latitude: 27.717245,
  longitude: 85.324012,
  locationLabel: 'Near School Gate, Ward 12',
  ward: 12,
  photoUrls: const ['https://res.cloudinary.com/demo/image/upload/hazard.jpg'],
  priority: ReportPriority.critical,
  isEmergency: true,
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
      home: const Scaffold(body: Text('responder home')),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('EmergencyAlertPayload', () {
    test('parses the data-only emergency push and keeps exact coordinates', () {
      final payload = EmergencyAlertPayload.tryParseData(_emergencyData());
      expect(payload, isNotNull);
      expect(payload!.reportId, 'rep_em_1');
      expect(payload.trackingCode, 'NS-EM1234');
      expect(payload.category, 'emergency_live_wire');
      expect(payload.severity, 'critical');
      expect(payload.latitude, '27.717245');
      expect(payload.longitude, '85.324012');
      expect(payload.coordinatesLabel, '27.717245, 85.324012');
      expect(payload.hasLocation, isTrue);
    });

    test('ignores normal report notifications and bad report ids', () {
      expect(
        EmergencyAlertPayload.tryParseData({
          'type': 'report_status',
          'reportId': 'rep_1',
          'status': 'accepted',
        }),
        isNull,
      );
      expect(
        EmergencyAlertPayload.tryParseData({
          'type': 'emergency_hazard',
          'reportId': 'bad id!',
        }),
        isNull,
      );
    });

    test('a citizen confirmation without the emergency flag is not an alarm', () {
      // The push worker confirms a citizen's emergency report as
      // report_submitted, and an old emergency_hazard event must still not
      // trigger the responder siren without the explicit flag.
      final confirmation = {
        'type': 'emergency_hazard',
        'reportId': 'rep_em_1',
        'title': 'Emergency hazard reported',
        'body': 'Responders have been alerted.',
      };
      expect(EmergencyAlertPayload.isEmergencyData(confirmation), isFalse);
      expect(EmergencyAlertPayload.tryParseData(confirmation), isNull);

      final submitted = Map<String, dynamic>.from(confirmation)
        ..['type'] = 'report_submitted';
      expect(EmergencyAlertPayload.isEmergencyData(submitted), isFalse);
      final parsed = ReportNotificationPayload.tryParseData(
        submitted,
        title: 'Emergency hazard reported',
        body: 'Responders have been alerted.',
      );
      expect(parsed, isNotNull);
      expect(parsed!.type, reportStatusNotificationType);
      expect(parsed.reportId, 'rep_em_1');
    });

    test('builds a Google Maps directions uri for the hazard', () {
      final uri = _alert.navigationUri();
      expect(uri, isNotNull);
      expect(uri!.host, 'www.google.com');
      expect(uri.path, '/maps/dir/');
      expect(uri.queryParameters['api'], '1');
      expect(uri.queryParameters['destination'], '27.717245,85.324012');
    });

    test('local payload round-trips through the notification payload', () {
      final encoded = _alert.toLocalPayload();
      expect(EmergencyAlertPayload.localPrefix.allMatches(encoded).length, 1);
      final decoded = EmergencyAlertPayload.tryParseLocalPayload(encoded);
      expect(decoded, isNotNull);
      expect(decoded!.reportId, _alert.reportId);
      expect(decoded.latitude, _alert.latitude);
      expect(decoded.severity, _alert.severity);
      expect(
        EmergencyAlertPayload.tryParseLocalPayload('report_update:{}'),
        isNull,
      );
    });

    test('normal US-27 report parsing does not accept emergency pushes', () {
      expect(ReportNotificationPayload.tryParseData(_emergencyData()), isNull);
      final message = RemoteMessage(data: _emergencyData());
      expect(
        ReleaseNotificationService.reportPayloadFromMessage(message),
        isNull,
      );
    });
  });

  group('Android emergency notification configuration', () {
    test('uses the dedicated loud alarm channel and max priority settings', () {
      final channel = EmergencyAlertService.buildChannel();
      expect(channel.id, 'emergency_alerts');
      expect(channel.importance, Importance.max);
      expect(channel.playSound, isTrue);
      expect(channel.sound, isA<RawResourceAndroidNotificationSound>());
      expect(
        (channel.sound as RawResourceAndroidNotificationSound).sound,
        'emergency_alarm',
      );
      expect(channel.enableVibration, isTrue);
      expect(channel.vibrationPattern, isNotNull);
      expect(channel.audioAttributesUsage, AudioAttributesUsage.alarm);

      final details = EmergencyAlertService.buildDetails();
      expect(details.channelId, 'emergency_alerts');
      expect(details.importance, Importance.max);
      expect(details.priority, Priority.max);
      expect(details.category, AndroidNotificationCategory.alarm);
      expect(details.visibility, NotificationVisibility.public);
      expect(details.fullScreenIntent, isTrue);
      expect(details.ongoing, isTrue);
      expect(details.autoCancel, isFalse);
      expect(details.audioAttributesUsage, AudioAttributesUsage.alarm);
      expect(details.sound, isA<RawResourceAndroidNotificationSound>());
      expect(
        details.additionalFlags,
        isNotNull,
      );
      expect(details.additionalFlags!.contains(4), isTrue); // FLAG_INSISTENT
    });

    test('notification id is stable for one report', () {
      expect(
        EmergencyAlertService.notificationIdFor('rep_em_1'),
        EmergencyAlertService.notificationIdFor('rep_em_1'),
      );
      expect(
        EmergencyAlertService.notificationIdFor('rep_em_1'),
        isNot(EmergencyAlertService.notificationIdFor('rep_em_2')),
      );
    });
  });

  group('EmergencyAlertService foreground and background handling', () {
    final service = EmergencyAlertService.instance;
    late List<({EmergencyAlertPayload payload, bool background})> shown;
    late List<EmergencyAlertPayload> delivered;

    setUp(() async {
      shown = <({EmergencyAlertPayload payload, bool background})>[];
      delivered = <EmergencyAlertPayload>[];
      service.debugEmergencyBannerShower =
          (payload, {bool background = false}) async {
            shown.add((payload: payload, background: background));
          };
      await service.initialize(onAlert: delivered.add);
    });

    tearDown(() {
      service.debugEmergencyBannerShower = null;
    });

    test('foreground emergency shows the local alert and opens the modal', () async {
      await service.handleForegroundMessage(_alert);
      expect(shown.single.payload.reportId, 'rep_em_1');
      expect(shown.single.background, isFalse);
      expect(delivered.single.reportId, 'rep_em_1');
    });

    test('background data-only emergency shows the local alert only', () async {
      await service.handleBackgroundMessage(RemoteMessage(data: _emergencyData()));
      expect(shown.single.payload.reportId, 'rep_em_1');
      expect(shown.single.background, isTrue);
      expect(delivered, isEmpty);
    });

    test('normal report message is ignored by emergency handling', () async {
      await service.handleBackgroundMessage(
        RemoteMessage(
          data: const {
            'type': 'report_status',
            'reportId': 'rep_1',
            'status': 'accepted',
          },
        ),
      );
      expect(shown, isEmpty);
      expect(delivered, isEmpty);
    });
  });

  group('EmergencyAlertCoordinator routing', () {
    testWidgets(
      'cold-start tap waits for the responder screen and opens once',
      (tester) async {
        final navKey = GlobalKey<NavigatorState>();
        final siren = _FakeSiren();
        final opened = <EmergencyAlertPayload>[];
        final coordinator = EmergencyAlertCoordinator(
          siren: siren,
          screenBuilder: (payload) {
            opened.add(payload);
            return Scaffold(
              body: Center(
                child: TextButton(
                  key: const Key('test-close-alert'),
                  onPressed: () => Navigator.of(
                    tester.element(find.byKey(const Key('test-close-alert'))),
                  ).pop(),
                  child: const Text('close alert'),
                ),
              ),
            );
          },
        );
        coordinator.attach(navKey);
        await _pumpNav(tester, navKey);

        expect(coordinator.handleAlert(_alert), isTrue);
        await tester.pump();
        expect(opened, isEmpty);
        expect(coordinator.pendingPayload?.reportId, 'rep_em_1');

        coordinator.markResponderReady();
        await tester.pumpAndSettle();
        expect(opened.single.reportId, 'rep_em_1');
        expect(find.text('close alert'), findsOneWidget);
        expect(siren.starts, 1);
        expect(siren.isPlaying, isTrue);

        coordinator.markResponderReady();
        await tester.pump();
        expect(opened.length, 1);

        await tester.tap(find.byKey(const Key('test-close-alert')));
        await tester.pumpAndSettle();
        expect(siren.stops, greaterThanOrEqualTo(1));
        expect(siren.isPlaying, isFalse);
      },
    );

    testWidgets('app lock holds a pending emergency alert', (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final siren = _FakeSiren();
      final opened = <EmergencyAlertPayload>[];
      final coordinator = EmergencyAlertCoordinator(
        siren: siren,
        screenBuilder: (payload) {
          opened.add(payload);
          return const Scaffold(body: Text('alert screen'));
        },
      );
      coordinator.attach(navKey);
      coordinator.markResponderReady();
      coordinator.setAppLockActive(true);
      await _pumpNav(tester, navKey);

      coordinator.handleAlert(_alert);
      await tester.pump();
      expect(opened, isEmpty);

      coordinator.setAppLockActive(false);
      await tester.pumpAndSettle();
      expect(opened.single.reportId, 'rep_em_1');
      expect(find.text('alert screen'), findsOneWidget);
    });

    testWidgets(
      'a stored alert restores the full details after an app restart',
      (tester) async {
        final stored = '{"type":"emergency_hazard","emergency":"1",'
            '"reportId":"rep_em_1","trackingCode":"NS-EM1234",'
            '"category":"emergency_live_wire","severity":"critical",'
            '"latitude":"27.717245","longitude":"85.324012",'
            '"title":"EMERGENCY: Live wire",'
            '"body":"Ward 12 • Severity: critical. Tap to respond."}';
        SharedPreferences.setMockInitialValues({
          '${SessionService.pendingEmergencyPayloadPrefix}officer-1': stored,
          '${SessionService.pendingEmergencyPrefix}officer-1': 'rep_em_1',
        });
        final navKey = GlobalKey<NavigatorState>();
        final siren = _FakeSiren();
        final opened = <EmergencyAlertPayload>[];
        final coordinator = EmergencyAlertCoordinator(
          siren: siren,
          screenBuilder: (payload) {
            opened.add(payload);
            return const Scaffold(body: Text('restored alert'));
          },
        );
        coordinator.attach(navKey);
        await _pumpNav(tester, navKey);

        coordinator.markResponderReady(responderUid: 'officer-1');
        await tester.pumpAndSettle();

        expect(opened.length, 1);
        expect(opened.single.reportId, 'rep_em_1');
        expect(opened.single.title, 'EMERGENCY: Live wire');
        expect(opened.single.category, 'emergency_live_wire');
        expect(opened.single.latitude, '27.717245');
        expect(opened.single.longitude, '85.324012');
        expect(find.text('restored alert'), findsOneWidget);
        expect(siren.starts, 1);
        expect(siren.isPlaying, isTrue);
      },
    );

    testWidgets(
      'an open alert stays stored until dismissed and a second alert waits',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final navKey = GlobalKey<NavigatorState>();
        final siren = _FakeSiren();
        final opened = <EmergencyAlertPayload>[];
        final cancelled = <String>[];
        final coordinator = EmergencyAlertCoordinator(
          siren: siren,
          onAlertClosed: (reportId) async => cancelled.add(reportId),
          screenBuilder: (payload) {
            opened.add(payload);
            return Scaffold(
              body: Center(
                child: TextButton(
                  key: const Key('close-current-alert'),
                  onPressed: () => Navigator.of(
                    tester.element(find.byKey(const Key('close-current-alert'))),
                  ).pop(),
                  child: const Text('close'),
                ),
              ),
            );
          },
        );
        coordinator.attach(navKey);
        await _pumpNav(tester, navKey);
        coordinator.markResponderReady(responderUid: 'officer-1');
        await tester.pumpAndSettle();

        coordinator.handleAlert(_alert);
        await tester.pumpAndSettle();
        expect(opened.length, 1);

        final prefs = await SharedPreferences.getInstance();
        final stored = prefs.getString(
          '${SessionService.pendingEmergencyPayloadPrefix}officer-1',
        );
        expect(stored, isNotNull);
        expect(stored, contains('rep_em_1'));

        coordinator.handleAlert(
          const EmergencyAlertPayload(reportId: 'rep_em_2'),
        );
        await tester.pumpAndSettle();
        expect(opened.length, 1);
        expect(coordinator.pendingPayload?.reportId, 'rep_em_2');

        await tester.tap(find.byKey(const Key('close-current-alert')));
        await tester.pumpAndSettle();
        expect(opened.length, 2);
        expect(opened.last.reportId, 'rep_em_2');
        expect(siren.isPlaying, isTrue);
        expect(cancelled, ['rep_em_1']);
        // The queued alert keeps its full payload after storage cleanup.
        final queuedPayload = prefs.getString(
          '${SessionService.pendingEmergencyPayloadPrefix}officer-1',
        );
        expect(queuedPayload, isNotNull);
        expect(queuedPayload, contains('rep_em_2'));
        expect(
          prefs.getString(
            '${SessionService.pendingEmergencyPrefix}officer-1',
          ),
          'rep_em_2',
        );

        await tester.tap(find.byKey(const Key('close-current-alert')));
        await tester.pumpAndSettle();
        expect(siren.isPlaying, isFalse);
        expect(cancelled, ['rep_em_1', 'rep_em_2']);
        expect(
          prefs.getString(
            '${SessionService.pendingEmergencyPayloadPrefix}officer-1',
          ),
          isNull,
        );
      },
    );

    testWidgets('a citizen or signed-out screen never opens responder alerts', (
      tester,
    ) async {
      final navKey = GlobalKey<NavigatorState>();
      final coordinator = EmergencyAlertCoordinator(
        siren: _FakeSiren(),
        screenBuilder: (_) => const Scaffold(body: Text('should not open')),
      );
      coordinator.attach(navKey);
      await _pumpNav(tester, navKey);

      coordinator.handleAlert(_alert);
      await tester.pumpAndSettle();
      expect(find.text('should not open'), findsNothing);
      expect(coordinator.pendingPayload?.reportId, 'rep_em_1');
      expect(coordinator.pendingPayload?.reportId, _alert.reportId);
    });
  });

  group('EmergencyAlertModal', () {
    testWidgets('shows coordinates, severity, details, photos and navigates', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Uri? launchedUri;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  key: const Key('open-modal'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => EmergencyAlertModal(
                        alert: _alert,
                        reportLoader: (_) async => _report(),
                        navigationLauncher: (uri) async {
                          launchedUri = uri;
                          return true;
                        },
                      ),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('open-modal')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('emergency-alert-modal')), findsOneWidget);
      expect(find.text('EMERGENCY: Live wire'), findsOneWidget);
      expect(find.text('SEVERITY: CRITICAL'), findsOneWidget);
      expect(find.text('27.717245, 85.324012'), findsOneWidget);
      expect(
        find.text('A live wire fell across the school gate.'),
        findsOneWidget,
      );
      expect(find.text('Live Wires'), findsOneWidget);
      expect(find.byKey(const Key('emergency-photo-0')), findsOneWidget);

      await tester.tap(find.byKey(const Key('emergency-alert-navigate')));
      await tester.pump();
      expect(launchedUri, isNotNull);
      expect(launchedUri!.queryParameters['destination'], '27.717245,85.324012');

      await tester.tap(find.byKey(const Key('emergency-alert-dismiss')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('emergency-alert-modal')), findsNothing);
    });

    testWidgets('shows fallback details and disables Navigate without GPS', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: const EmergencyAlertModal(
            alert: EmergencyAlertPayload(
              reportId: 'rep_em_2',
              category: 'emergency_gas_leak',
              severity: 'critical',
              title: 'EMERGENCY: Gas leak',
              body: 'Strong gas smell near the market.',
            ),
            reportLoader: _noReportLoader,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Location not provided'), findsOneWidget);
      expect(find.text('Strong gas smell near the market.'), findsOneWidget);
      expect(
        find.text('No hazard photos were attached to this report.'),
        findsOneWidget,
      );
      final button = tester.widget<FilledButton>(
        find.byKey(const Key('emergency-alert-navigate')),
      );
      expect(button.onPressed, isNull);
    });
  });
}

Future<SubmittedReport?> _noReportLoader(String reportId) async => null;
