import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:projectnagarsathi/constants/app_strings.dart';
import 'package:projectnagarsathi/constants/app_theme.dart';
import 'package:projectnagarsathi/model/civic_report.dart';
import 'package:projectnagarsathi/model/issue_category.dart';
import 'package:projectnagarsathi/view/report_issue_screen.dart';
import 'package:projectnagarsathi/viewmodel/report_issue_view_model.dart';
import 'package:projectnagarsathi/viewmodel/ward_triage_view_model.dart';
import 'package:projectnagarsathi/widgets/feed_story_card.dart';
import 'package:projectnagarsathi/widgets/municipality_report_card.dart';
import 'package:projectnagarsathi/widgets/ward_triage_dashboard.dart';

void main() {
  const en = EnglishStrings.instance;
  const ne = NepaliStrings.instance;

  group('US-37 Emergency Hazard toggle and rapid-response routing', () {
    test('setEmergency forces Critical priority and restricts categories', () {
      final vm = ReportIssueViewModel();
      addTearDown(vm.dispose);

      expect(vm.isEmergency, isFalse);
      expect(vm.priority, ReportPriority.medium);

      // Selecting a standard category first, then toggling Emergency clears it.
      vm.selectCategory(IssueCategory.pothole);
      expect(vm.category, IssueCategory.pothole);

      vm.setEmergency(true);
      expect(vm.isEmergency, isTrue);
      expect(vm.priority, ReportPriority.critical);
      expect(vm.category, isNull);
      expect(
        vm.emergencyCategories.map((c) => c.enLabel).toList(),
        ['Live Wires', 'Gas Leaks', 'Collapses'],
      );

      // Selecting an emergency category keeps it while emergency is on.
      vm.selectCategory(IssueCategory.emergencyLiveWire);
      expect(vm.category, IssueCategory.emergencyLiveWire);

      // Turning emergency off clears the emergency-only category.
      vm.setEmergency(false);
      expect(vm.isEmergency, isFalse);
      expect(vm.category, isNull);
      expect(vm.priority, ReportPriority.medium);
    });

    test('setEmergency disables and clears postAnonymously', () {
      final vm = ReportIssueViewModel();
      addTearDown(vm.dispose);

      vm.setPostAnonymously(true);
      expect(vm.postAnonymously, isTrue);

      vm.setEmergency(true);
      expect(vm.postAnonymously, isFalse);

      // Attempting to enable anonymous posting while emergency is active is ignored.
      vm.setPostAnonymously(true);
      expect(vm.postAnonymously, isFalse);

      vm.setEmergency(false);
      vm.setPostAnonymously(true);
      expect(vm.postAnonymously, isTrue);
    });

    test('ReportDraft and SubmittedReport round-trip isEmergency', () {
      const draft = ReportDraft(
        category: IssueCategory.emergencyGasLeak,
        description: 'Strong gas smell near main intersection.',
        isEmergency: true,
      );
      expect(draft.priority, ReportPriority.critical);

      final restoredDraft = ReportDraft.tryFromJson(draft.toJson());
      expect(restoredDraft, isNotNull);
      expect(restoredDraft!.isEmergency, isTrue);
      expect(restoredDraft.priority, ReportPriority.critical);
      expect(restoredDraft.category, IssueCategory.emergencyGasLeak);

      final report = SubmittedReport(
        id: 'em-1',
        category: IssueCategory.emergencyCollapse,
        description: 'Retaining wall collapsed onto the road.',
        createdAt: DateTime.utc(2026, 12, 21),
        priority: ReportPriority.critical,
        isEmergency: true,
      );
      final restoredReport = SubmittedReport.tryFromJson(report.toJson());
      expect(restoredReport, isNotNull);
      expect(restoredReport!.isEmergency, isTrue);
      expect(restoredReport.priority, ReportPriority.critical);
      expect(restoredReport.category, IssueCategory.emergencyCollapse);
    });

    test('WardTriageViewModel routes emergency reports outside standard queue', () {
      final viewModel = WardTriageViewModel(onNewReportChime: () {});
      addTearDown(viewModel.dispose);
      viewModel.bindToWard(16);

      viewModel.ingestReports([
        SubmittedReport(
          id: 'std-1',
          category: IssueCategory.pothole,
          description: 'Standard pothole on side street.',
          createdAt: DateTime.utc(2026, 12, 21, 9, 0),
          ward: 16,
        ),
        SubmittedReport(
          id: 'em-1',
          category: IssueCategory.emergencyLiveWire,
          description: 'Exposed live wire sparking near bus stop.',
          createdAt: DateTime.utc(2026, 12, 21, 10, 0),
          ward: 16,
          priority: ReportPriority.critical,
          isEmergency: true,
        ),
      ]);

      expect(viewModel.emergencyReports.map((r) => r.id), ['em-1']);
      expect(viewModel.filteredReports.map((r) => r.id), ['std-1']);
    });

    testWidgets(
      'WardTriageDashboard renders Rapid-Response Emergency section above queue',
      (tester) async {
        final viewModel = WardTriageViewModel(onNewReportChime: () {});
        addTearDown(viewModel.dispose);
        viewModel.bindToWard(16);
        viewModel.ingestReports([
          SubmittedReport(
            id: 'em-1',
            category: IssueCategory.emergencyLiveWire,
            description: 'Exposed live wire sparking near school gate.',
            createdAt: DateTime.utc(2026, 12, 21, 10, 0),
            ward: 16,
            priority: ReportPriority.critical,
            isEmergency: true,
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

        expect(
          find.byKey(const Key('triage-emergency-section')),
          findsOneWidget,
        );
        expect(find.text('Rapid-Response Emergency (1)'), findsOneWidget);
        expect(find.text('BYPASSED QUEUE'), findsOneWidget);
      },
    );

    testWidgets(
      'ReportIssueScreen shows Emergency Hazard toggle, 100 prompt, and restricted list',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: const ReportIssueScreen(
              latitude: 27.7172,
              longitude: 85.3240,
              ward: 16,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Advance from Location (step 0) to Details (step 1).
        final continueBtn = find.byKey(const Key('report-continue'));
        await tester.ensureVisible(continueBtn);
        await tester.tap(continueBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byKey(const Key('report-emergency-toggle')), findsOneWidget);
        expect(find.text('Emergency Hazard'), findsOneWidget);
        expect(
          find.byKey(const Key('report-emergency-100-prompt')),
          findsNothing,
        );

        // Toggle Emergency Hazard ON.
        await tester.tap(find.byKey(const Key('report-emergency-toggle')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('report-emergency-100-prompt')),
          findsOneWidget,
        );
        expect(
          find.text(
            'For life-threatening emergencies, call Police/Fire 100 immediately',
          ),
          findsOneWidget,
        );
      },
    );

    test('Nepali localization strings for US-37 are non-empty and distinct', () {
      final pairs = <(String, String)>[
        (en.reportEmergencyToggleTitle, ne.reportEmergencyToggleTitle),
        (en.reportEmergencyToggleSubtitle, ne.reportEmergencyToggleSubtitle),
        (en.reportEmergencyCallPrompt, ne.reportEmergencyCallPrompt),
        (en.reportEmergencyCall100, ne.reportEmergencyCall100),
        (
          en.reportEmergencyCategorySubtitle,
          ne.reportEmergencyCategorySubtitle,
        ),
        (en.reportEmergencyBadge, ne.reportEmergencyBadge),
      ];
      for (final (e, n) in pairs) {
        expect(e, isNotEmpty);
        expect(n, isNotEmpty);
        expect(e != n, isTrue);
      }
    });

    testWidgets('FeedStoryCard and MunicipalityReportCard show EMERGENCY badge', (
      tester,
    ) async {
      final report = SubmittedReport(
        id: 'em-badge-1',
        category: IssueCategory.emergencyLiveWire,
        description: 'Exposed live wire sparking near school.',
        createdAt: DateTime.utc(2026, 12, 21, 10, 0),
        ward: 16,
        priority: ReportPriority.critical,
        isEmergency: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Column(
              children: [
                FeedStoryCard(
                  report: report,
                  isMine: false,
                  liveProfile: null,
                  onTap: () {},
                  onMore: () {},
                  liked: false,
                  likeCount: 0,
                  commentCount: 0,
                  onLike: () {},
                  onComment: () {},
                ),
                MunicipalityReportCard(
                  report: report,
                  strings: en,
                  onTap: () {},
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('feed-emergency-badge')), findsOneWidget);
      expect(find.byKey(const Key('muni-emergency-badge')), findsOneWidget);
      expect(find.text('EMERGENCY'), findsNWidgets(2));
    });

    testWidgets(
      'WardPriorityDashboard renders Rapid-Response Emergency section at top',
      (tester) async {
        final viewModel = WardTriageViewModel(onNewReportChime: () {});
        addTearDown(viewModel.dispose);
        viewModel.bindToWard(16);
        viewModel.ingestReports([
          SubmittedReport(
            id: 'em-prio-1',
            category: IssueCategory.emergencyGasLeak,
            description: 'Gas leak reported near market.',
            createdAt: DateTime.utc(2026, 12, 21, 10, 0),
            ward: 16,
            priority: ReportPriority.critical,
            isEmergency: true,
          ),
        ]);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: WardPriorityDashboard(viewModel: viewModel),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(
          find.byKey(const Key('priority-emergency-section')),
          findsOneWidget,
        );
        expect(find.text('Rapid-Response Emergency (1)'), findsOneWidget);
        expect(find.text('BYPASSED QUEUE'), findsOneWidget);
      },
    );
  });
}
