import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:projectnagarsathi/model/civic_report.dart';
import 'package:projectnagarsathi/model/field_worker.dart';
import 'package:projectnagarsathi/model/report_progress.dart';
import 'package:projectnagarsathi/repo/field_worker_service.dart';
import 'package:projectnagarsathi/repo/ward_triage_service.dart';

class _FakeFieldWorkerService extends FieldWorkerService {
  const _FakeFieldWorkerService(this.worker);

  final FieldWorker? worker;

  @override
  Future<FieldWorker?> findActiveByWorkerId(String workerId) async {
    if (worker == null || worker!.workerId != workerId.trim()) return null;
    return worker;
  }
}

const _worker = FieldWorker(
  uid: 'worker-1',
  workerId: '102345',
  fullName: 'Ram Bahadur',
  email: 'ram@example.com',
);

WardTriageService _service(
  Future<http.Response> Function(http.Request request) respond, {
  Future<String?> Function()? idToken,
  FieldWorkerService workerService = const _FakeFieldWorkerService(_worker),
}) {
  return WardTriageService(
    client: MockClient(respond),
    idToken: idToken ?? () async => 'id-token',
    baseUrl: 'https://worker.test',
    workerService: workerService,
  );
}

http.Response _json(Map<String, Object?> body, int status) =>
    http.Response(jsonEncode(body), status);

void main() {
  group('US-27 Phase 3 WardTriageService official comments endpoint', () {
    test('posts report id, comment id and text to the worker with the token',
        () async {
      late http.Request captured;
      final service = _service((request) async {
        captured = request;
        return _json({
          'comment': {'id': 'comment_abc123', 'reportId': 'rep_1'},
          'notification': {'state': 'done', 'notified': 1, 'failed': 0},
        }, 200);
      });

      final result = await service.addOfficialComment(
        reportId: 'rep_1',
        text: '  Team checked the bin.  ',
        commentId: 'comment_abc123',
      );

      expect(captured.method, 'POST');
      expect(captured.url.toString(), 'https://worker.test/reports/comments');
      expect(captured.headers['Authorization'], 'Bearer id-token');
      expect(captured.headers['Content-Type'], 'application/json');
      expect(jsonDecode(captured.body), {
        'reportId': 'rep_1',
        'commentId': 'comment_abc123',
        'text': 'Team checked the bin.',
      });
      expect(result.id, 'comment_abc123');
      expect(result.reportId, 'rep_1');
      expect(result.notificationState, 'done');
    });

    test('makes a fresh comment id per call when none is passed', () async {
      final ids = <String>[];
      final service = _service((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        ids.add(body['commentId'] as String);
        return _json({
          'comment': {'id': body['commentId']},
          'notification': {'state': 'done'},
        }, 200);
      });

      await service.addOfficialComment(reportId: 'rep_1', text: 'First');
      await service.addOfficialComment(reportId: 'rep_1', text: 'Second');

      expect(ids, hasLength(2));
      expect(ids[0], isNot(ids[1]));
      for (final id in ids) {
        expect(RegExp(r'^[A-Za-z0-9_-]{8,64}$').hasMatch(id), isTrue);
      }
    });

    test('empty, whitespace or too long text is rejected before any request',
        () async {
      var calls = 0;
      final service = _service((request) async {
        calls++;
        return _json({}, 200);
      });

      for (final text in ['', '   ', '\n\t', 'x' * 1001]) {
        await expectLater(
          service.addOfficialComment(reportId: 'rep_1', text: text),
          throwsArgumentError,
        );
      }
      await expectLater(
        service.addOfficialComment(reportId: '', text: 'Hi'),
        throwsArgumentError,
      );
      await expectLater(
        service.addOfficialComment(
          reportId: 'rep_1',
          text: 'Hi',
          commentId: 'bad id',
        ),
        throwsArgumentError,
      );
      expect(calls, 0);
    });

    test('a 401 asks the officer to sign in again', () async {
      final service = _service((request) async => _json({}, 401));
      await expectLater(
        service.addOfficialComment(reportId: 'rep_1', text: 'Update'),
        throwsA(
          isA<WardTriageException>().having(
            (error) => error.message,
            'message',
            'Sign in again to add an official comment.',
          ),
        ),
      );
    });

    test('a 403 shows the server message about the ward', () async {
      final service = _service(
        (request) async => _json({
          'error': 'This report belongs to another ward.',
        }, 403),
      );
      await expectLater(
        service.addOfficialComment(reportId: 'rep_1', text: 'Update'),
        throwsA(
          isA<WardTriageException>().having(
            (error) => error.message,
            'message',
            'This report belongs to another ward.',
          ),
        ),
      );
    });

    test('a 409 keeps the machine code for the view model', () async {
      final service = _service(
        (request) async => _json({
          'error': 'This comment already exists.',
          'code': 'conflict',
        }, 409),
      );
      await expectLater(
        service.addOfficialComment(reportId: 'rep_1', text: 'Update'),
        throwsA(
          isA<WardTriageException>().having(
            (error) => error.code,
            'code',
            'conflict',
          ),
        ),
      );
    });

    test('a server failure keeps the readable message', () async {
      final service = _service(
        (request) async =>
            _json({'error': 'Could not save the comment. Try again.'}, 502),
      );
      await expectLater(
        service.addOfficialComment(reportId: 'rep_1', text: 'Update'),
        throwsA(
          isA<WardTriageException>().having(
            (error) => error.message,
            'message',
            'Could not save the comment. Try again.',
          ),
        ),
      );
    });

    test('a network failure becomes a readable message', () async {
      final service = _service((request) async {
        throw http.ClientException('offline');
      });
      await expectLater(
        service.addOfficialComment(reportId: 'rep_1', text: 'Update'),
        throwsA(
          isA<WardTriageException>().having(
            (error) => error.message,
            'message',
            'Could not reach NagarSathi. Check your connection and try again.',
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
        service.addOfficialComment(reportId: 'rep_1', text: 'Update'),
        throwsA(isA<WardTriageException>()),
      );
      expect(calls, 0);
    });
  });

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
      expect(
        jsonDecode(captured.body),
        {'reportId': 'rep_1', 'status': SubmittedReport.statusAssigned},
      );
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

      expect(captured.method, 'POST');
      expect(captured.url.toString(), 'https://worker.test/reports/status');
      expect(captured.headers['Authorization'], 'Bearer id-token');
      expect(
        jsonDecode(captured.body),
        {'reportId': 'rep_1', 'status': SubmittedReport.statusUnderReview},
      );
    });

    test('assignToField posts an assigned status change', () async {
      late http.Request captured;
      final service = _service((request) async {
        captured = request;
        return _json({'report': {'id': 'rep_1', 'status': 'assigned'}}, 200);
      });

      final worker = await service.assignToField(
        reportId: 'rep_1',
        team: MaintenanceTeam.roads,
        workerId: '102345',
        note: 'Roads crew starts tomorrow.',
      );

      expect(worker.workerId, '102345');
      expect(captured.method, 'POST');
      expect(captured.url.toString(), 'https://worker.test/reports/status');
      expect(captured.headers['Authorization'], 'Bearer id-token');
      expect(jsonDecode(captured.body), {
        'reportId': 'rep_1',
        'status': SubmittedReport.statusAssigned,
        'assignedTeam': 'roads',
        'assignedWorkerId': '102345',
        'assignedStaff': 'Ram Bahadur',
        'progressNote': 'Roads crew starts tomorrow.',
      });
    });

    test('assignToField rejects a worker ID with no active account', () async {
      var calls = 0;
      final service = _service((request) async {
        calls++;
        return _json({}, 200);
      });

      await expectLater(
        service.assignToField(
          reportId: 'rep_1',
          team: MaintenanceTeam.roads,
          workerId: '999999',
        ),
        throwsArgumentError,
      );
      expect(calls, 0);
    });

    test('assignToField validates the note before any request', () async {
      var calls = 0;
      final service = _service((request) async {
        calls++;
        return _json({}, 200);
      });

      await expectLater(
        service.assignToField(
          reportId: 'rep_1',
          team: MaintenanceTeam.roads,
          workerId: '102345',
          note: 'no',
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

    test('a 403 shows the server message about the ward', () async {
      final service = _service(
        (request) async => _json({
          'error': 'This report belongs to another ward.',
        }, 403),
      );
      await expectLater(
        service.updateReportStatus(
          reportId: 'rep_1',
          status: SubmittedReport.statusUnderReview,
        ),
        throwsA(
          isA<WardTriageException>().having(
            (error) => error.message,
            'message',
            'This report belongs to another ward.',
          ),
        ),
      );
    });

    test('a 409 keeps the machine code for the view model', () async {
      final service = _service(
        (request) async => _json({
          'error': 'This report changed. Refresh and try again.',
          'code': 'conflict',
        }, 409),
      );
      await expectLater(
        service.updateReportStatus(
          reportId: 'rep_1',
          status: SubmittedReport.statusUnderReview,
        ),
        throwsA(
          isA<WardTriageException>().having(
            (error) => error.code,
            'code',
            'conflict',
          ),
        ),
      );
    });

    test('a network failure becomes a readable message', () async {
      final service = _service((request) async {
        throw http.ClientException('offline');
      });
      await expectLater(
        service.updateReportStatus(
          reportId: 'rep_1',
          status: SubmittedReport.statusUnderReview,
        ),
        throwsA(
          isA<WardTriageException>().having(
            (error) => error.message,
            'message',
            'Could not reach NagarSathi. Check your connection and try again.',
          ),
        ),
      );
    });
  });
}
