import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:projectnagarsathi/model/civic_report.dart';
import 'package:projectnagarsathi/model/report_progress.dart';
import 'package:projectnagarsathi/repo/ward_triage_service.dart';

WardTriageService _service(
  Future<http.Response> Function(http.Request request) respond, {
  Future<String?> Function()? idToken,
}) {
  return WardTriageService(
    client: MockClient(respond),
    idToken: idToken ?? () async => 'id-token',
    baseUrl: 'https://worker.test',
  );
}

http.Response _json(Map<String, Object?> body, int status) =>
    http.Response(jsonEncode(body), status);

void main() {
  group('US-27 report status transitions use the worker', () {
    test('updateReportStatus posts the status to /reports/status', () async {
      late http.Request captured;
      final service = _service((request) async {
        captured = request;
        return _json({'report': {'id': 'rep_1', 'status': 'assigned'}}, 200);
      });

      await service.updateReportStatus(
        reportId: 'rep_1',
        status: SubmittedReport.statusAssigned,
      );

      expect(captured.method, 'POST');
      expect(captured.url.toString(), 'https://worker.test/reports/status');
      expect(captured.headers['Authorization'], 'Bearer id-token');
      expect(captured.headers['Content-Type'], 'application/json');
      expect(jsonDecode(captured.body), {
        'reportId': 'rep_1',
        'status': SubmittedReport.statusAssigned,
      });
    });

    test('updateReportStatus allows reported to under_review through the worker',
        () async {
      late http.Request captured;
      final service = _service((request) async {
        captured = request;
        return _json({'report': {'id': 'rep_1', 'status': 'under_review'}}, 200);
      });

      await service.updateReportStatus(
        reportId: 'rep_1',
        status: SubmittedReport.statusUnderReview,
      );

      expect(captured.url.toString(), 'https://worker.test/reports/status');
      expect(jsonDecode(captured.body), {
        'reportId': 'rep_1',
        'status': SubmittedReport.statusUnderReview,
      });
    });

    test('acceptReport posts the accepted status to the worker', () async {
      late http.Request captured;
      final service = _service((request) async {
        captured = request;
        return _json({'report': {'id': 'rep_1', 'status': 'accepted'}}, 200);
      });

      await service.acceptReport(reportId: 'rep_1');

      expect(captured.url.toString(), 'https://worker.test/reports/status');
      expect(jsonDecode(captured.body), {
        'reportId': 'rep_1',
        'status': SubmittedReport.statusAccepted,
      });
    });

    test('assignToField rejects an invalid worker id before any request',
        () async {
      var calls = 0;
      final service = _service((request) async {
        calls++;
        return _json({}, 200);
      });

      await expectLater(
        service.assignToField(
          reportId: 'rep_1',
          team: MaintenanceTeam.roads,
          workerId: 'bad',
          note: 'Roads crew starts tomorrow.',
        ),
        throwsArgumentError,
      );
      expect(calls, 0);
    });

    test('startWork posts an in progress status change', () async {
      late http.Request captured;
      final service = _service((request) async {
        captured = request;
        return _json({'report': {'id': 'rep_1', 'status': 'in_progress'}}, 200);
      });

      await service.startWork(reportId: 'rep_1', note: 'Crew reached the site.');

      expect(captured.url.toString(), 'https://worker.test/reports/status');
      expect(jsonDecode(captured.body), {
        'reportId': 'rep_1',
        'status': SubmittedReport.statusInProgress,
        'progressNote': 'Crew reached the site.',
      });
    });

    test('unsupported status is rejected before any request', () async {
      var calls = 0;
      final service = _service((request) async {
        calls++;
        return _json({}, 200);
      });

      await expectLater(
        service.updateReportStatus(reportId: 'rep_1', status: 'nope'),
        throwsArgumentError,
      );
      expect(calls, 0);
    });

    test('a 401 asks the officer to sign in again', () async {
      final service = _service((request) async => _json({}, 401));
      await expectLater(
        service.updateReportStatus(
          reportId: 'rep_1',
          status: SubmittedReport.statusUnderReview,
        ),
        throwsA(
          isA<WardTriageException>().having(
            (error) => error.message,
            'message',
            'Sign in again to change a report.',
          ),
        ),
      );
    });

    test('a 409 keeps the machine code for the view model', () async {
      final service = _service(
        (request) async => _json({
          'error': 'This report cannot move to that status from here.',
          'code': 'invalid_transition',
        }, 409),
      );
      await expectLater(
        service.updateReportStatus(
          reportId: 'rep_1',
          status: SubmittedReport.statusResolved,
        ),
        throwsA(
          isA<WardTriageException>().having(
            (error) => error.code,
            'code',
            'invalid_transition',
          ),
        ),
      );
    });

    test('a missing session never calls the worker', () async {
      var calls = 0;
      final service = _service((request) async {
        calls++;
        return _json({}, 200);
      }, idToken: () async => null);

      await expectLater(
        service.updateReportStatus(
          reportId: 'rep_1',
          status: SubmittedReport.statusAssigned,
        ),
        throwsA(isA<WardTriageException>()),
      );
      expect(calls, 0);
    });
  });
}
