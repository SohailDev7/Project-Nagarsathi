import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/models/civic_report.dart';
import 'package:projectnagarsathi/models/issue_category.dart';
import 'package:projectnagarsathi/screens/staff_home_screen.dart';
import 'package:projectnagarsathi/services/ward_triage_service.dart';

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
  group('US-21 WardTriageController', () {
    test('filters strictly to assigned ward and excludes cancelled', () {
      final controller = WardTriageController(onNewReportChime: () {});
      addTearDown(controller.dispose);

      controller.bindToWard(10);
      controller.ingestReports([
        _makeReport(id: 'r1', ward: 10),
        _makeReport(id: 'r2', ward: 5),
        _makeReport(
          id: 'r3',
          ward: 10,
          status: SubmittedReport.statusCancelled,
        ),
      ]);

      expect(controller.filteredReports.map((r) => r.id).toList(), ['r1']);
    });

    test('sorts by Most Recent, Priority, and Upvotes', () {
      final controller = WardTriageController(onNewReportChime: () {});
      addTearDown(controller.dispose);

      controller.bindToWard(10);
      controller.ingestReports([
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

      expect(controller.filteredReports.map((r) => r.id).toList(), [
        'recent_low',
        'mid_popular',
        'old_critical',
      ]);

      controller.setSort(WardTriageSort.priority);
      expect(controller.filteredReports.map((r) => r.id).toList(), [
        'old_critical',
        'mid_popular',
        'recent_low',
      ]);

      controller.setSort(WardTriageSort.upvotes);
      expect(controller.filteredReports.map((r) => r.id).toList(), [
        'mid_popular',
        'old_critical',
        'recent_low',
      ]);
    });

    test('filters by category (Roads, Sanitation, Lighting, Water) and urgency', () {
      final controller = WardTriageController(onNewReportChime: () {});
      addTearDown(controller.dispose);

      controller.bindToWard(10);
      controller.ingestReports([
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

      controller.setCategoryFilter(WardCategoryFilter.roads);
      expect(controller.filteredReports.map((r) => r.id), ['roads']);

      controller.setCategoryFilter(WardCategoryFilter.sanitation);
      expect(controller.filteredReports.map((r) => r.id), ['sanitation']);

      controller.setCategoryFilter(WardCategoryFilter.lighting);
      expect(controller.filteredReports.map((r) => r.id), ['lighting']);

      controller.setCategoryFilter(WardCategoryFilter.water);
      expect(controller.filteredReports.map((r) => r.id), ['water']);

      controller.setCategoryFilter(WardCategoryFilter.all);
      controller.setPriorityFilter(ReportPriority.critical);
      expect(controller.filteredReports.map((r) => r.id), ['lighting']);
    });

    test('triggers audio chime and unread badge on newly routed report', () async {
      var chimeCount = 0;
      final stream = StreamController<List<SubmittedReport>>();
      final controller = WardTriageController(
        onNewReportChime: () => chimeCount++,
        reportsStream: stream.stream,
      );
      addTearDown(() async {
        controller.dispose();
        await stream.close();
      });

      controller.bindToWard(10);

      // Initial load should not chime or mark unread
      stream.add([_makeReport(id: 'r1', ward: 10)]);
      await pumpEventQueue();
      expect(chimeCount, 0);
      expect(controller.unreadCount, 0);

      // Newly routed report triggers chime and increments unread badge
      stream.add([
        _makeReport(id: 'r1', ward: 10),
        _makeReport(id: 'r2', ward: 10),
      ]);
      await pumpEventQueue();
      expect(chimeCount, 1);
      expect(controller.unreadCount, 1);
      expect(controller.isUnread('r2'), isTrue);

      controller.markRead('r2');
      expect(controller.unreadCount, 0);
    });
  });

  group('US-21 StaffHomeScreen integration', () {
    testWidgets('shows unread badge and ward triage dashboard on Reports tab', (
      tester,
    ) async {
      var chimes = 0;
      final controller = WardTriageController(
        onNewReportChime: () => chimes++,
      );
      addTearDown(controller.dispose);

      controller.bindToWard(10);
      controller.ingestReports([
        _makeReport(
          id: 'r1',
          ward: 10,
          category: IssueCategory.fromStoredKey('pothole'),
          priority: ReportPriority.high,
          upvoteCount: 12,
        ),
      ]);
      controller.ingestReports([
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
            triageController: controller,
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
  });
}
