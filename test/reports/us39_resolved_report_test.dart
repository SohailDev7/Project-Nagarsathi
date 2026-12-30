import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/constants/app_theme.dart';
import 'package:projectnagarsathi/model/civic_report.dart';
import 'package:projectnagarsathi/model/issue_category.dart';
import 'package:projectnagarsathi/repo/resolution_feedback_service.dart';
import 'package:projectnagarsathi/view/resolved_report_screen.dart';
import 'package:projectnagarsathi/widgets/feed_detail_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

SubmittedReport _resolvedReport({
  String id = 'rep_resolved',
  List<String> photoUrls = const ['https://example.com/before.jpg'],
  List<String> resolutionPhotos = const ['https://example.com/after.jpg'],
  String? resolutionNote = 'The road was patched and leveled.',
  String? assignedTeam = 'roads',
  DateTime? resolvedAt,
}) {
  return SubmittedReport(
    id: id,
    category: IssueCategory.pothole,
    description: 'Deep pothole outside the ward office.',
    createdAt: DateTime.utc(2026, 12, 20, 8),
    ward: 10,
    status: SubmittedReport.statusResolved,
    photoUrls: photoUrls,
    resolutionPhotos: resolutionPhotos,
    resolutionNote: resolutionNote,
    assignedTeam: assignedTeam,
    resolvedAt: resolvedAt ?? DateTime.utc(2026, 12, 24, 9, 30),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('US-39 resolved report model', () {
    test('exposes date, team name and trimmed officer comment', () {
      final report = _resolvedReport();
      expect(report.isResolved, isTrue);
      expect(report.resolutionDate, DateTime.utc(2026, 12, 24, 9, 30));
      expect(report.resolvingDepartmentLabel, 'Roads maintenance team');
      expect(report.resolutionComment, 'The road was patched and leveled.');
    });

    test('falls back to category desk and blank comment becomes null', () {
      final report = _resolvedReport(assignedTeam: null, resolutionNote: '   ');
      expect(report.resolvingDepartmentLabel, 'Roads maintenance team');
      expect(report.resolutionComment, isNull);
    });
  });

  group('US-39 rating service', () {
    test('saves and reloads one rating per report', () async {
      final service = ResolutionFeedbackService();
      expect(await service.loadRating('rep_1'), isNull);

      await service.saveRating('rep_1', satisfied: true);
      await service.saveRating('rep_2', satisfied: false);
      expect(await service.loadRating('rep_1'), isTrue);
      expect(await service.loadRating('rep_2'), isFalse);

      await service.saveRating('rep_1', satisfied: false);
      expect(await service.loadRating('rep_1'), isFalse);
    });
  });

  group('US-39 resolved report screen', () {
    Future<void> pumpScreen(
      WidgetTester tester,
      SubmittedReport report, {
      ResolutionFeedbackService? feedbackService,
    }) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: ResolvedReportScreen(
            report: report,
            feedbackService: feedbackService,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows side-by-side photos, slider, details and rating prompt', (
      tester,
    ) async {
      final report = _resolvedReport();
      await pumpScreen(tester, report);

      // Side-by-side default.
      expect(find.byKey(const Key('resolution-before-photo')), findsOneWidget);
      expect(find.byKey(const Key('resolution-after-photo')), findsOneWidget);

      // Switch to slider and move the divider.
      await tester.tap(find.text('Slider'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('resolution-slider')), findsOneWidget);
      expect(
        find.byKey(const Key('resolution-slider-handle')),
        findsOneWidget,
      );
      await tester.drag(
        find.byKey(const Key('resolution-slider')),
        const Offset(-80, 0),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('resolution-zoom-before')), findsOneWidget);
      expect(find.byKey(const Key('resolution-zoom-after')), findsOneWidget);

      // Resolution details.
      expect(
        find.byKey(const Key('resolution-department')),
        findsOneWidget,
      );
      expect(find.text('Roads maintenance team'), findsOneWidget);
      expect(
        find.text('The road was patched and leveled.'),
        findsOneWidget,
      );
      expect(find.text('Resolved on'), findsOneWidget);

      // Rating prompt with the exact question.
      expect(
        find.text('Is this issue satisfactorily resolved?'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('resolution-rating-yes')), findsOneWidget);
      expect(find.byKey(const Key('resolution-rating-no')), findsOneWidget);
    });

    testWidgets('photo opens the pinch-to-zoom modal and closes', (
      tester,
    ) async {
      await pumpScreen(tester, _resolvedReport());

      await tester.tap(find.byKey(const Key('resolution-before-photo')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('resolution-photo-zoom')), findsOneWidget);
      final viewer = tester.widget<InteractiveViewer>(
        find.byKey(const Key('resolution-zoom-viewer')),
      );
      expect(viewer.minScale, 1);
      expect(viewer.maxScale, greaterThan(1));

      await tester.tap(find.byKey(const Key('resolution-zoom-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('resolution-photo-zoom')), findsNothing);
    });

    testWidgets('rating saves on device and shows the thanks message', (
      tester,
    ) async {
      final service = ResolutionFeedbackService();
      await pumpScreen(tester, _resolvedReport(), feedbackService: service);

      await tester.tap(find.byKey(const Key('resolution-rating-yes')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('resolution-rating-thanks')), findsOneWidget);
      expect(await service.loadRating('rep_resolved'), isTrue);
    });

    testWidgets('single photo fallback hides the toggle', (tester) async {
      await pumpScreen(
        tester,
        _resolvedReport(resolutionPhotos: const []),
      );
      expect(find.byKey(const Key('resolution-single-photo')), findsOneWidget);
      expect(find.byKey(const Key('resolution-view-toggle')), findsNothing);
    });
  });

  group('US-39 feed entry point', () {
    testWidgets('FeedDetailSheet shows the resolution row only when resolved', (
      tester,
    ) async {
      var opened = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: FeedDetailSheet(
              report: _resolvedReport(),
              isMine: true,
              liveProfile: null,
              busy: false,
              onOpenPhoto: (_) {},
              onEdit: () {},
              onWithdraw: () {},
              onViewResolution: () => opened++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('feed-detail-view-resolution')), findsNothing);
      await tester.tap(find.byKey(const Key('feed-detail-more')));
      await tester.pumpAndSettle();
      final row = find.byKey(const Key('feed-detail-view-resolution'));
      expect(row, findsOneWidget);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(opened, 1);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: FeedDetailSheet(
              report: _resolvedReport().copyWith(
                status: SubmittedReport.statusUnderReview,
              ),
              isMine: true,
              liveProfile: null,
              busy: false,
              onOpenPhoto: (_) {},
              onEdit: () {},
              onWithdraw: () {},
              onViewResolution: () => opened++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('feed-detail-more')), findsNothing);
      expect(find.byKey(const Key('feed-detail-view-resolution')), findsNothing);
    });
  });
}
