import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

/// What the speech service heard, plus the language it settled on.
class TranscriptionResult {
  const TranscriptionResult({required this.text, required this.language});

  final String text;
  final String language;

  bool get isEmpty => text.trim().isEmpty;
}

/// Raised when the transcript could not be produced, with a short code the
/// wizard turns into a friendly line.
class TranscriptionException implements Exception {
  const TranscriptionException(this.code, [this.message]);

  /// `unavailable`, `unauthorized`, `rate-limited`, `too-large`, `failed`.
  final String code;
  final String? message;

  @override
  String toString() => 'TranscriptionException($code): ${message ?? ''}';
}

/// Turns a recorded voice note into text through the Cloudflare worker, which
/// runs Whisper on Workers AI (free tier) and needs no provider key.
///
/// The endpoint is a build-time define, so a build without it still records and
/// attaches audio and simply says transcription is not set up:
///
/// ```text
/// flutter run --dart-define=TRANSCRIPTION_ENDPOINT=https://…/transcribe
/// ```
class TranscriptionService {
  TranscriptionService({
    String? endpoint,
    this.client,
    this.idTokenProvider,
  }) : endpoint = (endpoint ?? defaultEndpoint).trim();

  /// The deployed transcription worker (Workers AI, free tier).
  ///
  /// Override with `--dart-define=TRANSCRIPTION_ENDPOINT=…` to point at a
  /// different deployment; an empty value switches transcription off while
  /// keeping voice-note recording and attachment working.
  static const defaultEndpoint = String.fromEnvironment(
    'TRANSCRIPTION_ENDPOINT',
    defaultValue:
        'https://nagarsathi-transcribe.sohailk2064.workers.dev/transcribe',
  );

  /// Nepali first, English as the alternative: the worker lets Google decide.
  static const nepali = 'ne-NP';
  static const english = 'en-US';

  final String endpoint;

  /// Overridable for tests.
  final http.Client? client;

  /// Supplies the Firebase ID token; defaults to the signed-in citizen.
  final Future<String?> Function()? idTokenProvider;

  bool get isConfigured => endpoint.isNotEmpty;

  Future<TranscriptionResult> transcribe(
    Uint8List audio, {
    String languageCode = nepali,
    String alternativeLanguageCode = english,
  }) async {
    if (!isConfigured) {
      throw const TranscriptionException('unavailable');
    }
    if (audio.isEmpty) {
      throw const TranscriptionException('failed', 'The recording is empty.');
    }

    final token = await _token();
    if (token == null || token.isEmpty) {
      throw const TranscriptionException('unauthorized');
    }

    final httpClient = client ?? http.Client();
    http.Response response;
    try {
      response = await httpClient
          .post(
            Uri.parse(endpoint),
            headers: {
              'content-type': 'application/json',
              'authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'audio': base64Encode(audio),
              'mimeType': 'audio/wav',
              'languageCode': languageCode,
              'alternativeLanguageCode': alternativeLanguageCode,
            }),
          )
          .timeout(const Duration(seconds: 45));
    } catch (_) {
      throw const TranscriptionException('failed');
    } finally {
      if (client == null) httpClient.close();
    }

    Map<String, dynamic>? payload;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) payload = decoded.cast<String, dynamic>();
    } catch (_) {
      payload = null;
    }

    if (response.statusCode != 200) {
      final code = payload?['code'];
      throw TranscriptionException(
        code is String && code.isNotEmpty ? code : 'failed',
        payload?['error'] is String ? payload!['error'] as String : null,
      );
    }

    final text = payload?['transcript'];
    final language = payload?['language'];
    return TranscriptionResult(
      text: text is String ? text.trim() : '',
      language: language is String && language.isNotEmpty ? language : languageCode,
    );
  }

  Future<String?> _token() async {
    final provider = idTokenProvider;
    if (provider != null) return provider();
    try {
      return await FirebaseAuth.instance.currentUser?.getIdToken();
    } catch (_) {
      return null;
    }
  }
}
