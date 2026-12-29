import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:projectnagarsathi/model/civic_report.dart';
import 'package:projectnagarsathi/model/issue_category.dart';
import 'package:projectnagarsathi/model/issue_suggestion.dart';
import 'package:projectnagarsathi/repo/issue_classifier_service.dart';

final _photo = Uint8List.fromList(List<int>.filled(2048, 7));

IssueClassifierService _service(
  MockClient client, {
  Duration timeout = const Duration(seconds: 3),
}) {
  return IssueClassifierService(
    client: client,
    backendUrl: 'https://worker.test',
    idTokenReader: () async => 'id-token',
    timeout: timeout,
  );
}

void main() {
  test('a confident answer becomes a suggestion', () async {
    final client = MockClient((request) async {
      expect(request.url.toString(), 'https://worker.test/ai/classify-issue');
      expect(request.headers['Authorization'], 'Bearer id-token');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['mimeType'], 'image/jpeg');
      expect((body['image'] as String).isNotEmpty, isTrue);
      final firstCategory =
          (body['categories'] as List).first as Map<String, dynamic>;
      expect(firstCategory['key'], 'pothole');
      expect(firstCategory['label'], 'Pothole');
      expect(firstCategory['parent'], 'roads');
      return http.Response(
        jsonEncode({
          'category': 'pothole',
          'confidence': 0.92,
          'severity': 'high',
          'provider': 'gemini',
          'latencyMs': 1200,
          'description':
              'A deep pothole in the middle of the road is holding water.',
        }),
        200,
      );
    });

    final result = await _service(client)
        .classify(photo: _photo, categories: IssueCategory.builtIns);

    expect(result.status, AiScanStatus.suggestion);
    final suggestion = result.suggestion!;
    expect(suggestion.categoryKey, 'pothole');
    expect(suggestion.confidencePercent, 92);
    expect(suggestion.severity, ReportPriority.high);
    expect(suggestion.provider, 'gemini');
    expect(suggestion.isConfident, isTrue);
    expect(
      suggestion.description,
      'A deep pothole in the middle of the road is holding water.',
    );
  });

  test('quick tags and the app language go with the photo', () async {
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['language'], 'ne');
      final tags = body['quickTags'] as List;
      expect((tags.first as Map)['key'], 'urgent_hazard');
      expect((tags.first as Map)['label'], 'Urgent Hazard');
      return http.Response(
        jsonEncode({
          'category': 'pothole',
          'confidence': 0.9,
          'severity': 'high',
          'tags': ['vehicle_fall_risk', 'made_up_tag'],
        }),
        200,
      );
    });

    final result = await _service(client).classify(
      photo: _photo,
      categories: IssueCategory.builtIns,
      quickTags: ReportQuickTag.values,
      language: 'ne',
    );

    expect(result.hasSuggestion, isTrue);
    expect(result.suggestion!.quickTagKeys, ['vehicle_fall_risk']);
  });

  test('a low-confidence answer is a best guess the citizen confirms', () async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'category': 'waste',
          'confidence': 0.4,
          'severity': 'low',
          'uncertain': true,
        }),
        200,
      ),
    );

    final result = await _service(client)
        .classify(photo: _photo, categories: IssueCategory.builtIns);

    expect(result.status, AiScanStatus.suggestion);
    expect(result.suggestion!.isBestGuess, isTrue);
  });

  test('the exact map pin goes with the photo', () async {
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['latitude'], 27.71719);
      expect(body['longitude'], 85.324);
      expect(body['location'], 'Samakhusi, Ward 16');
      return http.Response(
        jsonEncode({
          'category': 'pothole',
          'confidence': 0.9,
          'severity': 'high',
        }),
        200,
      );
    });

    final result = await _service(client).classify(
      photo: _photo,
      categories: IssueCategory.builtIns,
      location: 'Samakhusi, Ward 16',
      latitude: 27.71719,
      longitude: 85.324,
    );

    expect(result.hasSuggestion, isTrue);
  });

  test('an answer with no summary carries no description', () async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'category': 'pothole',
          'confidence': 0.9,
          'severity': 'high',
        }),
        200,
      ),
    );

    final result = await _service(client)
        .classify(photo: _photo, categories: IssueCategory.builtIns);

    expect(result.hasSuggestion, isTrue);
    expect(result.suggestion!.description, isNull);
  });

  test('an unclear photo falls back to manual selection', () async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({'unclear': true, 'reason': 'not-sure'}),
        200,
      ),
    );

    final result = await _service(client)
        .classify(photo: _photo, categories: IssueCategory.builtIns);

    expect(result.status, AiScanStatus.unclear);
  });

  test('a photo that is not a civic issue says so', () async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({'unclear': true, 'reason': 'not-civic'}),
        200,
      ),
    );

    final result = await _service(client)
        .classify(photo: _photo, categories: IssueCategory.builtIns);

    expect(result.status, AiScanStatus.notCivic);
  });

  test('a server error is a failure the citizen can retry', () async {
    final client = MockClient(
      (_) async => http.Response(jsonEncode({'error': 'nope'}), 500),
    );

    final result = await _service(client)
        .classify(photo: _photo, categories: IssueCategory.builtIns);

    expect(result.status, AiScanStatus.failed);
  });

  test('no provider available is a failure the citizen can retry', () async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({'unclear': true, 'reason': 'unavailable'}),
        200,
      ),
    );

    final result = await _service(client)
        .classify(photo: _photo, categories: IssueCategory.builtIns);

    expect(result.status, AiScanStatus.failed);
  });

  test('a slow answer is dropped inside the 3 second budget', () async {
    final client = MockClient((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      return http.Response(
        jsonEncode({
          'category': 'pothole',
          'confidence': 0.9,
          'severity': 'high',
        }),
        200,
      );
    });

    final result = await _service(
      client,
      timeout: const Duration(milliseconds: 40),
    ).classify(photo: _photo, categories: IssueCategory.builtIns);

    expect(result.status, AiScanStatus.failed);
  });

  test('a category outside the picker is ignored', () async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'category': 'not-a-category',
          'confidence': 0.99,
          'severity': 'high',
        }),
        200,
      ),
    );

    final result = await _service(client)
        .classify(photo: _photo, categories: IssueCategory.builtIns);

    expect(result.status, AiScanStatus.unclear);
  });

  test('an answer below the best guess floor is ignored', () async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({'category': 'waste', 'confidence': 0.1, 'severity': 'low'}),
        200,
      ),
    );

    final result = await _service(client)
        .classify(photo: _photo, categories: IssueCategory.builtIns);

    expect(result.status, AiScanStatus.unclear);
  });

  test('a refused token is a failure', () async {
    final client = MockClient(
      (_) async => http.Response(jsonEncode({'error': 'nope'}), 401),
    );

    final result = await _service(client)
        .classify(photo: _photo, categories: IssueCategory.builtIns);

    expect(result.status, AiScanStatus.failed);
  });

  test('without a signed-in account nothing is sent', () async {
    var called = false;
    final client = MockClient((_) async {
      called = true;
      return http.Response('{}', 200);
    });
    final service = IssueClassifierService(
      client: client,
      backendUrl: 'https://worker.test',
      idTokenReader: () async => null,
    );

    final result = await service.classify(
      photo: _photo,
      categories: IssueCategory.builtIns,
    );
    expect(result.status, AiScanStatus.failed);
    expect(called, isFalse);
  });

  test('a thumbs up is sent with the suggestion it rates', () async {
    final client = MockClient((request) async {
      expect(request.url.toString(), 'https://worker.test/ai/feedback');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['vote'], 'up');
      expect(body['category'], 'pothole');
      expect(body['severity'], 'high');
      expect(body['provider'], 'gemini');
      return http.Response(jsonEncode({'ok': true}), 200);
    });

    const suggestion = AiSuggestion(
      categoryKey: 'pothole',
      confidence: 0.92,
      severity: ReportPriority.high,
      provider: 'gemini',
    );
    expect(
      await _service(client).sendFeedback(vote: 'up', suggestion: suggestion),
      isTrue,
    );
    expect(
      await _service(client).sendFeedback(vote: 'maybe', suggestion: suggestion),
      isFalse,
    );
  });

  test('a draft keeps the AI suggestion, quick tags and severity', () {
    const suggestion = AiSuggestion(
      categoryKey: 'pothole',
      confidence: 0.92,
      severity: ReportPriority.high,
      provider: 'gemini',
      quickTagKeys: ['urgent_hazard'],
    );
    final draft = ReportDraft(
      category: IssueCategory.pothole,
      description: 'Deep pothole outside the school gate',
      priority: ReportPriority.high,
      aiSuggestion: suggestion,
    );

    final restored = ReportDraft.tryFromJson(
      jsonDecode(jsonEncode(draft.toJson())),
    );

    expect(restored, isNotNull);
    expect(restored!.priority, ReportPriority.high);
    expect(restored.aiSuggestion, isNotNull);
    expect(restored.aiSuggestion!.categoryKey, 'pothole');
    expect(restored.aiSuggestion!.confidencePercent, 92);
    expect(restored.aiSuggestion!.severity, ReportPriority.high);
    expect(restored.aiSuggestion!.quickTagKeys, ['urgent_hazard']);

    final report = SubmittedReport(
      id: 'rep-ai-tags',
      category: IssueCategory.pothole,
      description: 'Deep pothole outside the school gate',
      createdAt: DateTime.utc(2026, 12, 10),
      priority: ReportPriority.high,
      quickTags: const ['Urgent Hazard'],
      aiSuggestion: suggestion,
    );
    final restoredReport = SubmittedReport.tryFromJson(
      jsonDecode(jsonEncode(report.toJson())),
    );

    expect(restoredReport, isNotNull);
    expect(restoredReport!.priority, ReportPriority.high);
    expect(restoredReport.quickTags, ['Urgent Hazard']);
    expect(restoredReport.aiSuggestion?.categoryKey, 'pothole');
  });
}
