import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectnagarsathi/model/emergency_alert.dart';
import 'package:projectnagarsathi/repo/emergency_siren.dart';
import 'package:projectnagarsathi/repo/emergency_alert_coordinator.dart';
import 'package:projectnagarsathi/repo/session_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

Future<void> _pumpNav(WidgetTester tester, GlobalKey<NavigatorState> navKey) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: navKey,
      home: const Scaffold(body: Text('responder home')),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'a logged-out notification tap restores after the intended responder signs in',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        SessionService.lastResponderUidKey: 'officer-1',
      });
      final navKey = GlobalKey<NavigatorState>();
      final opened = <EmergencyAlertPayload>[];
      final coordinator = EmergencyAlertCoordinator(
        siren: _FakeSiren(),
        screenBuilder: (payload) {
          opened.add(payload);
          return const Scaffold(body: Text('alert screen'));
        },
      );
      coordinator.attach(navKey);
      await _pumpNav(tester, navKey);

      expect(coordinator.handleAlert(_alert), isTrue);
      await tester.pump();
      expect(opened, isEmpty);
      expect(coordinator.pendingPayload?.reportId, 'rep_em_1');

      coordinator.markResponderReady(responderUid: 'officer-1');
      await tester.pumpAndSettle();
      expect(opened.single.reportId, 'rep_em_1');
    },
  );

  testWidgets(
    'a logged-out notification is not exposed to a different responder account',
    (tester) async {
      const stored = '{\"type\":\"emergency_hazard\",\"emergency\":\"1\",'
          '\"reportId\":\"rep_em_1\",\"trackingCode\":\"NS-EM1234\",'
          '\"category\":\"emergency_live_wire\",\"severity\":\"critical\",'
          '\"latitude\":\"27.717245\",\"longitude\":\"85.324012\",'
          '\"title\":\"EMERGENCY: Live wire\",'
          '\"body\":\"Ward 12 • Severity: critical. Tap to respond.\"}';
      SharedPreferences.setMockInitialValues({
        '${SessionService.pendingEmergencyGlobalKey}': 'rep_em_1',
        '${SessionService.pendingEmergencyPayloadGlobalKey}': stored,
        '${SessionService.pendingEmergencyResponderUidGlobalKey}': 'officer-1',
      });
      final navKey = GlobalKey<NavigatorState>();
      final opened = <EmergencyAlertPayload>[];
      final coordinator = EmergencyAlertCoordinator(
        siren: _FakeSiren(),
        screenBuilder: (payload) {
          opened.add(payload);
          return const Scaffold(body: Text('alert screen'));
        },
      );
      coordinator.attach(navKey);
      await _pumpNav(tester, navKey);

      coordinator.markResponderReady(responderUid: 'officer-2');
      await tester.pumpAndSettle();
      expect(opened, isEmpty);

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(SessionService.pendingEmergencyGlobalKey),
        'rep_em_1',
      );

      await coordinator.clearPending();
      await tester.pump();

      coordinator.markResponderReady(responderUid: 'officer-1');
      await tester.pumpAndSettle();
      expect(opened.single.reportId, 'rep_em_1');
    },
  );
}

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
