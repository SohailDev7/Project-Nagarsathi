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

    final suggestion = await _service(client)
        .classify(photo: _photo, categories: IssueCategory.builtIns);

    expect(suggestion, isNotNull);
    expect(suggestion!.categoryKey, 'pothole');
    expect(suggestion.confidencePercent, 92);
    expect(suggestion.severity, ReportPriority.high);
    expect(suggestion.provider, 'gemini');
    expect(
      suggestion.description,
      'A deep pothole in the middle of the road is holding water.',
    );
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

    final suggestion = await _service(client).classify(
      photo: _photo,
      categories: IssueCategory.builtIns,
      location: 'Samakhusi, Ward 16',
      latitude: 27.71719,
      longitude: 85.324,
    );

    expect(suggestion, isNotNull);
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

    final suggestion = await _service(client)
        .classify(photo: _photo, categories: IssueCategory.builtIns);

    expect(suggestion, isNotNull);
    expect(suggestion!.description, isNull);
  });

  test('an unclear photo falls back to manual selection', () async {
    final client = MockClient(
      (_) async => http.Response(jsonEncode({'unclear': true}), 200),
    );

    expect(
      await _service(client)
          .classify(photo: _photo, categories: IssueCategory.builtIns),
      isNull,
    );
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

    final suggestion = await _service(
      client,
      timeout: const Duration(milliseconds: 40),
    ).classify(photo: _photo, categories: IssueCategory.builtIns);

    expect(suggestion, isNull);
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

    expect(
      await _service(client)
          .classify(photo: _photo, categories: IssueCategory.builtIns),
      isNull,
    );
  });

  test('a low confidence answer is ignored', () async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({'category': 'waste', 'confidence': 0.3, 'severity': 'low'}),
        200,
      ),
    );

    expect(
      await _service(client)
          .classify(photo: _photo, categories: IssueCategory.builtIns),
      isNull,
    );
  });

  test('a refused token is ignored', () async {
    final client = MockClient(
      (_) async => http.Response(jsonEncode({'error': 'nope'}), 401),
    );

    expect(
      await _service(client)
          .classify(photo: _photo, categories: IssueCategory.builtIns),
      isNull,
    );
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

    expect(
      await service.classify(photo: _photo, categories: IssueCategory.builtIns),
      isNull,
    );
    expect(called, isFalse);
  });

  test('a draft keeps the AI suggestion and severity', () {
    const suggestion = AiSuggestion(
      categoryKey: 'pothole',
      confidence: 0.92,
      severity: ReportPriority.high,
      provider: 'gemini',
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
