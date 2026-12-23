import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/model/civic_report.dart';
import 'package:projectnagarsathi/model/field_worker.dart';
import 'package:projectnagarsathi/model/issue_category.dart';
import 'package:projectnagarsathi/model/report_progress.dart';
import 'package:projectnagarsathi/repo/field_worker_service.dart';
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

class _FakeWorkerService extends FieldWorkerService {
  const _FakeWorkerService(this.workers);

  final Map<String, FieldWorker> workers;

  @override
  Future<FieldWorker?> findActiveByWorkerId(String workerId) async =>
      workers[FieldWorker.normalizeId(workerId)];
}

class _FakeWardTriageService extends WardTriageService {
  final List<({String reportId, String status})> updates = [];
  final List<({String reportId, String team, String workerId, String note})>
  assignments = [];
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
  Future<FieldWorker> assignToField({
    required String reportId,
    required MaintenanceTeam team,
    required String workerId,
    String? note,
  }) async {
    assignments.add((
      reportId: reportId,
      team: team.key,
      workerId: workerId,
      note: note ?? '',
    ));
    return FieldWorker(
      uid: 'worker-1',
      workerId: FieldWorker.normalizeId(workerId),
      fullName: 'Ram Bahadur',
      email: 'ram@nagarsathi.com',
    );
  }

  @override
  Future<void> startWork({required String reportId, String? note}) async {
    updates.add((reportId: reportId, status: SubmittedReport.statusInProgress));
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

class _ThrowingAssignService extends _FakeWardTriageService {
  _ThrowingAssignService(this.error);

  final WardTriageException error;

  @override
  Future<FieldWorker> assignToField({
    required String reportId,
    required MaintenanceTeam team,
    required String workerId,
    String? note,
  }) async {
    throw error;
  }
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

void main() {
  group('US-32 field assignment', () {
    test('assigning a team and worker ID moves the report to assigned', () async {
      final fake = _FakeWardTriageService();
      final viewModel = _viewModel(_report(), service: fake);
      addTearDown(viewModel.dispose);

      final ok = await viewModel.assignToField(
        reportId: 'r-us32',
        team: MaintenanceTeam.roads,
        workerId: '102345',
        note: 'Roads crew starts tomorrow morning.',
      );

      expect(ok, isTrue);
      expect(fake.assignments, [
        (
          reportId: 'r-us32',
          team: 'roads',
          workerId: '102345',
          note: 'Roads crew starts tomorrow morning.',
        ),
      ]);
      final updated = viewModel.filteredReports.single;
      expect(updated.status, SubmittedReport.statusAssigned);
      expect(updated.assignedTeam, 'roads');
      expect(updated.assignedWorkerId, '102345');
      expect(updated.assignedStaff, 'Ram Bahadur');
      expect(updated.fieldAssignmentLabel, contains('Ram Bahadur'));
      expect(updated.fieldAssignmentLabel, contains('102345'));
      expect(updated.progressNotes.single.body, contains('Roads crew'));
    });

    test('assignToField shows the real worker error message', () async {
      final viewModel = _viewModel(
        _report(),
        service: _ThrowingAssignService(
          const WardTriageException(
            'This report cannot move to that status from here.',
            code: 'invalid_transition',
          ),
        ),
      );
      addTearDown(viewModel.dispose);

      final ok = await viewModel.assignToField(
        reportId: 'r-us32',
        team: MaintenanceTeam.roads,
        workerId: '102345',
      );

      expect(ok, isFalse);
      expect(
        viewModel.actionError,
        'This report cannot move to that status from here.',
      );
    });

    test('assignment is allowed only in eligible statuses', () {
      expect(canAssignFieldWorker(_report(status: SubmittedReport.statusReported)), isFalse);
      expect(canAssignFieldWorker(_report(status: SubmittedReport.statusRejected)), isFalse);
      expect(canAssignFieldWorker(_report(status: SubmittedReport.statusCancelled)), isFalse);
      for (final status in const [
        SubmittedReport.statusUnderReview,
        SubmittedReport.statusAccepted,
        SubmittedReport.statusAssigned,
        SubmittedReport.statusInProgress,
        SubmittedReport.statusResolved,
      ]) {
        expect(canAssignFieldWorker(_report(status: status)), isTrue);
      }
    });

    test('field worker is not tied to a ward', () {
      const worker = FieldWorker(
        uid: 'worker-1',
        workerId: '102345',
        fullName: 'Ram Bahadur',
        email: 'ram@nagarsathi.com',
      );
      final stored = worker.toFirestore();
      expect(stored.containsKey('assignedWard'), isFalse);
      expect(stored.containsKey('emailVerified'), isFalse);
      final loaded = FieldWorker.fromFirestore(stored, id: 'worker-1');
      expect(loaded.workerId, '102345');
      expect(loaded.fullName, 'Ram Bahadur');
    });

    test('worker IDs are normalized and validated', () {
      expect(FieldWorker.normalizeId(' 102345 '), '102345');
      expect(FieldWorker.idError('102345'), isNull);
      expect(FieldWorker.idError(''), isNotNull);
      expect(FieldWorker.idError('12345'), isNotNull);
      expect(FieldWorker.idError('1234567'), isNotNull);
      expect(FieldWorker.idError('10234a'), isNotNull);
      expect(FieldWorker.idError('KMC-W01'), isNotNull);
    });

    test('starting the work moves the report to in progress', () async {
      final fake = _FakeWardTriageService();
      final viewModel = _viewModel(
        _report(status: SubmittedReport.statusAssigned),
        service: fake,
      );
      addTearDown(viewModel.dispose);

      final ok = await viewModel.startWork(
        'r-us32',
        note: 'Crew reached the site.',
      );

      expect(ok, isTrue);
      expect(fake.updates, [
        (reportId: 'r-us32', status: SubmittedReport.statusInProgress),
      ]);
      final updated = viewModel.filteredReports.single;
      expect(updated.status, SubmittedReport.statusInProgress);
      expect(updated.isInProgress, isTrue);
      expect(updated.progressNotes.single.body, 'Crew reached the site.');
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

  group('US-32 case detail', () {
    testWidgets('team tab hides Assign until the report is accepted', (
      tester,
    ) async {
      final fake = _FakeWardTriageService();
      final report = _report(status: SubmittedReport.statusReported);
      final viewModel = _viewModel(report, service: fake);
      addTearDown(viewModel.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: WardCaseDetailScreen(
            report: report,
            viewModel: viewModel,
            locationService: const _FakeLocationService(),
            triageService: fake,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.byKey(const Key('case-tab-team')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('case-assignment-card')), findsOneWidget);
      expect(find.byKey(const Key('case-assign-btn')), findsNothing);
      expect(find.byKey(const Key('case-assign-unavailable')), findsOneWidget);
      expect(
        find.text('Accept the report before assigning a field worker.'),
        findsOneWidget,
      );
    });

    testWidgets('shows the assignment and posts a public update', (
      tester,
    ) async {
      final fake = _FakeWardTriageService();
      final report = _report(status: SubmittedReport.statusAssigned);
      final viewModel = _viewModel(report, service: fake);
      addTearDown(viewModel.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: WardCaseDetailScreen(
            report: report,
            viewModel: viewModel,
            locationService: const _FakeLocationService(),
            triageService: fake,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.byKey(const Key('case-tab-team')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('case-assignment-card')), findsOneWidget);
      expect(find.byKey(const Key('case-assign-btn')), findsOneWidget);
      // The ward officer never starts the work or resolves it; the assigned
      // worker does that from the worker dashboard.
      expect(find.byKey(const Key('triage-start-btn')), findsNothing);
      expect(find.byKey(const Key('triage-resolve-btn')), findsNothing);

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

      await tester.pumpWidget(
        MaterialApp(
          home: WardCaseDetailScreen(
            report: report,
            viewModel: viewModel,
            locationService: const _FakeLocationService(),
            triageService: fake,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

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

    testWidgets('assign sheet requires a worker ID that matches a worker', (
      tester,
    ) async {
      final fake = _FakeWardTriageService();
      final report = _report(status: SubmittedReport.statusAccepted);
      final viewModel = _viewModel(report, service: fake);
      addTearDown(viewModel.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: WardCaseDetailScreen(
            report: report,
            viewModel: viewModel,
            locationService: const _FakeLocationService(),
            triageService: fake,
            workerService: const _FakeWorkerService({
              '102345': FieldWorker(
                uid: 'worker-1',
                workerId: '102345',
                fullName: 'Ram Bahadur',
                email: 'ram@nagarsathi.com',
              ),
            }),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.ensureVisible(find.byKey(const Key('triage-assign-btn')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('triage-assign-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Assign field worker'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('assign-confirm-btn')))
            .onPressed,
        isNull,
      );

      await tester.ensureVisible(
        find.byKey(const Key('assign-staff-field')),
      );
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('assign-staff-field')),
        '999999',
      );
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const Key('assign-confirm-btn')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('assign-confirm-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.text('No active worker account found for this ID.'),
        findsOneWidget,
      );
      expect(fake.assignments, isEmpty);

      await tester.ensureVisible(
        find.byKey(const Key('assign-staff-field')),
      );
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('assign-staff-field')),
        '102345',
      );
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const Key('assign-confirm-btn')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('assign-confirm-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(fake.assignments, [
        (
          reportId: 'r-us32',
          team: fake.assignments.single.team,
          workerId: '102345',
          note: '',
        ),
      ]);
      expect(fake.assignments.single.team, isNotEmpty);
      expect(find.text('Case detail'), findsOneWidget);
    });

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

      expect(fake.accepts, ['r-us32']);
      expect(find.text('Case detail'), findsOneWidget);
      expect(find.text('open case'), findsNothing);
      expect(find.text('Accepted'), findsWidgets);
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
