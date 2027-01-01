import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:projectnagarsathi/repo/moderation_service.dart';

ModerationService _service(
  MockClient client, {
  String? token = 'id-token',
  Duration timeout = const Duration(seconds: 3),
}) {
  return ModerationService(
    client: client,
    backendUrl: 'https://worker.test',
    idTokenReader: () async => token,
    timeout: timeout,
  );
}

void main() {
  test('findDuplicates sends the report id and parses AI matches', () async {
    final client = MockClient((request) async {
      expect(
        request.url.toString(),
        'https://worker.test/moderation/duplicate-candidates',
      );
      expect(request.headers['Authorization'], 'Bearer id-token');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['reportId'], 'rep_1');
      return http.Response(
        jsonEncode({
          'provider': 'gemini',
          'matches': [
            {
              'reportId': 'rep_2',
              'trackingCode': 'NS-BBBBBB',
              'confidence': 0.87,
              'reason': 'Same overflowing bin at the ward office.',
              'description': 'Garbage bin overflowing by the gate.',
              'category': 'waste',
              'ward': 16,
              'createdAt': '2026-12-19T09:00:00.000Z',
              'upvoteCount': 4,
              'likeCount': 2,
            },
            {'reportId': ''},
          ],
        }),
        200,
      );
    });

    final matches = await _service(client).findDuplicates('rep_1');

    expect(matches.length, 1);
    expect(matches.first.reportId, 'rep_2');
    expect(matches.first.trackingCode, 'NS-BBBBBB');
    expect(matches.first.confidencePercent, 87);
    expect(matches.first.upvoteCount, 4);
    expect(matches.first.likeCount, 2);
    expect(matches.first.ward, 16);
    expect(matches.first.reason, contains('overflowing bin'));
  });

  test('merge returns the combined upvotes, subscribers and comments', () async {
    final client = MockClient((request) async {
      expect(
        request.url.toString(),
        'https://worker.test/moderation/merge-duplicate',
      );
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['primaryReportId'], 'rep_1');
      expect(body['duplicateReportId'], 'rep_2');
      return http.Response(
        jsonEncode({
          'merged': true,
          'primary': {
            'reportId': 'rep_1',
            'trackingCode': 'NS-AAAAAA',
            'upvoteCount': 5,
            'subscriberCount': 3,
            'commentsMerged': 2,
          },
          'duplicate': {
            'reportId': 'rep_2',
            'trackingCode': 'NS-BBBBBB',
            'mergedInto': 'rep_1',
          },
        }),
        200,
      );
    });

    final result = await _service(client).merge(
      primaryReportId: 'rep_1',
      duplicateReportId: 'rep_2',
    );

    expect(result.primaryTrackingCode, 'NS-AAAAAA');
    expect(result.duplicateTrackingCode, 'NS-BBBBBB');
    expect(result.upvoteCount, 5);
    expect(result.subscriberCount, 3);
    expect(result.commentsMerged, 2);
  });

  test('flag sends the reason and returns the warning delivery state', () async {
    final client = MockClient((request) async {
      expect(request.url.toString(), 'https://worker.test/moderation/flag-spam');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['reportId'], 'rep_1');
      expect(body['reason'], 'spam');
      expect(body['note'], 'Repeated junk');
      return http.Response(
        jsonEncode({
          'flagged': true,
          'reportId': 'rep_1',
          'trackingCode': 'NS-AAAAAA',
          'reason': 'spam',
          'hidden': true,
          'warning': {'inApp': true, 'email': 'sent'},
        }),
        200,
      );
    });

    final result = await _service(
      client,
    ).flag(reportId: 'rep_1', reason: 'spam', note: 'Repeated junk');

    expect(result.trackingCode, 'NS-AAAAAA');
    expect(result.inAppNotice, isTrue);
    expect(result.emailStatus, 'sent');
    expect(result.emailed, isTrue);
    expect(result.alreadyFlagged, isFalse);
  });

  test('dispute and resolveDispute call their routes', () async {
    final requested = <String>[];
    final client = MockClient((request) async {
      requested.add(request.url.path);
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (request.url.path == '/moderation/dispute-flag') {
        expect(body['reportId'], 'rep_1');
        expect(body['message'], 'This is a real issue.');
      } else {
        expect(body['reportId'], 'rep_1');
        expect(body['decision'], 'restore');
        expect(body['note'], 'Verified on site.');
      }
      return http.Response(jsonEncode({'ok': true}), 200);
    });

    final service = _service(client);
    await service.dispute(reportId: 'rep_1', message: 'This is a real issue.');
    await service.resolveDispute(
      reportId: 'rep_1',
      decision: 'restore',
      note: 'Verified on site.',
    );

    expect(requested, [
      '/moderation/dispute-flag',
      '/moderation/resolve-dispute',
    ]);
  });

  test('a server error message is surfaced as ModerationException', () async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'error': 'Only a verified super-admin or an active staff manager can moderate reports.',
        }),
        403,
      ),
    );

    await expectLater(
      _service(client).flag(reportId: 'rep_1'),
      throwsA(
        isA<ModerationException>().having(
          (error) => error.message,
          'message',
          contains('Only a verified super-admin'),
        ),
      ),
    );
  });

  test('without a signed-in account nothing is sent', () async {
    var called = false;
    final client = MockClient((_) async {
      called = true;
      return http.Response('{}', 200);
    });
    await expectLater(
      _service(client, token: null).findDuplicates('rep_1'),
      throwsA(isA<ModerationException>()),
    );
    expect(called, isFalse);
  });
}
