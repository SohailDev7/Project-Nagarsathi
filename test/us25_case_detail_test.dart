import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/viewmodel/ward_triage_view_model.dart';
import 'package:projectnagarsathi/model/civic_report.dart';
import 'package:projectnagarsathi/model/issue_category.dart';
import 'package:projectnagarsathi/view/ward_case_detail_screen.dart';
import 'package:projectnagarsathi/repo/location_service.dart';

class _FakeLocationService extends LocationService {
  const _FakeLocationService(this.landmarks);

  final List<String> landmarks;

  @override
  Future<List<String>> nearbyLandmarks(
    double latitude,
    double longitude, {
    int limit = 3,
  }) async => landmarks.take(limit).toList();
}

SubmittedReport _report({bool withMedia = true, bool anonymous = false}) {
  return SubmittedReport(
    id: 'r-us25',
    category: IssueCategory.fromStoredKey('pothole'),
    description: 'Deep pothole outside the school gate.',
    createdAt: DateTime.utc(2026, 12, 1, 9, 30),
    photoUrls: withMedia
        ? const ['https://example.com/one.jpg', 'https://example.com/two.jpg']
        : const [],
    videoUrl: withMedia ? 'https://example.com/clip.mp4' : null,
    voiceNoteUrl: withMedia ? 'https://example.com/note.m4a' : null,
    voiceNoteDurationMs: withMedia ? 8400 : null,
    voiceNoteWaveform: withMedia ? const [0.2, 0.6, 0.9, 0.4] : const [],
    ward: 12,
    municipality: 'kmc',
    latitude: 27.7172,
    longitude: 85.3240,
    locationLabel: 'Teku, Kathmandu',
    status: SubmittedReport.statusReported,
    priority: ReportPriority.high,
    upvoteCount: 7,
    authorName: anonymous ? null : 'Sita Sharma',
    contactPhone: anonymous ? null : '+9779800000000',
    contactEmail: anonymous ? null : 'sita@example.com',
    isAnonymous: anonymous,
  );
}

WardTriageViewModel _viewModel(SubmittedReport report) {
  final viewModel = WardTriageViewModel(onNewReportChime: () {});
  viewModel.bindToWard(12);
  viewModel.ingestReports([report]);
  return viewModel;
}

Future<void> _pumpScreen(
  WidgetTester tester,
  SubmittedReport report,
  WardTriageViewModel viewModel,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: WardCaseDetailScreen(
        report: report,
        viewModel: viewModel,
        locationService: const _FakeLocationService([
          'Teku Hospital',
          'Pachali Bhairab',
          'Tripureshwor',
        ]),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('shows every attachment, the map pin and contact details', (
    tester,
  ) async {
    final report = _report();
    final viewModel = _viewModel(report);
    addTearDown(viewModel.dispose);

    await _pumpScreen(tester, report, viewModel);

    // Suggested category and urgency.
    expect(find.byKey(const Key('case-category')), findsOneWidget);
    expect(find.text('High'), findsOneWidget);

    // Photos and voice note sit on the default Overview view.
    expect(find.byKey(const Key('case-photo-gallery')), findsOneWidget);
    expect(find.byKey(const Key('case-photo-0')), findsOneWidget);
    expect(find.byKey(const Key('case-photo-1')), findsOneWidget);
    expect(find.byKey(const Key('case-voice-note')), findsOneWidget);

    // Pinpoint map, coordinates and the nearest landmark.
    expect(find.byKey(const Key('case-map')), findsOneWidget);
    expect(find.byKey(const Key('case-coordinates')), findsOneWidget);
    expect(
      find.text('Teku Hospital · Pachali Bhairab · Tripureshwor'),
      findsOneWidget,
    );

    // Citizen contact details are readable when they shared them.
    expect(find.byKey(const Key('case-citizen-contact')), findsOneWidget);
    expect(find.byKey(const Key('case-citizen-anonymous')), findsNothing);
    expect(find.text('+9779800000000'), findsOneWidget);

    // Official comments feature is removed.
    expect(find.byKey(const Key('case-comment-field')), findsNothing);
    expect(find.text('Official comments'), findsNothing);

    // SLA extension & triage action stay reachable immediately without scrolling.
    expect(find.byKey(const Key('case-extend-sla-btn')), findsOneWidget);
    expect(find.byKey(const Key('triage-approve-btn')), findsOneWidget);

    // Segmented controls switch to Notices and Team cleanly.
    await tester.tap(find.byKey(const Key('case-tab-notices')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('case-updates-card')), findsOneWidget);

    await tester.tap(find.byKey(const Key('case-tab-team')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('case-assignment-card')), findsOneWidget);
  });

  testWidgets('shows anonymous status instead of contact details', (
    tester,
  ) async {
    final report = _report(anonymous: true);
    final viewModel = _viewModel(report);
    addTearDown(viewModel.dispose);

    await _pumpScreen(tester, report, viewModel);

    expect(find.byKey(const Key('case-citizen-anonymous')), findsOneWidget);
    expect(find.byKey(const Key('case-citizen-contact')), findsNothing);
    expect(find.text('+9779800000000'), findsNothing);
  });

  testWidgets('explains a report without a map pin', (tester) async {
    final report = SubmittedReport(
      id: 'r-no-pin',
      category: IssueCategory.fromStoredKey('waste'),
      description: 'Waste pile near the junction.',
      createdAt: DateTime.utc(2026, 12, 2, 8),
      ward: 12,
    );
    final viewModel = _viewModel(report);
    addTearDown(viewModel.dispose);

    await _pumpScreen(tester, report, viewModel);

    expect(find.byKey(const Key('case-map')), findsNothing);
    expect(find.byKey(const Key('case-no-pin')), findsOneWidget);
  });
}
