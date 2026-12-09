import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/features/reports/view_models/report_issue_view_model.dart';
import 'package:projectnagarsathi/features/staff/view_models/ward_triage_view_model.dart';
import 'package:projectnagarsathi/models/civic_report.dart';
import 'package:projectnagarsathi/models/issue_category.dart';
import 'package:projectnagarsathi/theme/app_theme.dart';
import 'package:projectnagarsathi/widgets/ward_triage_dashboard.dart';

void main() {
  group('US-23 Preset quick tags', () {
    test(
      'ReportIssueViewModel enforces max 2 tags and sets High priority on Urgent Hazard',
      () {
        final vm = ReportIssueViewModel();
        addTearDown(vm.dispose);

        expect(vm.priority, ReportPriority.medium);
        expect(vm.quickTags, isEmpty);

        // Selecting Blocking Traffic keeps medium priority
        expect(vm.toggleQuickTag(ReportQuickTag.blockingTraffic.label), isTrue);
        expect(vm.priority, ReportPriority.medium);

        // Selecting Urgent Hazard flags priority as High
        expect(vm.toggleQuickTag(ReportQuickTag.urgentHazard.label), isTrue);
        expect(vm.priority, ReportPriority.high);
        expect(vm.quickTags, [
          ReportQuickTag.blockingTraffic.label,
          ReportQuickTag.urgentHazard.label,
        ]);

        // 3rd tag is rejected (max 2)
        expect(vm.toggleQuickTag(ReportQuickTag.healthRisk.label), isFalse);
        expect(vm.quickTags.length, 2);

        // Removing Urgent Hazard reverts priority to medium
        expect(vm.toggleQuickTag(ReportQuickTag.urgentHazard.label), isTrue);
        expect(vm.priority, ReportPriority.medium);

        // Now Health Risk can be selected as the 2nd tag
        expect(vm.toggleQuickTag(ReportQuickTag.healthRisk.label), isTrue);
        expect(vm.quickTags, [
          ReportQuickTag.blockingTraffic.label,
          ReportQuickTag.healthRisk.label,
        ]);
      },
    );

    test('ReportDraft and SubmittedReport round-trip quickTags and priority', () {
      final draft = ReportDraft(
        category: IssueCategory.fromStoredKey('pothole'),
        description: 'Deep pothole blocking the main road near Naxal.',
        quickTags: [
          ReportQuickTag.urgentHazard.label,
          ReportQuickTag.blockingTraffic.label,
        ],
      );
      expect(draft.priority, ReportPriority.high);

      final restoredDraft = ReportDraft.tryFromJson(draft.toJson())!;
      expect(restoredDraft.quickTags, [
        ReportQuickTag.urgentHazard.label,
        ReportQuickTag.blockingTraffic.label,
      ]);
      expect(restoredDraft.priority, ReportPriority.high);

      final report = SubmittedReport(
        id: 'rep-us23',
        category: IssueCategory.fromStoredKey('pothole'),
        description: 'Deep pothole blocking the main road near Naxal.',
        createdAt: DateTime.utc(2026, 12, 7),
        ward: 1,
        priority: draft.priority,
        quickTags: draft.quickTags,
      );
      final restoredReport = SubmittedReport.tryFromJson(report.toJson())!;
      expect(restoredReport.priority, ReportPriority.high);
      expect(restoredReport.quickTags, [
        ReportQuickTag.urgentHazard.label,
        ReportQuickTag.blockingTraffic.label,
      ]);
    });

    testWidgets(
      'displays quick tag badges and High priority on WardTriageDashboard card',
      (tester) async {
        final viewModel = WardTriageViewModel(onNewReportChime: () {});
        addTearDown(viewModel.dispose);
        viewModel.bindToWard(1);
        viewModel.ingestReports([
          SubmittedReport(
            id: 'rep-1',
            category: IssueCategory.fromStoredKey('pothole'),
            description: 'Live wire and broken pole blocking lane.',
            createdAt: DateTime.utc(2026, 12, 7),
            ward: 1,
            priority: ReportPriority.high,
            quickTags: const ['Urgent Hazard', 'Blocking Traffic'],
          ),
        ]);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: WardTriageDashboard(viewModel: viewModel),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('Urgent Hazard'), findsOneWidget);
        expect(find.text('Blocking Traffic'), findsOneWidget);
        expect(find.text('High'), findsAtLeastNWidgets(1));
      },
    );
  });
}
