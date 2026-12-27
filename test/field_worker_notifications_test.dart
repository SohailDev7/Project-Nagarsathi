import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:projectnagarsathi/repo/cloudinary_service.dart';
import 'package:projectnagarsathi/repo/field_worker_service.dart';

void main() {
  test(
    'startWork posts in_progress to the OTP worker with the auth token',
    () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(jsonEncode({'ok': true}), 200);
      });
      final service = FieldWorkerService(
        client: client,
        idToken: () async => 'worker-token',
        baseUrl: 'https://worker.test',
      );

      await service.startWork('rep_1');

      expect(captured.method, 'POST');
      expect(captured.url.toString(), 'https://worker.test/reports/status');
      expect(captured.headers['Authorization'], 'Bearer worker-token');
      expect(jsonDecode(captured.body), {
        'reportId': 'rep_1',
        'status': 'in_progress',
      });
    },
  );

  test(
    'submitResolution uploads photos and posts resolved to the OTP worker',
    () async {
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        if (request.url.host == 'api.cloudinary.com') {
          return http.Response(
            jsonEncode({
              'public_id': 'report_rep_1_done',
              'version': 42,
              'format': 'jpg',
              'secure_url': 'https://res.cloudinary.com/demo/image/upload/v42/report_rep_1_done.jpg',
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'ok': true}), 200);
      });
      final cloudinary = CloudinaryService(
        cloudName: 'demo',
        reportUploadPreset: 'nagarsathi-reports',
        client: client,
      );
      final service = FieldWorkerService(
        client: client,
        idToken: () async => 'worker-token',
        baseUrl: 'https://worker.test',
      );

      await service.submitResolution(
        reportId: 'rep_1',
        workerId: '250668',
        photos: [
          Uint8List.fromList([1, 2, 3]),
        ],
        note: 'The road is fixed.',
        cloudinary: cloudinary,
      );

      final post = requests.last;
      expect(post.url.toString(), 'https://worker.test/reports/status');
      expect(post.headers['Authorization'], 'Bearer worker-token');
      final body = jsonDecode(post.body) as Map<String, dynamic>;
      expect(body['reportId'], 'rep_1');
      expect(body['status'], 'resolved');
      expect(body['resolutionNote'], 'The road is fixed.');
      final photos = body['resolutionPhotos'] as List;
      expect(photos.single, contains('res.cloudinary.com/demo/image/upload'));
    },
  );

  test('worker refusal surfaces the server message', () async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'error': 'This report is assigned to another field worker.',
        }),
        403,
      ),
    );
    final service = FieldWorkerService(
      client: client,
      idToken: () async => 'worker-token',
      baseUrl: 'https://worker.test',
    );

    await expectLater(
      service.startWork('rep_1'),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'This report is assigned to another field worker.',
        ),
      ),
    );
  });
}
