import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:projectnagarsathi/features/reports/view_models/report_issue_view_model.dart';
import 'package:projectnagarsathi/models/civic_report.dart';
import 'package:projectnagarsathi/models/report_media.dart';
import 'package:projectnagarsathi/services/transcription_service.dart';
import 'package:projectnagarsathi/services/voice_recorder.dart';

class _FakeRecorder implements ReportVoiceRecorder {
  RecordedVoiceNote? next;
  bool started = false;

  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<void> start() async {
    started = true;
  }

  @override
  Future<RecordedVoiceNote?> stop() async => next;

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  group('voice note policy', () {
    test('only one note fits and the limit is a minute', () {
      expect(ReportMediaPolicy.maxVoiceSeconds, 60);
      expect(ReportMediaPolicy.canAddVoiceNote(const []), isTrue);

      const note = ReportMedia(
        kind: ReportMediaKind.voice,
        name: 'voice-note.wav',
        path: '/tmp/voice.wav',
        durationSeconds: 42,
      );
      expect(ReportMediaPolicy.canAddVoiceNote([note]), isFalse);
      expect(ReportMediaPolicy.voiceNote([note])?.durationSeconds, 42);
      expect(note.isVoice, isTrue);
      expect(note.isPhoto, isFalse);
    });

    test('a draft keeps the voice note through a JSON round trip', () {
      final draft = ReportDraft(
        description: 'A deep pothole near the school gate.',
        media: const [
          ReportMedia(
            kind: ReportMediaKind.voice,
            name: 'voice-note.wav',
            path: '/tmp/report_voice_1.wav',
            durationSeconds: 37,
          ),
        ],
        step: 1,
      );

      final restored = ReportDraft.tryFromJson(
        jsonDecode(jsonEncode(draft.toJson())),
      );

      expect(restored, isNotNull);
      expect(restored!.voiceNote?.path, '/tmp/report_voice_1.wav');
      expect(restored.voiceNote?.durationSeconds, 37);
      expect(restored.description, draft.description);
    });
  });

  group('voice note transcript', () {
    late Directory temp;
    late _FakeRecorder recorder;
    late List<String> languageCodes;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('ns_voice_test');
      final file = File('${temp.path}${Platform.pathSeparator}note.wav')
        ..writeAsBytesSync(Uint8List.fromList([1, 2, 3, 4]));
      recorder = _FakeRecorder()
        ..next = RecordedVoiceNote(
          path: file.path,
          bytes: Uint8List.fromList([1, 2, 3, 4]),
          duration: const Duration(seconds: 12),
        );
      languageCodes = <String>[];
    });

    tearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    ReportIssueViewModel buildViewModel() {
      final service = TranscriptionService(
        endpoint: 'https://example.test/transcribe',
        idTokenProvider: () async => 'token-123',
        client: MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          languageCodes.add('${body['languageCode']}');
          return http.Response(
            jsonEncode({'transcript': 'खाल्डो छ', 'language': 'ne'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      return ReportIssueViewModel(
        voiceRecorder: recorder,
        transcriptionService: service,
      );
    }

    Future<void> recordAndWait(ReportIssueViewModel vm) async {
      await vm.startVoiceNote();
      await vm.stopVoiceNote();
      // stopVoiceNote finishes the transcription in the background.
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }

    test('records in Nepali by default and appends the transcript', () async {
      final vm = buildViewModel();
      addTearDown(vm.dispose);

      await recordAndWait(vm);

      expect(recorder.started, isTrue);
      expect(vm.hasTranscript, isTrue);
      expect(vm.description.text, 'खाल्डो छ');
      expect(languageCodes, ['ne-NP']);
    });

    test('the language switch reaches the service', () async {
      final vm = buildViewModel();
      addTearDown(vm.dispose);
      vm.setVoiceLanguage('en');

      await recordAndWait(vm);

      expect(vm.voiceLanguage, 'en');
      expect(languageCodes, ['en-US']);
    });

    test('deleting the note takes its transcript back out', () async {
      final vm = buildViewModel();
      addTearDown(vm.dispose);
      await recordAndWait(vm);

      vm.removeVoiceNote();

      expect(vm.voiceNote, isNull);
      expect(vm.hasTranscript, isFalse);
      expect(vm.description.text, isEmpty);
    });

    test('deleting the note keeps words the citizen typed', () async {
      final vm = buildViewModel();
      addTearDown(vm.dispose);
      vm.description.text = 'School gate';
      await recordAndWait(vm);

      expect(vm.description.text, 'School gate\nखाल्डो छ');

      vm.removeVoiceNote();

      expect(vm.description.text, 'School gate');
    });
  });

  group('TranscriptionService', () {
    final audio = Uint8List.fromList([1, 2, 3, 4]);

    test('sends the token and audio, then returns the transcript', () async {
      late http.Request captured;
      final service = TranscriptionService(
        endpoint: 'https://example.test/transcribe',
        idTokenProvider: () async => 'token-123',
        client: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({'transcript': '  खाल्डो छ  ', 'language': 'ne-NP'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      final result = await service.transcribe(audio);

      expect(result.text, 'खाल्डो छ');
      expect(result.language, 'ne-NP');
      expect(captured.headers['authorization'], 'Bearer token-123');
      final body = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(body['audio'], base64Encode(audio));
      expect(body['languageCode'], 'ne-NP');
      expect(body['alternativeLanguageCode'], 'en-US');
    });

    test('maps a worker error code through', () async {
      final service = TranscriptionService(
        endpoint: 'https://example.test/transcribe',
        idTokenProvider: () async => 'token-123',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({'code': 'rate-limited', 'error': 'Slow down'}),
            429,
          ),
        ),
      );

      await expectLater(
        service.transcribe(audio),
        throwsA(
          isA<TranscriptionException>().having(
            (error) => error.code,
            'code',
            'rate-limited',
          ),
        ),
      );
    });

    test('an unconfigured build reports unavailable without a request', () {
      final service = TranscriptionService(
        endpoint: '',
        client: MockClient((_) async => throw StateError('should not run')),
      );

      expect(service.isConfigured, isFalse);
      expect(
        () => service.transcribe(audio),
        throwsA(
          isA<TranscriptionException>().having(
            (error) => error.code,
            'code',
            'unavailable',
          ),
        ),
      );
    });
  });
}
