import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:projectnagarsathi/services/cloudinary_service.dart';

Map<String, dynamic> _uploadPayload({
  required String publicId,
  int version = 1795869339,
}) {
  return {
    'asset_id': 'ffa7ec74ef3416c81eb13a2dfc35fc9c',
    'public_id': publicId,
    'version': version,
    'format': 'png',
    'width': 512,
    'height': 512,
    'secure_url':
        'https://res.cloudinary.com/demo/image/upload/v$version/$publicId.png',
    'asset_folder': 'nagarsathi/avatars',
  };
}

void main() {
  test('reports whether each upload path is configured', () {
    expect(
      CloudinaryService(cloudName: '', uploadPreset: '').isConfigured,
      isFalse,
    );
    expect(
      CloudinaryService(cloudName: 'demo', uploadPreset: '').isConfigured,
      isFalse,
    );
    expect(
      CloudinaryService(cloudName: 'demo', uploadPreset: 'preset').isConfigured,
      isTrue,
    );
    expect(
      CloudinaryService(
        cloudName: 'demo',
        reportUploadPreset: '',
      ).isReportUploadConfigured,
      isFalse,
    );
    expect(
      CloudinaryService(
        cloudName: 'demo',
        reportUploadPreset: 'nagarsathi-reports',
      ).isReportUploadConfigured,
      isTrue,
    );
  });

  test('adds the avatar transformation to a delivery URL once', () {
    const secureUrl =
        'https://res.cloudinary.com/demo/image/upload/v1/nagarsathi/avatars/u1.png';
    const expected =
        'https://res.cloudinary.com/demo/image/upload/c_fill,w_400,h_400,q_auto,f_auto/v1/nagarsathi/avatars/u1.png';

    expect(CloudinaryService.avatarDeliveryUrl(secureUrl), expected);
    expect(CloudinaryService.avatarDeliveryUrl(expected), expected);
    expect(
      CloudinaryService.avatarDeliveryUrl('https://example.com/avatar.png'),
      'https://example.com/avatar.png',
    );
  });

  test('uploads an avatar through the avatar preset', () async {
    late http.Request captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response(
        jsonEncode(
          _uploadPayload(publicId: 'avatar_u1_1795869339', version: 9),
        ),
        200,
      );
    });

    final url = await CloudinaryService(
      cloudName: 'demo',
      uploadPreset: 'nagarsathi-avatars',
      client: client,
    ).uploadAvatar(Uint8List.fromList([1, 2, 3]), uid: 'u1');

    expect(
      url,
      'https://res.cloudinary.com/demo/image/upload/'
      'c_fill,w_400,h_400,q_auto,f_auto/v9/avatar_u1_1795869339.png',
    );
    expect(captured.url.host, 'api.cloudinary.com');
    expect(captured.url.path, '/v1_1/demo/image/upload');
    expect(captured.body, contains('nagarsathi-avatars'));
    expect(captured.body, contains('nagarsathi/avatars'));
    expect(captured.body, contains('avatar_u1_'));
  });

  test('uploads a report photo through the reports preset', () async {
    late http.Request captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response(
        jsonEncode(
          _uploadPayload(publicId: 'report_r1_1795869339', version: 42),
        ),
        200,
      );
    });

    final photo = await CloudinaryService(
      cloudName: 'demo',
      uploadPreset: 'nagarsathi-avatars',
      reportUploadPreset: 'nagarsathi-reports',
      client: client,
    ).uploadReportPhoto(Uint8List.fromList([1, 2, 3]), reportId: 'r1');

    expect(photo.url, contains('c_limit,w_1600,q_auto,f_auto/v42/'));
    expect(
      photo.thumbnailUrl,
      contains('c_fill,w_480,h_320,q_auto,f_auto/v42/'),
    );
    expect(photo.publicId, 'report_r1_1795869339');
    expect(captured.body, contains('nagarsathi-reports'));
    expect(captured.body, contains('report_r1_'));
    // The reports preset owns the folder; no per-request folder is sent.
    expect(captured.body, isNot(contains('nagarsathi/avatars')));
  });

  test('throws when Cloudinary rejects the upload', () async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'error': {'message': 'Upload preset not found'},
        }),
        400,
      ),
    );

    expect(
      () => CloudinaryService(
        cloudName: 'demo',
        uploadPreset: 'missing',
        client: client,
      ).uploadAvatar(Uint8List.fromList([1]), uid: 'u1'),
      throwsA(
        isA<CloudinaryException>().having(
          (error) => error.message,
          'message',
          'Upload preset not found',
        ),
      ),
    );
  });

  test('refuses to upload when the preset is missing', () {
    expect(
      () =>
          CloudinaryService(cloudName: 'demo')
              .uploadAvatar(Uint8List.fromList([1]), uid: 'u1'),
      throwsA(isA<CloudinaryException>()),
    );
    expect(
      () => CloudinaryService(
        cloudName: 'demo',
        reportUploadPreset: '',
      ).uploadReportPhoto(Uint8List.fromList([1]), reportId: 'r1'),
      throwsA(isA<CloudinaryException>()),
    );
  });
}
