import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/model/civic_report.dart';
import 'package:projectnagarsathi/model/issue_category.dart';
import 'package:projectnagarsathi/model/report_progress.dart';
import 'package:projectnagarsathi/repo/cloudinary_service.dart';
import 'package:projectnagarsathi/repo/location_service.dart';
import 'package:projectnagarsathi/repo/report_timeline_service.dart';
import 'package:projectnagarsathi/repo/ward_triage_service.dart';
import 'package:projectnagarsathi/view/ward_case_detail_screen.dart';
import 'package:projectnagarsathi/viewmodel/ward_triage_view_model.dart';

class _FakeLocationService extends LocationService {
  const _FakeLocationService();

  @override
  Future<List<String>> nearbyLandmarks(
    double latitude,
    double longitude, {
    int limit = 3,
  }) async => const [];
}

class _FakeWardTriageService extends WardTriageService {
  final List<({String reportId, String status})> updates = [];
  final List<({String reportId, String note, int photos})> resolutions = [];
  final List<({String reportId, String body, bool internal})> notes = [];
  List<ReportProgressNote> internalNotes = const [];
  final List<String> accepts = [];

  @override
  Future<void> acceptReport({required String reportId}) async {
    accepts.add(reportId);
  }

  @override
  Future<void> updateReportStatus({
    required String reportId,
    required String status,
  }) async {
    updates.add((reportId: reportId, status: status));
  }

  @override
  Future<List<String>> resolveReport({
    required String reportId,
    required String note,
    required List<Uint8List> photos,
    CloudinaryService? cloudinary,
  }) async {
    final text = note.trim();
    if (text.length < kMinProgressNoteLength || photos.isEmpty) {
      throw ArgumentError.value(
        note,
        'note',
        'Add a resolution note and at least one proof photo.',
      );
    }
    resolutions.add((reportId: reportId, note: text, photos: photos.length));
    return ['https://example.com/proof.jpg'];
  }

  @override
  Future<void> postProgressNote({
    required String reportId,
    required String body,
  }) async {
    notes.add((reportId: reportId, body: body, internal: false));
  }

  @override
  Future<void> postInternalNote({
    required String reportId,
    required String body,
  }) async {
    notes.add((reportId: reportId, body: body, internal: true));
  }

  @override
  Future<List<ReportProgressNote>> loadInternalNotes(String reportId) async =>
      internalNotes;
}

SubmittedReport _report({
  String status = SubmittedReport.statusAccepted,
  List<ReportProgressNote> notes = const [],
}) {
  return SubmittedReport(
    id: 'r-us32',
    category: IssueCategory.fromStoredKey('pothole'),
    description: 'Deep pothole outside the school gate.',
    createdAt: DateTime.utc(2026, 12, 1, 9, 30),
    ward: 12,
    municipality: 'kmc',
    status: status,
    priority: ReportPriority.high,
    progressNotes: notes,
  );
}

WardTriageViewModel _viewModel(
  SubmittedReport report, {
  WardTriageService? service,
}) {
  final viewModel = WardTriageViewModel(
    service: service,
    onNewReportChime: () {},
  );
  viewModel.bindToWard(12);
  viewModel.ingestReports([report]);
  return viewModel;
}

Future<void> _pumpCase(
  WidgetTester tester,
  SubmittedReport report,
  WardTriageViewModel viewModel,
  WardTriageService service,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: WardCaseDetailScreen(
        report: report,
        viewModel: viewModel,
        locationService: const _FakeLocationService(),
        triageService: service,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  group('Ward work and resolve', () {
    test('starting work moves the report to in progress', () async {
      final fake = _FakeWardTriageService();
      final viewModel = _viewModel(
        _report(status: SubmittedReport.statusAccepted),
        service: fake,
      );
      addTearDown(viewModel.dispose);

      final ok = await viewModel.updateReportStatus(
        'r-us32',
        SubmittedReport.statusInProgress,
      );

      expect(ok, isTrue);
      expect(fake.updates, [
        (reportId: 'r-us32', status: SubmittedReport.statusInProgress),
      ]);
      final updated = viewModel.filteredReports.single;
      expect(updated.status, SubmittedReport.statusInProgress);
      expect(updated.isInProgress, isTrue);
    });

    test('resolving stores the note and proof photos', () async {
      final fake = _FakeWardTriageService();
      final viewModel = _viewModel(
        _report(status: SubmittedReport.statusInProgress),
        service: fake,
      );
      addTearDown(viewModel.dispose);

      final ok = await viewModel.resolveReport(
        reportId: 'r-us32',
        photos: [
          Uint8List.fromList([1, 2, 3]),
        ],
        note: 'The road is fixed.',
      );

      expect(ok, isTrue);
      expect(fake.resolutions, [
        (reportId: 'r-us32', note: 'The road is fixed.', photos: 1),
      ]);
      final updated = viewModel.filteredReports.single;
      expect(updated.status, SubmittedReport.statusResolved);
      expect(updated.isResolved, isTrue);
      expect(updated.resolutionNote, 'The road is fixed.');
      expect(updated.resolutionPhotos, ['https://example.com/proof.jpg']);
      expect(updated.resolvedAt, isNotNull);
    });

    test('resolving without a valid note or photo reports the error', () async {
      final fake = _FakeWardTriageService();
      final viewModel = _viewModel(
        _report(status: SubmittedReport.statusInProgress),
        service: fake,
      );
      addTearDown(viewModel.dispose);

      final ok = await viewModel.resolveReport(
        reportId: 'r-us32',
        photos: const [],
        note: 'no',
      );

      expect(ok, isFalse);
      expect(viewModel.actionError, isNotNull);
      expect(fake.resolutions, isEmpty);
    });

    test('public and internal notes go to different places', () async {
      final fake = _FakeWardTriageService();
      final viewModel = _viewModel(_report(), service: fake);
      addTearDown(viewModel.dispose);

      await viewModel.postProgressNote('r-us32', 'Asphalt is on the way.');
      await viewModel.postInternalNote('r-us32', 'Crew has one spare barrel.');

      expect(fake.notes, [
        (reportId: 'r-us32', body: 'Asphalt is on the way.', internal: false),
        (reportId: 'r-us32', body: 'Crew has one spare barrel.', internal: true),
      ]);
      // The citizen-facing model only gains the public note.
      final notes = viewModel.filteredReports.single.progressNotes;
      expect(notes.map((note) => note.body), ['Asphalt is on the way.']);
    });
  });

  group('Case detail actions', () {
    testWidgets('accepted report offers Start work and posts a public update', (
      tester,
    ) async {
      final fake = _FakeWardTriageService();
      final report = _report(status: SubmittedReport.statusAccepted);
      final viewModel = _viewModel(report, service: fake);
      addTearDown(viewModel.dispose);

      await _pumpCase(tester, report, viewModel, fake);

      expect(find.byKey(const Key('triage-start-btn')), findsOneWidget);
      expect(find.byKey(const Key('triage-resolve-btn')), findsNothing);

      await tester.ensureVisible(find.byKey(const Key('triage-start-btn')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('triage-start-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(fake.updates, [
        (reportId: 'r-us32', status: SubmittedReport.statusInProgress),
      ]);

      await tester.tap(find.byKey(const Key('case-tab-team')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('case-proof-empty')), findsOneWidget);

      await tester.tap(find.byKey(const Key('case-tab-notices')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('case-updates-card')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('case-note-field')));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('case-note-field')),
        'Asphalt is on the way.',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('case-note-post')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(fake.notes, [
        (reportId: 'r-us32', body: 'Asphalt is on the way.', internal: false),
      ]);
    });

    testWidgets('internal notes tab only shows staff notes', (tester) async {
      final fake = _FakeWardTriageService()
        ..internalNotes = [
          ReportProgressNote(
            id: 'n1',
            body: 'Crew has one spare barrel.',
            createdAt: DateTime.utc(2026, 12, 2, 8),
            author: 'Ward officer',
          ),
        ];
      final report = _report(status: SubmittedReport.statusAccepted);
      final viewModel = _viewModel(report, service: fake);
      addTearDown(viewModel.dispose);

      await _pumpCase(tester, report, viewModel, fake);

      await tester.tap(find.byKey(const Key('case-tab-notices')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('case-updates-card')),
        findsOneWidget,
      );

      await tester.ensureVisible(
        find.byKey(const Key('case-updates-tab-internal')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('case-updates-tab-internal')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Crew has one spare barrel.'), findsOneWidget);
    });

    testWidgets(
      'in progress report offers Mark as resolved and opens the proof sheet',
      (tester) async {
        final fake = _FakeWardTriageService();
        final report = _report(status: SubmittedReport.statusInProgress);
        final viewModel = _viewModel(report, service: fake);
        addTearDown(viewModel.dispose);

        await _pumpCase(tester, report, viewModel, fake);

        expect(find.byKey(const Key('triage-resolve-btn')), findsOneWidget);
        await tester.ensureVisible(find.byKey(const Key('triage-resolve-btn')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('triage-resolve-btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.text('Mark report resolved'), findsOneWidget);
        expect(find.byKey(const Key('resolve-note')), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(find.byKey(const Key('resolve-confirm')))
              .onPressed,
          isNull,
        );
        expect(fake.resolutions, isEmpty);
        expect(fake.updates, isEmpty);
      },
    );

    testWidgets('the case stays open after an officer action', (tester) async {
      final fake = _FakeWardTriageService();
      final report = _report(status: SubmittedReport.statusReported);
      final viewModel = _viewModel(report, service: fake);
      addTearDown(viewModel.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => WardCaseDetailScreen(
                      report: report,
                      viewModel: viewModel,
                      locationService: const _FakeLocationService(),
                      triageService: fake,
                    ),
                  ),
                ),
                child: const Text('open case'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open case'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      await tester.ensureVisible(find.byKey(const Key('triage-approve-btn')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('triage-approve-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(fake.updates, [
        (reportId: 'r-us32', status: SubmittedReport.statusUnderReview),
      ]);
      expect(find.text('Case detail'), findsOneWidget);
      expect(find.text('open case'), findsNothing);
      expect(find.text('Under review'), findsWidgets);
    });
  });

  group('US-32 citizen timeline', () {
    test('public progress notes are read from the report document', () {
      final timeline = ReportTimelineService.timelineFromDocuments(
        reportId: 'r1',
        report: {
          'description': 'Deep pothole',
          'status': 'in_progress',
          'progressNotes': [
            {
              'id': 'n1',
              'body': 'Asphalt is on the way.',
              'createdAt': '2026-12-02T08:00:00.000Z',
              'author': 'Ward officer',
            },
          ],
        },
      );

      expect(timeline, isNotNull);
      expect(timeline!.currentPhase.key, 'in_progress');
      expect(timeline.hasProgressNotes, isTrue);
      expect(timeline.progressNotes.single.body, 'Asphalt is on the way.');
    });

    test('maintenance teams put the owning desk first', () {
      final teams = MaintenanceTeam.forCategory(
        IssueCategory.fromStoredKey('waste'),
      );
      expect(teams.first.key, 'sanitation');
      expect(teams.length, MaintenanceTeam.values.length);
    });
  });
}
