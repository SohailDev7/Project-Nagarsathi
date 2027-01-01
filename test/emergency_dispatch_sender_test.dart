import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:projectnagarsathi/repo/emergency_dispatch_sender.dart';

void main() {
  test('dispatch posts the report id to the central worker', () async {
    Uri? capturedUrl;
    String? auth;
    String? body;
    final sender = EmergencyDispatchSender(
      endpoint: 'https://central.test/',
      client: MockClient((request) async {
        capturedUrl = request.url;
        auth = request.headers['Authorization'];
        body = request.body;
        return http.Response('{"ok":true}', 200);
      }),
      idToken: () async => 'id-token',
    );

    final result = await sender.dispatch(reportId: 'rep-123');

    expect(result, isTrue);
    expect(capturedUrl.toString(), 'https://central.test/reports/emergency');
    expect(auth, 'Bearer id-token');
    expect(body, '{"reportId":"rep-123"}');
  });

  test('dispatch returns false without a session or accepted response', () async {
    var calls = 0;
    final noToken = EmergencyDispatchSender(
      endpoint: 'https://central.test',
      client: MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      }),
      idToken: () async => null,
    );
    expect(await noToken.dispatch(reportId: 'rep-123'), isFalse);
    expect(calls, 0);

    final refused = EmergencyDispatchSender(
      endpoint: 'https://central.test',
      client: MockClient((_) async => http.Response('{"error":"no"}', 403)),
      idToken: () async => 'id-token',
    );
    expect(await refused.dispatch(reportId: 'rep-123'), isFalse);
  });
}
