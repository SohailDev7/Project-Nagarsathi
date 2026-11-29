import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/models/civic_report.dart';
import 'package:projectnagarsathi/screens/report_issue_screen.dart';
import 'package:projectnagarsathi/services/report_service.dart';
import 'package:projectnagarsathi/theme/app_theme.dart';
import 'package:projectnagarsathi/widgets/ns_primary_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Smallest valid PNG, so `Image.memory` can decode a restored photo.
final _pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

Future<void> _pumpWizard(
  WidgetTester tester, {
  ReportService? service,
  ReportCategory? initialCategory,
}) async {
  tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(
    tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
  );
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      home: ReportIssueScreen(
        reportService: service,
        initialCategory: initialCategory,
        ward: 10,
        municipality: 'Kathmandu Metropolitan City',
      ),
    ),
  );
  await tester.pumpAndSettle();
}

bool _continueEnabled(WidgetTester tester) {
  final button = tester.widget<NsPrimaryButton>(
    find.byKey(const Key('report-continue')),
  );
  return button.onPressed != null;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('category step gates the continue button', (tester) async {
    await _pumpWizard(tester);

    expect(find.text('What is the problem?'), findsOneWidget);
    expect(_continueEnabled(tester), isFalse);

    await tester.tap(find.byKey(const Key('report-category-pothole')));
    await tester.pumpAndSettle();

    expect(find.text('What is wrong?'), findsOneWidget);
    expect(_continueEnabled(tester), isFalse);

    // A description alone is not enough: the photo is still missing.
    await tester.enterText(
      find.byKey(const Key('report-description')),
      'Open manhole in front of the school gate',
    );
    await tester.pump();
    expect(_continueEnabled(tester), isFalse);
  });

  testWidgets('a saved draft resumes at the review step', (tester) async {
    SharedPreferences.setMockInitialValues({
      ReportService.draftKey: jsonEncode(
        ReportDraft(
          category: ReportCategory.waste,
          description: 'Garbage has been piling up at the corner shop',
          photoBytes: _pngBytes,
          ward: 10,
          step: 1,
        ).toJson(),
      ),
    });

    await _pumpWizard(tester);

    expect(find.text('Draft restored'), findsOneWidget);
    expect(find.text('Check before sending'), findsOneWidget);
    expect(find.byKey(const Key('report-review-photo')), findsOneWidget);
    expect(find.text('Waste'), findsOneWidget);

    final submit = tester.widget<NsPrimaryButton>(
      find.byKey(const Key('report-submit')),
    );
    expect(submit.onPressed, isNotNull);
  });

  testWidgets('an offline submission is kept on the device', (tester) async {
    // A filing that was interrupted just before sending: category, photo and
    // description are all in place, so the wizard reopens on the review step.
    SharedPreferences.setMockInitialValues({
      ReportService.draftKey: jsonEncode(
        ReportDraft(
          category: ReportCategory.sewer,
          description: 'Drain is blocked and spilling onto the lane',
          photoBytes: _pngBytes,
          ward: 10,
          step: 2,
        ).toJson(),
      ),
    });
    final service = ReportService();
    await _pumpWizard(tester, service: service);

    await tester.tap(find.byKey(const Key('report-submit')));
    await tester.pumpAndSettle();

    // No Firebase account in the test, so the report is queued rather than lost.
    expect(find.text('Saved on this phone'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    final queue = jsonDecode(prefs.getString(ReportService.queueKey)!) as List;
    expect(queue, hasLength(1));
    expect((queue.first as Map)['category'], 'sewer');
    expect(await service.loadDraft(), isNull);
  });

  test('the draft round-trips through the device', () async {
    SharedPreferences.setMockInitialValues({});
    final service = ReportService();
    final photo = Uint8List.fromList([1, 2, 3, 4]);

    await service.saveDraft(
      ReportDraft(
        category: ReportCategory.water,
        description: 'Pipe leaking beside the ward office tap',
        photoBytes: photo,
        ward: 12,
        municipality: 'Lalitpur',
        step: 1,
      ),
    );

    final restored = await service.loadDraft();
    expect(restored, isNotNull);
    expect(restored!.category, ReportCategory.water);
    expect(restored.description, 'Pipe leaking beside the ward office tap');
    expect(restored.photoBytes, photo);
    expect(restored.ward, 12);
    expect(restored.municipality, 'Lalitpur');
    expect(restored.resumeStep, 2);

    await service.clearDraft();
    expect(await service.loadDraft(), isNull);
  });
}
