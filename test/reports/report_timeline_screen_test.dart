import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/model/report_timeline.dart';
import 'package:projectnagarsathi/view/report_timeline_screen.dart';
import 'package:projectnagarsathi/repo/report_timeline_service.dart';
import 'package:projectnagarsathi/constants/app_theme.dart';

/// Returns a fixed result, or a fixed failure, and counts the calls.
class _StubReportTimelineService extends ReportTimelineService {
  _StubReportTimelineService({this.result, this.failure});

  final ReportTimeline? result;
  final String? failure;
  int calls = 0;

  @override
  Future<ReportTimeline?> loadTimeline(String reportId) async {
    calls++;
    if (failure != null) throw ReportTimelineServiceFailure(failure!);
    return result;
  }
}

ReportTimeline _loadedTimeline() {
  return ReportTimeline(
    reportId: 'rep-1',
    title: 'Overflowing bin',
    ward: 'KMC · Ward 16',
    currentPhase: ReportPhase.assigned,
    milestones: [
      ReportMilestone(
        phase: ReportPhase.submitted,
        occurredAt: DateTime(2026, 12, 1, 9, 30),
        officerDesignation: 'Citizen',
      ),
      ReportMilestone(
        phase: ReportPhase.assigned,
        occurredAt: DateTime(2026, 12, 2, 11, 15),
        officerDesignation: 'Ward Officer',
        note: 'Assigned to the Sanitation team.',
      ),
    ],
  );
}

Future<void> _pump(
  WidgetTester tester,
  ReportTimelineService service, {
  String? initialTitle = 'Overflowing bin',
  String? initialWard = 'Ward 16',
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
      home: ReportTimelineScreen(
        reportId: 'rep-1',
        service: service,
        initialTitle: initialTitle,
        initialWard: initialWard,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the loaded timeline and the share button', (tester) async {
    final service = _StubReportTimelineService(result: _loadedTimeline());
    await _pump(tester, service);

    expect(service.calls, 1);
    expect(find.byKey(const Key('timeline-title')), findsOneWidget);
    expect(find.text('Overflowing bin'), findsOneWidget);
    expect(find.text('KMC · Ward 16'), findsOneWidget);
    expect(find.text('Submitted'), findsOneWidget);
    expect(find.text('Assigned to ward'), findsOneWidget);
    expect(find.text('In progress'), findsOneWidget);
    expect(find.text('Resolved'), findsOneWidget);
    expect(find.text('Handled by Ward Officer'), findsOneWidget);
    expect(find.text('Assigned to the Sanitation team.'), findsOneWidget);
    expect(find.byKey(const Key('share-timeline')), findsOneWidget);
  });

  testWidgets('divides the timeline and shows Resolved again after re-open', (
    tester,
  ) async {
    final service = _StubReportTimelineService(
      result: ReportTimeline(
        reportId: 'rep-1',
        title: 'Overflowing bin',
        ward: 'KMC · Ward 16',
        currentPhase: ReportPhase.resolved,
        milestones: [
          ReportMilestone(
            phase: ReportPhase.submitted,
            occurredAt: DateTime(2026, 12, 1, 9, 30),
            officerDesignation: 'Citizen',
          ),
          ReportMilestone(
            phase: ReportPhase.resolved,
            occurredAt: DateTime(2026, 12, 2, 11, 15),
            officerDesignation: 'Ward Officer',
          ),
          ReportMilestone(
            phase: ReportPhase.reopened,
            occurredAt: DateTime(2026, 12, 3, 10),
            officerDesignation: '',
            cycle: 2,
          ),
          ReportMilestone(
            phase: ReportPhase.resolved,
            occurredAt: DateTime(2026, 12, 4, 12),
            officerDesignation: 'Ward Officer',
            cycle: 2,
          ),
        ],
      ),
    );
    await _pump(tester, service);

    expect(find.byKey(const Key('timeline-reopened-divider')), findsOneWidget);
    expect(find.text('Reopened issue'), findsOneWidget);
    expect(find.text('Re-opened'), findsOneWidget);
    expect(find.text('Resolved again'), findsOneWidget);
    expect(find.byKey(const Key('timeline-step-resolved-2')), findsOneWidget);
  });

  testWidgets('shows the empty state when no report is returned', (
    tester,
  ) async {
    final service = _StubReportTimelineService();
    await _pump(tester, service);

    expect(find.byKey(const Key('timeline-empty')), findsOneWidget);
    expect(find.text('No timeline recorded yet'), findsOneWidget);
    // The feed title and ward stay visible, and nothing can be shared.
    expect(find.text('Overflowing bin'), findsOneWidget);
    expect(find.text('Ward 16'), findsOneWidget);
    expect(find.byKey(const Key('share-timeline')), findsNothing);
  });

  testWidgets('shows the failure message and retries', (tester) async {
    final service = _StubReportTimelineService(failure: 'You are offline.');
    await _pump(tester, service);

    expect(find.byKey(const Key('timeline-error')), findsOneWidget);
    expect(find.text('You are offline.'), findsOneWidget);
    expect(find.byKey(const Key('share-timeline')), findsNothing);

    await tester.tap(find.byKey(const Key('timeline-retry')));
    await tester.pumpAndSettle();

    expect(service.calls, 2);
    expect(find.byKey(const Key('timeline-error')), findsOneWidget);
  });

  testWidgets('falls back to the default title when nothing is known', (
    tester,
  ) async {
    final service = _StubReportTimelineService();
    await _pump(tester, service, initialTitle: null, initialWard: null);

    expect(find.text('Report'), findsOneWidget);
    expect(find.byKey(const Key('timeline-empty')), findsOneWidget);
  });
}
