import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/viewmodel/ward_triage_view_model.dart';
import 'package:projectnagarsathi/model/civic_report.dart';
import 'package:projectnagarsathi/model/issue_category.dart';
import 'package:projectnagarsathi/view/staff_home_screen.dart';
import 'package:projectnagarsathi/repo/ward_triage_service.dart';

class _FakeWardTriageService extends WardTriageService {
  final List<({String reportId, String status})> updates = [];

  @override
  Future<void> updateReportStatus({
    required String reportId,
    required String status,
  }) async {
    updates.add((reportId: reportId, status: status));
  }

  @override
  Future<void> acceptReport({required String reportId}) async {
    updates.add((reportId: reportId, status: SubmittedReport.statusAccepted));
  }
}

SubmittedReport _makeReport({
  required String id,
  required int ward,
  IssueCategory? category,
  ReportPriority priority = ReportPriority.medium,
  int upvoteCount = 0,
  String status = SubmittedReport.statusReported,
  DateTime? createdAt,
}) {
  return SubmittedReport(
    id: id,
    category: category ?? IssueCategory.fromStoredKey('pothole'),
    description: 'Report $id description in ward $ward.',
    createdAt: createdAt ?? DateTime.utc(2026, 12, 1, 10, 0),
    ward: ward,
    status: status,
    priority: priority,
    upvoteCount: upvoteCount,
  );
}

void main() {
  group('US-21 WardTriageViewModel', () {
    test('filters strictly to assigned ward and excludes cancelled', () {
      final viewModel = WardTriageViewModel(onNewReportChime: () {});
      addTearDown(viewModel.dispose);

      viewModel.bindToWard(10);
      viewModel.ingestReports([
        _makeReport(id: 'r1', ward: 10),
        _makeReport(id: 'r2', ward: 5),
        _makeReport(
          id: 'r3',
          ward: 10,
          status: SubmittedReport.statusCancelled,
        ),
      ]);

      expect(viewModel.filteredReports.map((r) => r.id).toList(), ['r1']);
    });

    test('sorts by Most Recent, Priority, and Upvotes', () {
      final viewModel = WardTriageViewModel(onNewReportChime: () {});
      addTearDown(viewModel.dispose);

      viewModel.bindToWard(10);
      viewModel.ingestReports([
        _makeReport(
          id: 'recent_low',
          ward: 10,
          priority: ReportPriority.low,
          upvoteCount: 2,
          createdAt: DateTime.utc(2026, 12, 1, 12, 0),
        ),
        _makeReport(
          id: 'mid_popular',
          ward: 10,
          priority: ReportPriority.medium,
          upvoteCount: 40,
          createdAt: DateTime.utc(2026, 12, 1, 11, 0),
        ),
        _makeReport(
          id: 'old_critical',
          ward: 10,
          priority: ReportPriority.critical,
          upvoteCount: 5,
          createdAt: DateTime.utc(2026, 12, 1, 9, 0),
        ),
      ]);

      expect(viewModel.filteredReports.map((r) => r.id).toList(), [
        'recent_low',
        'mid_popular',
        'old_critical',
      ]);

      viewModel.setSort(WardTriageSort.priority);
      expect(viewModel.filteredReports.map((r) => r.id).toList(), [
        'old_critical',
        'mid_popular',
        'recent_low',
      ]);

      viewModel.setSort(WardTriageSort.upvotes);
      expect(viewModel.filteredReports.map((r) => r.id).toList(), [
        'mid_popular',
        'old_critical',
        'recent_low',
      ]);
    });

    test(
      'filters by category (Roads, Sanitation, Lighting, Water) and urgency',
      () {
        final viewModel = WardTriageViewModel(onNewReportChime: () {});
        addTearDown(viewModel.dispose);

        viewModel.bindToWard(10);
        viewModel.ingestReports([
          _makeReport(
            id: 'roads',
            ward: 10,
            category: IssueCategory.fromStoredKey('pothole'),
            priority: ReportPriority.high,
          ),
          _makeReport(
            id: 'sanitation',
            ward: 10,
            category: IssueCategory.fromStoredKey('waste'),
            priority: ReportPriority.low,
          ),
          _makeReport(
            id: 'lighting',
            ward: 10,
            category: IssueCategory.fromStoredKey('streetlight'),
            priority: ReportPriority.critical,
          ),
          _makeReport(
            id: 'water',
            ward: 10,
            category: IssueCategory.fromStoredKey('water'),
            priority: ReportPriority.medium,
          ),
        ]);

        viewModel.setCategoryFilter(WardCategoryFilter.roads);
        expect(viewModel.filteredReports.map((r) => r.id), ['roads']);

        viewModel.setCategoryFilter(WardCategoryFilter.sanitation);
        expect(viewModel.filteredReports.map((r) => r.id), ['sanitation']);

        viewModel.setCategoryFilter(WardCategoryFilter.lighting);
        expect(viewModel.filteredReports.map((r) => r.id), ['lighting']);

        viewModel.setCategoryFilter(WardCategoryFilter.water);
        expect(viewModel.filteredReports.map((r) => r.id), ['water']);

        viewModel.setCategoryFilter(WardCategoryFilter.all);
        viewModel.setPriorityFilter(ReportPriority.critical);
        expect(viewModel.filteredReports.map((r) => r.id), ['lighting']);
      },
    );

    test(
      'triggers audio chime and unread badge on newly routed report',
      () async {
        var chimeCount = 0;
        final stream = StreamController<List<SubmittedReport>>();
        final viewModel = WardTriageViewModel(
          onNewReportChime: () => chimeCount++,
          reportsStream: stream.stream,
        );
        addTearDown(() async {
          viewModel.dispose();
          await stream.close();
        });

        viewModel.bindToWard(10);

        // Initial load should not chime or mark unread
        stream.add([_makeReport(id: 'r1', ward: 10)]);
        await pumpEventQueue();
        expect(chimeCount, 0);
        expect(viewModel.unreadCount, 0);

        // Newly routed report triggers chime and increments unread badge
        stream.add([
          _makeReport(id: 'r1', ward: 10),
          _makeReport(id: 'r2', ward: 10),
        ]);
        await pumpEventQueue();
        expect(chimeCount, 1);
        expect(viewModel.unreadCount, 1);
        expect(viewModel.isUnread('r2'), isTrue);

        viewModel.markRead('r2');
        expect(viewModel.unreadCount, 0);
      },
    );
  });

  group('US-21 StaffHomeScreen integration', () {
    testWidgets('shows unread badge and ward triage dashboard on Reports tab', (
      tester,
    ) async {
      var chimes = 0;
      final viewModel = WardTriageViewModel(onNewReportChime: () => chimes++);

      viewModel.bindToWard(10);
      viewModel.ingestReports([
        _makeReport(
          id: 'r1',
          ward: 10,
          category: IssueCategory.fromStoredKey('pothole'),
          priority: ReportPriority.high,
          upvoteCount: 12,
        ),
      ]);
      viewModel.ingestReports([
        _makeReport(
          id: 'r1',
          ward: 10,
          category: IssueCategory.fromStoredKey('pothole'),
          priority: ReportPriority.high,
          upvoteCount: 12,
        ),
        _makeReport(
          id: 'r2',
          ward: 10,
          category: IssueCategory.fromStoredKey('water'),
          priority: ReportPriority.critical,
          upvoteCount: 3,
        ),
      ]);

      expect(chimes, 1);

      await tester.pumpWidget(
        MaterialApp(
          home: StaffHomeScreen(
            staffIdentifier: 'officer@nagarsathi.app',
            triageViewModel: viewModel,
          ),
        ),
      );
      await tester.pump();

      expect(
        find.byKey(const Key('staff-reports-unread-badge')),
        findsOneWidget,
      );

      // Switch to Reports tab
      await tester.tap(find.text('Reports'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byKey(const Key('triage-unread-badge')), findsOneWidget);
      expect(find.byKey(const Key('triage-report-r1')), findsOneWidget);
      expect(find.byKey(const Key('triage-report-r2')), findsOneWidget);

      // Mark all read clears the unread badge
      await tester.tap(find.byKey(const Key('triage-mark-all-read')));
      await tester.pump();
      expect(find.byKey(const Key('triage-unread-badge')), findsNothing);
    });

    testWidgets('approving a submitted report moves status to under review', (
      tester,
    ) async {
      final fakeService = _FakeWardTriageService();
      final viewModel = WardTriageViewModel(
        service: fakeService,
        onNewReportChime: () {},
      );

      viewModel.bindToWard(1);
      viewModel.ingestReports([
        _makeReport(
          id: 'r-naksal',
          ward: 1,
          category: IssueCategory.fromStoredKey('pothole'),
          priority: ReportPriority.high,
        ),
      ]);

      await tester.pumpWidget(
        MaterialApp(
          home: StaffHomeScreen(
            staffIdentifier: 'officer@nagarsathi.app',
            triageViewModel: viewModel,
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Reports'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('triage-report-r-naksal')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('triage-approve-btn')), findsOneWidget);
      await tester.tap(find.byKey(const Key('triage-approve-btn')));
      await tester.pumpAndSettle();

      expect(fakeService.updates, [
        (reportId: 'r-naksal', status: SubmittedReport.statusUnderReview),
      ]);
      expect(
        viewModel.filteredReports.first.status,
        SubmittedReport.statusUnderReview,
      );
    });
  });
}
