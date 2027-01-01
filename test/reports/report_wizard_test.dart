import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/model/civic_report.dart';
import 'package:projectnagarsathi/model/issue_category.dart';
import 'package:projectnagarsathi/model/report_media.dart';
import 'package:projectnagarsathi/view/report_issue_screen.dart';
import 'package:projectnagarsathi/repo/report_service.dart';
import 'package:projectnagarsathi/constants/app_theme.dart';
import 'package:projectnagarsathi/constants/image_compress.dart';
import 'package:projectnagarsathi/constants/tracking_code.dart';
import 'package:projectnagarsathi/widgets/ns_primary_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Smallest valid PNG, so `Image.memory` can decode a restored photo.
final _pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

ReportMedia _photo(String name) =>
    ReportMedia(kind: ReportMediaKind.photo, name: name, bytes: _pngBytes);

ReportMedia _video(String path) => ReportMedia(
  kind: ReportMediaKind.video,
  name: path.split('/').last,
  path: path,
);

Future<void> _pumpWizard(
  WidgetTester tester, {
  ReportService? service,
  Brightness brightness = Brightness.light,
  IssueCategory? initialCategory,
  double? latitude,
  double? longitude,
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
      theme: buildAppTheme(brightness: brightness),
      home: ReportIssueScreen(
        reportService: service,
        initialCategory: initialCategory,
        ward: 10,
        municipality: 'Kathmandu Metropolitan City',
        latitude: latitude,
        longitude: longitude,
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
    // A draft with the photo and description done opens on the category step.
    SharedPreferences.setMockInitialValues({
      ReportService.draftKey: jsonEncode(
        ReportDraft(
          description: 'Open manhole in front of the school gate',
          media: [_photo('a.png')],
          ward: 10,
        ).toJson(),
      ),
    });
    await _pumpWizard(tester);

    expect(find.text('What is the problem?'), findsOneWidget);
    expect(_continueEnabled(tester), isFalse);

    // A pick goes to the review, where the details are already met.
    await tester.tap(find.byKey(const Key('report-category-pothole')));
    await tester.pumpAndSettle();

    expect(find.text('Check before sending'), findsOneWidget);
    final submit = tester.widget<NsPrimaryButton>(
      find.byKey(const Key('report-submit')),
    );
    expect(submit.onPressed, isNotNull);
  });

  testWidgets('leaving a filled report keeps no draft', (tester) async {
    final service = ReportService();
    // A pinned spot lets the wizard leave the location step for the details.
    await _pumpWizard(
      tester,
      service: service,
      latitude: 27.7172,
      longitude: 85.3240,
    );

    await tester.tap(find.byKey(const Key('report-continue')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('report-description')),
      'Deep pothole outside the school gate',
    );
    await tester.pump(const Duration(milliseconds: 600));

    // Walking away from the wizard must not leave anything behind.
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    await tester.pumpAndSettle();

    expect(await service.loadDraft(), isNull);

    // A fresh wizard starts at the location step with nothing filled in.
    await _pumpWizard(tester);
    expect(find.byKey(const Key('report-location-map')), findsOneWidget);
    expect(_continueEnabled(tester), isFalse);
  });

  testWidgets('a draft left by an older build opens once', (tester) async {
    SharedPreferences.setMockInitialValues({
      ReportService.draftKey: jsonEncode(
        ReportDraft(
          category: IssueCategory.waste,
          description: 'Garbage has been piling up at the corner shop',
          media: [_photo('bin.png')],
          ward: 10,
          step: 1,
        ).toJson(),
      ),
    });

    await _pumpWizard(tester);

    expect(find.text('Check before sending'), findsOneWidget);
    expect(find.byKey(const Key('report-review-photo')), findsOneWidget);
    expect(find.text('Waste'), findsOneWidget);

    final submit = tester.widget<NsPrimaryButton>(
      find.byKey(const Key('report-submit')),
    );
    expect(submit.onPressed, isNotNull);
  });

  testWidgets('a draft with several photos and a video counts them all', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      ReportService.draftKey: jsonEncode(
        ReportDraft(
          category: IssueCategory.pothole,
          description: 'Two separate potholes beside the bus stop shelter',
          media: [_photo('a.png'), _photo('b.png'), _video('/tmp/clip.mp4')],
          ward: 10,
          step: 1,
        ).toJson(),
      ),
    });

    await _pumpWizard(tester);

    expect(find.byKey(const Key('report-review-photo')), findsOneWidget);
    expect(find.byKey(const Key('report-review-media')), findsOneWidget);
    expect(find.text('2/5 photos · 1 video'), findsOneWidget);
  });

  testWidgets('the details step shows a tile per attachment', (tester) async {
    SharedPreferences.setMockInitialValues({
      ReportService.draftKey: jsonEncode(
        ReportDraft(
          category: IssueCategory.water,
          description: 'Pipe leaking beside the ward office tap',
          media: [_photo('a.png'), _photo('b.png'), _video('/tmp/clip.mp4')],
          ward: 10,
          step: 1,
        ).toJson(),
      ),
    });

    await _pumpWizard(tester, initialCategory: null, service: ReportService());
    // The draft resumes on review; step back past location to the attachments.
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('report-media-0')), findsOneWidget);
    expect(find.byKey(const Key('report-media-1')), findsOneWidget);
    expect(find.byKey(const Key('report-media-2')), findsOneWidget);
    expect(find.byKey(const Key('report-video-2')), findsOneWidget);
    expect(find.byKey(const Key('report-photo')), findsOneWidget);
  });

  testWidgets('removing an attachment keeps the rest', (tester) async {
    SharedPreferences.setMockInitialValues({
      ReportService.draftKey: jsonEncode(
        ReportDraft(
          category: IssueCategory.water,
          description: 'Pipe leaking beside the ward office tap',
          media: [_photo('a.png'), _photo('b.png')],
          ward: 10,
        ).toJson(),
      ),
    });

    await _pumpWizard(tester);
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('report-media-remove-0')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('report-media-1')), findsNothing);
    expect(find.byKey(const Key('report-media-0')), findsOneWidget);
  });

  testWidgets('an offline submission is kept on the device', (tester) async {
    // A filing that was interrupted just before sending: category, photos and
    // description are all in place, so the wizard reopens on the review step.
    SharedPreferences.setMockInitialValues({
      ReportService.draftKey: jsonEncode(
        ReportDraft(
          category: IssueCategory.sewer,
          description: 'Drain is blocked and spilling onto the lane',
          media: [_photo('a.png'), _photo('b.png'), _video('/tmp/clip.mp4')],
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
    final entry = queue.first as Map;
    // Reports are routed by desk, so the queued entry carries the desk key.
    expect(entry['category'], 'drainage');
    expect(entry['photos'], hasLength(2));
    expect(entry['videoPath'], '/tmp/clip.mp4');
    expect(await service.loadDraft(), isNull);
  });

  testWidgets('the review lists every section with an edit shortcut', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      ReportService.draftKey: jsonEncode(
        ReportDraft(
          category: IssueCategory.streetlight,
          description: 'Street light outside the ward office stays off',
          media: [_photo('a.png')],
          ward: 10,
          municipality: 'Kathmandu Metropolitan City',
          locationLabel: 'Near the school gate',
        ).toJson(),
      ),
    });

    await _pumpWizard(tester);

    expect(find.byKey(const Key('report-review-category')), findsOneWidget);
    expect(find.byKey(const Key('report-review-location')), findsOneWidget);
    expect(find.byKey(const Key('report-review-address')), findsOneWidget);
    expect(find.byKey(const Key('report-review-description')), findsOneWidget);
    expect(find.byKey(const Key('report-review-privacy')), findsOneWidget);
    expect(find.text('Near the school gate'), findsOneWidget);

    await tester.tap(find.byKey(const Key('report-edit-category')));
    await tester.pumpAndSettle();

    expect(find.text('What is the problem?'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('the review renders in ${brightness.name} mode', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        ReportService.draftKey: jsonEncode(
          ReportDraft(
            category: IssueCategory.sewer,
            description: 'Drain is blocked and spilling onto the lane',
            media: [_photo('a.png'), _photo('b.png'), _video('/tmp/clip.mp4')],
            ward: 10,
            municipality: 'Kathmandu Metropolitan City',
            locationLabel: 'Behind the ward office',
          ).toJson(),
        ),
      });

      await _pumpWizard(tester, brightness: brightness);

      expect(find.byKey(const Key('report-review-privacy')), findsOneWidget);
      expect(find.byKey(const Key('report-edit-location')), findsOneWidget);
      expect(
        find.byKey(const Key('report-review-description')),
        findsOneWidget,
      );
      // Overflow or a failed colour lookup would surface as an exception.
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the location step is a map with one landmark search', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      ReportService.draftKey: jsonEncode(
        ReportDraft(
          category: IssueCategory.streetlight,
          description: 'Street light outside the ward office stays off',
          media: [_photo('a.png')],
          ward: 10,
        ).toJson(),
      ),
    });

    await _pumpWizard(tester);
    await tester.tap(find.byKey(const Key('report-edit-location')));
    await tester.pumpAndSettle();

    // The ward and municipality boxes are gone; one search bar holds the map.
    expect(find.byKey(const Key('report-location-search')), findsOneWidget);
    expect(find.byKey(const Key('report-ward')), findsNothing);
    expect(find.byKey(const Key('report-municipality')), findsNothing);

    expect(find.text('Back to review'), findsOneWidget);
    await tester.tap(find.byKey(const Key('report-continue')));
    await tester.pumpAndSettle();

    expect(find.text('Ward 10'), findsOneWidget);
  });

  testWidgets('the success screen shows the tracking id and privacy note', (
    tester,
  ) async {
    // A filing that is ready to send: the wizard reopens on the review step.
    SharedPreferences.setMockInitialValues({
      ReportService.draftKey: jsonEncode(
        ReportDraft(
          category: IssueCategory.waste,
          description: 'Overflowing bin outside the tea shop on the corner',
          media: [_photo('bin.png')],
          ward: 10,
          step: 3,
        ).toJson(),
      ),
    });
    final service = ReportService();
    await _pumpWizard(tester, service: service);

    await tester.tap(find.byKey(const Key('report-submit')));
    await tester.pumpAndSettle();

    final tracking = tester.widget<SelectableText>(
      find.byKey(const Key('report-tracking-id')),
    );
    expect(tracking.data, matches(RegExp(r'^NS-[0-9A-Z]{6}$')));
    expect(find.byKey(const Key('report-success-privacy')), findsOneWidget);
  });

  test('a tracking code is stable, short and free of look-alike letters', () {
    final code = ReportTrackingCode.fromId('rep_1795869339123_42');

    expect(code, matches(RegExp(r'^NS-[0-9A-HJKMNP-TV-Z]{6}$')));
    expect(ReportTrackingCode.fromId('rep_1795869339123_42'), code);
    expect(ReportTrackingCode.fromId('rep_1795869339124_43'), isNot(code));
  });

  test('the draft round-trips every attachment through the device', () async {
    SharedPreferences.setMockInitialValues({});
    final service = ReportService();
    final photo = Uint8List.fromList([1, 2, 3, 4]);

    await service.saveDraft(
      ReportDraft(
        category: IssueCategory.water,
        description: 'Pipe leaking beside the ward office tap',
        media: [
          ReportMedia(
            kind: ReportMediaKind.photo,
            name: 'first.png',
            bytes: photo,
          ),
          ReportMedia(
            kind: ReportMediaKind.photo,
            name: 'second.png',
            bytes: photo,
          ),
          _video('/tmp/clip.mp4'),
        ],
        ward: 12,
        municipality: 'Lalitpur',
        step: 1,
      ),
    );

    final restored = await service.loadDraft();
    expect(restored, isNotNull);
    expect(restored!.category, IssueCategory.water);
    expect(restored.description, 'Pipe leaking beside the ward office tap');
    expect(restored.photoCount, 2);
    expect(restored.videoCount, 1);
    expect(restored.photos.first.bytes, photo);
    expect(restored.firstVideo!.path, '/tmp/clip.mp4');
    expect(restored.ward, 12);
    expect(restored.municipality, 'Lalitpur');
    expect(restored.resumeStep, 3);

    await service.clearDraft();
    expect(await service.loadDraft(), isNull);
  });

  test('a draft saved with a single photo still opens', () {
    final draft = ReportDraft.tryFromJson({
      'category': 'waste',
      'description': 'Overflowing bin outside the tea shop on the corner',
      'photo': base64Encode(_pngBytes),
      'photoName': 'bin.png',
      'step': 1,
    });

    expect(draft, isNotNull);
    expect(draft!.photoCount, 1);
    expect(draft.videoCount, 0);
    expect(draft.photos.single.name, 'bin.png');
  });

  test('the media policy caps photos and the single video', () {
    final photos = [
      for (var i = 0; i < ReportMediaPolicy.maxPhotos; i++) _photo('p$i.png'),
    ];
    expect(ReportMediaPolicy.canAddPhoto(photos), isFalse);
    expect(ReportMediaPolicy.canAddVideo(photos), isTrue);

    final withVideo = [...photos, _video('/tmp/clip.mp4')];
    expect(ReportMediaPolicy.canAddVideo(withVideo), isFalse);

    expect(
      ReportMediaPolicy.videoFits(ReportMediaPolicy.maxVideoBytes),
      isTrue,
    );
    expect(
      ReportMediaPolicy.videoFits(ReportMediaPolicy.maxVideoBytes + 1),
      isFalse,
    );
  });

  testWidgets('cancelling the form closes it and clears what was entered', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      ReportService.draftKey: jsonEncode(
        ReportDraft(
          category: IssueCategory.waste,
          description: 'Overflowing bin outside the tea shop on the corner',
          media: [_photo('bin.png')],
          ward: 10,
          step: 1,
        ).toJson(),
      ),
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final service = ReportService();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(brightness: Brightness.light),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ReportIssueScreen(
                      reportService: service,
                      ward: 10,
                      municipality: 'Kathmandu Metropolitan City',
                    ),
                  ),
                ),
                child: const Text('open the wizard'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open the wizard'));
    await tester.pumpAndSettle();

    expect(
      find.text('Overflowing bin outside the tea shop on the corner'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('report-cancel')));
    await tester.pumpAndSettle();
    expect(find.text('Discard this report?'), findsOneWidget);

    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();

    expect(find.text('open the wizard'), findsOneWidget);
    expect(await service.loadDraft(), isNull);

    // Reopening starts at the empty location step, not the cancelled form.
    await tester.tap(find.text('open the wizard'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('report-location-map')), findsOneWidget);
    expect(_continueEnabled(tester), isFalse);
  });

  test('a small photo is never inflated by compression', () {
    expect(compressReportImage(_pngBytes), _pngBytes);
  });
}
