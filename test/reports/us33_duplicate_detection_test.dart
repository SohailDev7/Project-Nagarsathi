import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/constants/app_theme.dart';
import 'package:projectnagarsathi/model/civic_report.dart';
import 'package:projectnagarsathi/model/duplicate_report.dart';
import 'package:projectnagarsathi/model/issue_category.dart';
import 'package:projectnagarsathi/model/report_media.dart';
import 'package:projectnagarsathi/repo/report_service.dart';
import 'package:projectnagarsathi/view/report_issue_screen.dart';
import 'package:projectnagarsathi/widgets/ns_primary_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

const _pinLat = 27.71720;
const _pinLon = 85.32400;

SubmittedReport _report({
  required String id,
  double? latitude = _pinLat,
  double longitude = _pinLon,
  IssueCategory category = IssueCategory.pothole,
  String status = SubmittedReport.statusReported,
  String description = 'Deep pothole beside the school gate',
  List<String> likedBy = const [],
  int upvoteCount = 0,
}) => SubmittedReport(
  id: id,
  category: category,
  description: description,
  createdAt: DateTime(2026, 12, 1),
  latitude: latitude,
  longitude: longitude,
  status: status,
  likedBy: likedBy,
  upvoteCount: upvoteCount,
);

class _FakeReportService extends ReportService {
  _FakeReportService({this.matches = const [], this.uid});

  final List<NearbyReportMatch> matches;
  final String? uid;
  final liked = <(String, bool)>[];

  @override
  String? get currentUserId => uid;

  @override
  Future<List<NearbyReportMatch>> nearbyReports({
    required double latitude,
    required double longitude,
    required IssueCategory category,
    String description = '',
    int? ward,
    String? place,
    double radiusMeters = DuplicateReport.radiusMeters,
  }) async => matches;

  @override
  Future<void> setLiked(String reportId, {required bool liked}) async {
    this.liked.add((reportId, liked));
  }
}

Future<void> _pumpWizard(
  WidgetTester tester, {
  required ReportService service,
  bool pushRoute = false,
}) async {
  tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(
    tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
  );
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final screen = ReportIssueScreen(
    reportService: service,
    ward: 10,
    municipality: 'Kathmandu Metropolitan City',
  );

  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(brightness: Brightness.light),
      home: pushRoute
          ? Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => screen)),
                    child: const Text('open the wizard'),
                  ),
                ),
              ),
            )
          : screen,
    ),
  );
  await tester.pumpAndSettle();
  if (pushRoute) {
    await tester.tap(find.text('open the wizard'));
    await tester.pumpAndSettle();
  }
}

void _seedReviewDraft() {
  final draft = ReportDraft(
    category: IssueCategory.pothole,
    description: 'Deep pothole beside the school gate',
    media: [
      ReportMedia(
        kind: ReportMediaKind.photo,
        name: 'pothole.png',
        bytes: _pngBytes,
      ),
    ],
    quickTags: const [],
    ward: 10,
    municipality: 'Kathmandu Metropolitan City',
    latitude: _pinLat,
    longitude: _pinLon,
  ).copyWith(step: 3, priority: ReportPriority.medium);

  SharedPreferences.setMockInitialValues({
    ReportService.draftKey: jsonEncode(draft.toJson()),
  });
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('duplicate report finder', () {
    test('matches an open report within 100 m of the same category', () {
      final near = _report(id: 'near');
      final head = _report(
        id: 'same-spot',
        latitude: _pinLat + 0.0002, // about 22 m north
      );
      final far = _report(id: 'far', latitude: _pinLat + 0.0012); // about 133 m
      final otherCategory = _report(id: 'other', category: IssueCategory.waste);
      final withdrawn = _report(
        id: 'withdrawn',
        status: SubmittedReport.statusCancelled,
      );
      final resolved = _report(
        id: 'resolved',
        status: SubmittedReport.statusResolved,
      );
      final hidden = _report(id: 'hidden').copyWith(hidden: true);
      final noLocation = _report(id: 'no-location', latitude: null);

      final matches = findNearbyDuplicateReports(
        reports: [
          near,
          head,
          far,
          otherCategory,
          withdrawn,
          resolved,
          hidden,
          noLocation,
        ],
        latitude: _pinLat,
        longitude: _pinLon,
        category: IssueCategory.pothole,
      );

      expect(matches.map((m) => m.report.id), ['near', 'same-spot']);
      expect(matches.first.distanceMeters, lessThan(1));
      expect(matches.last.distanceMeters, closeTo(22, 1));
      expect(DuplicateReport.radiusMeters, 100);
    });

    test('either side of the 100 m line is respected', () {
      // 0.0008 degrees of latitude is about 89 m; 0.0010 is about 111 m.
      final inside = _report(id: 'inside', latitude: _pinLat + 0.0008);
      final outside = _report(id: 'outside', latitude: _pinLat + 0.0010);

      final matches = findNearbyDuplicateReports(
        reports: [inside, outside],
        latitude: _pinLat,
        longitude: _pinLon,
        category: IssueCategory.pothole,
      );

      expect(matches.map((m) => m.report.id), ['inside']);
    });

    test('AI-confirmed ids keep only the matching nearby reports', () {
      final near = NearbyReportMatch(
        report: _report(id: 'near'),
        distanceMeters: 5,
      );
      final other = NearbyReportMatch(
        report: _report(id: 'other'),
        distanceMeters: 15,
      );

      final kept = keepConfirmedDuplicates([near, other], {'near'});

      expect(kept.map((m) => m.report.id), ['near']);
      expect(keepConfirmedDuplicates([near], const {}), isEmpty);
    });

    test('distance between two points is in metres', () {
      expect(distanceMetersBetween(_pinLat, _pinLon, _pinLat, _pinLon), 0);
      final oneDegreeLat = distanceMetersBetween(0, 0, 1, 0);
      expect(oneDegreeLat, closeTo(111195, 200));
    });
  });

  testWidgets(
    'sending a duplicate shows the full-report popup and does not send',
    (tester) async {
      _seedReviewDraft();
      final service = _FakeReportService(
        uid: 'me',
        matches: [
          NearbyReportMatch(
            report: _report(
              id: 'near1',
              description: 'Big pothole in front of the school gate',
              likedBy: const ['a', 'b'],
            ),
            distanceMeters: 11.6,
          ),
        ],
      );

      await _pumpWizard(tester, service: service);

      // The review step itself no longer shows the duplicate detector.
      expect(find.byKey(const Key('report-duplicate-popup')), findsNothing);
      expect(find.text('Possible Duplicate Found'), findsNothing);

      await tester.tap(find.byKey(const Key('report-submit')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('report-duplicate-popup')), findsOneWidget);
      expect(find.text('Possible Duplicate Found'), findsOneWidget);
      expect(
        find.byKey(const Key('report-duplicate-card-near1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('report-duplicate-image-near1')),
        findsOneWidget,
      );
      final description = tester.widget<Text>(
        find.byKey(const Key('report-duplicate-description-near1')),
      );
      expect(description.data, 'Big pothole in front of the school gate');
      expect(description.maxLines, isNull);
      expect(find.textContaining('12 m away'), findsOneWidget);
      expect(find.text('2 likes'), findsOneWidget);
      expect(find.text('Upvote Existing Report'), findsOneWidget);
      expect(find.byKey(const Key('report-duplicate-dismiss')), findsOneWidget);
      // The duplicate was not filed.
      expect(find.text('Saved on this phone'), findsNothing);
    },
  );

  testWidgets('one tap upvote supports the existing report and closes', (
    tester,
  ) async {
    _seedReviewDraft();
    final service = _FakeReportService(
      uid: 'me',
      matches: [
        NearbyReportMatch(report: _report(id: 'near1'), distanceMeters: 5),
      ],
    );

    await _pumpWizard(tester, service: service, pushRoute: true);
    await tester.tap(find.byKey(const Key('report-submit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('report-duplicate-popup')), findsOneWidget);

    await tester.tap(find.byKey(const Key('report-duplicate-upvote-near1')));
    await tester.pumpAndSettle();

    // `liked: false` means "not liked yet", so setLiked adds the citizen.
    expect(service.liked, [('near1', false)]);
    expect(find.text('open the wizard'), findsOneWidget);
  });

  testWidgets('citizen can still submit the report as a separate issue', (
    tester,
  ) async {
    _seedReviewDraft();
    final service = _FakeReportService(
      matches: [
        NearbyReportMatch(report: _report(id: 'near1'), distanceMeters: 5),
      ],
    );

    await _pumpWizard(tester, service: service);
    await tester.tap(find.byKey(const Key('report-submit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('report-duplicate-popup')), findsOneWidget);

    await tester.tap(find.byKey(const Key('report-duplicate-dismiss')));
    await tester.pumpAndSettle();

    expect(find.text('Possible Duplicate Found'), findsNothing);
    final submit = tester.widget<NsPrimaryButton>(
      find.byKey(const Key('report-submit')),
    );
    expect(submit.onPressed, isNotNull);

    await tester.tap(find.byKey(const Key('report-submit')));
    await tester.pumpAndSettle();

    // No signed-in account in the test, so the report is queued, not dropped.
    expect(find.text('Saved on this phone'), findsOneWidget);
    expect(service.liked, isEmpty);
  });

  testWidgets('no popup shows when nothing nearby matches', (tester) async {
    _seedReviewDraft();
    await _pumpWizard(tester, service: _FakeReportService());

    expect(find.byKey(const Key('report-duplicate-popup')), findsNothing);
    expect(find.text('Possible Duplicate Found'), findsNothing);

    await tester.tap(find.byKey(const Key('report-submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('report-duplicate-popup')), findsNothing);
    expect(find.text('Saved on this phone'), findsOneWidget);
  });
}
