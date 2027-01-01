import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'package:projectnagarsathi/constants/app_theme.dart';
import 'package:projectnagarsathi/model/app_notification.dart';
import 'package:projectnagarsathi/model/civic_report.dart';
import 'package:projectnagarsathi/model/emergency_alert.dart';
import 'package:projectnagarsathi/model/issue_category.dart';
import 'package:projectnagarsathi/repo/emergency_response_service.dart';
import 'package:projectnagarsathi/view/emergency_alert_modal.dart';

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

SubmittedReport _report() => SubmittedReport(
  id: 'rep_em_1',
  category: IssueCategory.fromStoredKey('emergency_live_wire'),
  description: 'A live wire fell across the school gate.',
  createdAt: DateTime.utc(2026, 12, 28, 9),
  latitude: 27.717245,
  longitude: 85.324012,
  locationLabel: 'Near School Gate, Ward 12',
  ward: 12,
  priority: ReportPriority.critical,
  isEmergency: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('EmergencyResponseService', () {
    test('posts report id and GPS fix, then parses the ETA estimate', () async {
      Uri? capturedUrl;
      String? auth;
      String? body;
      final service = EmergencyResponseService(
        endpoint: 'https://central.test/',
        client: MockClient((request) async {
          capturedUrl = request.url;
          auth = request.headers['Authorization'];
          body = request.body;
          return http.Response(
            '{"ok":true,"duplicate":false,"responderRole":"ward_officer","etaMinutes":4}',
            200,
          );
        }),
        idToken: () async => 'id-token',
      );

      final result = await service.markOnMyWay(
        reportId: 'rep_em_1',
        latitude: 27.7272,
        longitude: 85.324,
      );

      expect(result.ok, isTrue);
      expect(result.duplicate, isFalse);
      expect(result.responderRole, 'ward_officer');
      expect(result.etaMinutes, 4);
      expect(
        capturedUrl.toString(),
        'https://central.test/reports/emergency/on-my-way',
      );
      expect(auth, 'Bearer id-token');
      expect(body, contains('"reportId":"rep_em_1"'));
      expect(body, contains('"latitude":27.7272'));
      expect(body, contains('"longitude":85.324'));
      expect(result.confirmationMessage, contains('estimate'));
      expect(result.confirmationMessage, contains('not a guaranteed'));
    });

    test('sends no coordinates when GPS is unavailable', () async {
      String? body;
      final service = EmergencyResponseService(
        endpoint: 'https://central.test',
        client: MockClient((request) async {
          body = request.body;
          return http.Response('{"ok":true,"etaMinutes":null}', 200);
        }),
        idToken: () async => 'id-token',
      );

      final result = await service.markOnMyWay(reportId: 'rep_em_1');

      expect(result.ok, isTrue);
      expect(result.hasEta, isFalse);
      expect(body, '{"reportId":"rep_em_1"}');
      expect(result.confirmationMessage, contains('not available'));
    });

    test('returns the server refusal message without a session or permission', () async {
      var calls = 0;
      final noToken = EmergencyResponseService(
        endpoint: 'https://central.test',
        client: MockClient((_) async {
          calls += 1;
          return http.Response('{}', 200);
        }),
        idToken: () async => null,
      );
      final missing = await noToken.markOnMyWay(reportId: 'rep_em_1');
      expect(missing.ok, isFalse);
      expect(missing.errorMessage, contains('Sign in'));
      expect(calls, 0);

      final refused = EmergencyResponseService(
        endpoint: 'https://central.test',
        client: MockClient(
          (_) async =>
              http.Response('{"error":"You cannot respond to this emergency report."}', 403),
        ),
        idToken: () async => 'id-token',
      );
      final denied = await refused.markOnMyWay(reportId: 'rep_em_1');
      expect(denied.ok, isFalse);
      expect(denied.errorMessage, 'You cannot respond to this emergency report.');
    });

    test('duplicate response reports the saved state', () async {
      final service = EmergencyResponseService(
        endpoint: 'https://central.test',
        client: MockClient(
          (_) async => http.Response(
            '{"ok":true,"duplicate":true,"responderRole":"field_worker","etaMinutes":3}',
            200,
          ),
        ),
        idToken: () async => 'id-token',
      );
      final result = await service.markOnMyWay(reportId: 'rep_em_1');
      expect(result.ok, isTrue);
      expect(result.duplicate, isTrue);
      expect(result.confirmationMessage, contains('already marked On My Way'));
    });
  });

  group('Citizen ETA notification parsing', () {
    test('accepts the emergency_on_way report notification type', () {
      final payload = ReportNotificationPayload.tryParseData(
        const {
          'type': 'emergency_on_way',
          'reportId': 'rep_em_1',
          'trackingCode': 'NS-EM1234',
        },
        title: 'EMERGENCY: Responder on the way',
        body:
            'A responder is on the way to NS-EM1234. Estimated arrival: about 3 minutes. This is an estimate, not a guaranteed arrival time.',
      );
      expect(payload, isNotNull);
      expect(payload!.reportId, 'rep_em_1');
      expect(isReportNotificationType('emergency_on_way'), isTrue);
      expect(payload.body, contains('estimate'));
      expect(payload.body, contains('not a guaranteed'));
    });
  });

  group('EmergencyAlertModal On My Way', () {
    Future<void> pumpModal(
      WidgetTester tester, {
      required EmergencyLocationProvider locationProvider,
      required EmergencyOnMyWaySender onMyWaySender,
    }) async {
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
          theme: buildAppTheme(),
          home: EmergencyAlertModal(
            alert: _alert,
            reportLoader: (_) async => _report(),
            locationProvider: locationProvider,
            onMyWaySender: onMyWaySender,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('sends GPS fix, shows the ETA estimate and blocks duplicate taps', (
      tester,
    ) async {
      final calls = <({String reportId, double? latitude, double? longitude})>[];
      await pumpModal(
        tester,
        locationProvider: () async => (latitude: 27.7272, longitude: 85.324),
        onMyWaySender: ({required reportId, latitude, longitude}) async {
          calls.add((
            reportId: reportId,
            latitude: latitude,
            longitude: longitude,
          ));
          return const EmergencyOnMyWayResult(
            ok: true,
            etaMinutes: 4,
            responderRole: 'ward_officer',
          );
        },
      );

      await tester.tap(find.byKey(const Key('emergency-alert-on-my-way')));
      await tester.pumpAndSettle();

      expect(calls.length, 1);
      expect(calls.single.reportId, 'rep_em_1');
      expect(calls.single.latitude, 27.7272);
      expect(calls.single.longitude, 85.324);
      expect(find.text('On My Way sent'), findsOneWidget);
      final status = tester.widget<Text>(
        find.byKey(const Key('emergency-alert-on-my-way-status')),
      );
      expect(status.data, contains('estimate'));
      expect(status.data, contains('not a guaranteed'));
      expect(status.data, contains('4 minutes'));

      final button = tester.widget<FilledButton>(
        find.byKey(const Key('emergency-alert-on-my-way')),
      );
      expect(button.onPressed, isNull);

      await tester.tap(
        find.byKey(const Key('emergency-alert-on-my-way')),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(calls.length, 1);
    });

    testWidgets('handles denied or unavailable GPS gracefully', (tester) async {
      final calls = <({String reportId, double? latitude, double? longitude})>[];
      await pumpModal(
        tester,
        locationProvider: () async => null,
        onMyWaySender: ({required reportId, latitude, longitude}) async {
          calls.add((
            reportId: reportId,
            latitude: latitude,
            longitude: longitude,
          ));
          return const EmergencyOnMyWayResult(ok: true, etaMinutes: null);
        },
      );

      await tester.tap(find.byKey(const Key('emergency-alert-on-my-way')));
      await tester.pumpAndSettle();

      expect(calls.length, 1);
      expect(calls.single.latitude, isNull);
      expect(calls.single.longitude, isNull);
      expect(find.text('On My Way sent'), findsOneWidget);
      final status = tester.widget<Text>(
        find.byKey(const Key('emergency-alert-on-my-way-status')),
      );
      expect(status.data, contains('not available'));
    });

    testWidgets('shows an unauthorized or failed response and allows retry', (
      tester,
    ) async {
      var calls = 0;
      await pumpModal(
        tester,
        locationProvider: () async => (latitude: 27.7272, longitude: 85.324),
        onMyWaySender: ({required reportId, latitude, longitude}) async {
          calls += 1;
          return const EmergencyOnMyWayResult(
            ok: false,
            error: 'You cannot respond to this emergency report.',
          );
        },
      );

      await tester.tap(find.byKey(const Key('emergency-alert-on-my-way')));
      await tester.pumpAndSettle();

      expect(calls, 1);
      final status = tester.widget<Text>(
        find.byKey(const Key('emergency-alert-on-my-way-status')),
      );
      expect(status.data, 'You cannot respond to this emergency report.');
      final button = tester.widget<FilledButton>(
        find.byKey(const Key('emergency-alert-on-my-way')),
      );
      expect(button.onPressed, isNotNull);

      await tester.tap(find.byKey(const Key('emergency-alert-on-my-way')));
      await tester.pumpAndSettle();
      expect(calls, 2);
    });
  });
}
