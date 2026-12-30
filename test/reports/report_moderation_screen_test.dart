import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/constants/app_theme.dart';
import 'package:projectnagarsathi/model/civic_report.dart';
import 'package:projectnagarsathi/model/issue_category.dart';
import 'package:projectnagarsathi/repo/moderation_service.dart';
import 'package:projectnagarsathi/repo/report_service.dart';
import 'package:projectnagarsathi/view/report_moderation_screen.dart';

class _FakeReportService extends ReportService {
  _FakeReportService(this.reports);

  List<SubmittedReport> reports;

  @override
  Future<List<SubmittedReport>> moderationReports({int limit = 200}) async =>
      reports;
}

class _FakeModerationService extends ModerationService {
  final List<(String, String)> flagCalls = [];
  final List<(String, String, String)> mergeCalls = [];
  final List<(String, String, String)> resolveCalls = [];
  final List<(String, List<String>)> mergeGroupCalls = [];
  List<DuplicateMatch> duplicates = [];
  bool failFlag = false;
  DuplicateScanState? scanState;
  List<DuplicatePair> pairs = const [];
  final List<(String, String)> pairResolveCalls = [];

  @override
  Future<DuplicateScanSnapshot> duplicateScanStatus() async =>
      DuplicateScanSnapshot(
        scan: scanState,
        pairs: pairs,
        openCount: pairs.length,
      );

  @override
  Future<DuplicateScanState?> startDuplicateScan() async {
    scanState = const DuplicateScanState(
      status: 'running',
      scanned: 0,
      pairsFound: 0,
    );
    return scanState;
  }

  @override
  Future<DuplicateScanState?> stepDuplicateScan() async {
    scanState = DuplicateScanState(
      status: 'done',
      scanned: 2,
      pairsFound: pairs.length,
    );
    return scanState;
  }

  @override
  Future<void> resolveDuplicatePair({
    required String pairId,
    required String outcome,
  }) async {
    pairResolveCalls.add((pairId, outcome));
    pairs = [
      for (final pair in pairs)
        if (pair.pairId != pairId) pair,
    ];
  }

  @override
  Future<List<DuplicateMatch>> findDuplicates(String reportId) async =>
      duplicates;

  @override
  Future<FlagResult> flag({
    required String reportId,
    String reason = 'spam',
    String? note,
    String? trackingCode,
  }) async {
    if (failFlag) throw const ModerationException('Could not flag the report.');
    flagCalls.add((reportId, reason));
    return FlagResult(
      trackingCode: trackingCode ?? 'NS-TEST',
      reason: reason,
      inAppNotice: true,
      emailStatus: 'sent',
      holdUntil: DateTime(2026, 12, 28, 12),
    );
  }

  @override
  Future<MergeResult> merge({
    required String primaryReportId,
    required String duplicateReportId,
    String? primaryTrackingCode,
    String? duplicateTrackingCode,
  }) async {
    mergeCalls.add((primaryReportId, duplicateReportId, ''));
    return MergeResult(
      primaryReportId: primaryReportId,
      primaryTrackingCode: primaryTrackingCode ?? 'NS-AAAAAA',
      duplicateReportId: duplicateReportId,
      duplicateTrackingCode: duplicateTrackingCode ?? 'NS-BBBBBB',
      upvoteCount: 5,
      subscriberCount: 3,
      commentsMerged: 2,
    );
  }

  @override
  Future<GroupMergeResult> mergeGroup({
    required String primaryReportId,
    required List<String> duplicateReportIds,
  }) async {
    mergeGroupCalls.add((primaryReportId, duplicateReportIds));
    return GroupMergeResult(
      primaryReportId: primaryReportId,
      primaryTrackingCode: 'NS-AAAAAA',
      upvoteCount: 9,
      subscriberCount: 6,
      commentsMerged: 4,
      mergedReportIds: duplicateReportIds,
      failed: const [],
    );
  }

  @override
  Future<void> resolveDispute({
    required String reportId,
    required String decision,
    String? reason,
    String? note,
  }) async {
    resolveCalls.add((reportId, decision, reason ?? ''));
  }
}

SubmittedReport _report(
  String id, {
  String description = 'Garbage pile near the main gate.',
  int? ward,
  int upvoteCount = 1,
  List<String> likedBy = const ['u1'],
  bool hidden = false,
  String? moderationStatus,
  String? moderationReason,
  String? mergedInto,
  String? mergedIntoCode,
  String? disputeStatus,
  String? disputeMessage,
}) {
  return SubmittedReport(
    id: id,
    category: IssueCategory.pothole,
    description: description,
    createdAt: DateTime.utc(2026, 12, 20, 9),
    ward: ward,
    upvoteCount: upvoteCount,
    likedBy: likedBy,
    hidden: hidden,
    moderationStatus: moderationStatus,
    moderationReason: moderationReason,
    mergedInto: mergedInto,
    mergedIntoCode: mergedIntoCode,
    disputeStatus: disputeStatus,
    disputeMessage: disputeMessage,
  );
}

Widget _app(Widget child) => MaterialApp(theme: buildAppTheme(), home: child);

Future<void> _openAllReports(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('moderation-tab-all')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('flag spam opens the 7-day sheet and calls the worker', (
    tester,
  ) async {
    final first = _report('rep_1', description: 'Buy cheap followers now!!!');
    final reportService = _FakeReportService([first]);
    final moderation = _FakeModerationService();

    await tester.pumpWidget(
      _app(
        ReportModerationScreen(
          moderationService: moderation,
          reportService: reportService,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openAllReports(tester);

    expect(find.text('Buy cheap followers now!!!'), findsOneWidget);

    await tester.tap(find.byKey(const Key('flag-spam-rep_1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('deleted after 7 days'), findsOneWidget);

    await tester.tap(find.byKey(const Key('confirm-flag')));
    await tester.pumpAndSettle();

    expect(moderation.flagCalls, [('rep_1', 'spam')]);
    expect(
      find.textContaining('flagged as spam and hidden for 7 days'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Warning sent in the app and by email.'),
      findsOneWidget,
    );
  });

  testWidgets('AI duplicate suggestion merges the duplicate into the primary', (
    tester,
  ) async {
    final primary = _report('rep_1', description: 'Overflowing bin at gate.');
    final duplicate = _report('rep_2', description: 'Garbage bin overflowing.');
    final reportService = _FakeReportService([primary, duplicate]);
    final moderation = _FakeModerationService()
      ..duplicates = const [
        DuplicateMatch(
          reportId: 'rep_2',
          trackingCode: 'NS-BBBBBB',
          confidence: 0.87,
          reason: 'Same overflowing bin at the ward office gate.',
          description: 'Garbage bin overflowing.',
          category: 'waste',
          ward: 16,
          upvoteCount: 4,
          likeCount: 2,
        ),
      ];

    await tester.pumpWidget(
      _app(
        ReportModerationScreen(
          moderationService: moderation,
          reportService: reportService,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openAllReports(tester);

    await tester.tap(find.byKey(const Key('find-duplicates-rep_1')));
    await tester.pumpAndSettle();

    expect(
      find.text('Possible duplicates for ${primary.trackingCode}'),
      findsOneWidget,
    );
    expect(find.textContaining('87% match'), findsOneWidget);
    expect(
      find.textContaining('Same overflowing bin at the ward office gate.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('merge-into-rep_2')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Merge '), findsWidgets);
    await tester.tap(find.byKey(const Key('confirm-merge-duplicate')));
    await tester.pumpAndSettle();

    expect(moderation.mergeCalls.length, 1);
    expect(moderation.mergeCalls.first.$1, 'rep_1');
    expect(moderation.mergeCalls.first.$2, 'rep_2');
    expect(
      find.textContaining(
        'Merged NS-BBBBBB into ${primary.trackingCode}. '
        'Total: 5 upvotes, 3 subscribers, 2 comments moved.',
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'link duplicate by master tracking code merges into that master',
    (tester) async {
      final first = _report('rep_1', description: 'First report.');
      final second = _report('rep_2', description: 'Second report.');
      final reportService = _FakeReportService([first, second]);
      final moderation = _FakeModerationService();

      await tester.pumpWidget(
        _app(
          ReportModerationScreen(
            moderationService: moderation,
            reportService: reportService,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _openAllReports(tester);

      await tester.tap(find.byKey(const Key('link-duplicate-rep_1')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('link-duplicate-field')),
        second.trackingCode.toLowerCase(),
      );
      await tester.tap(find.byKey(const Key('confirm-link-duplicate')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-merge-duplicate')));
      await tester.pumpAndSettle();

      expect(moderation.mergeCalls.length, 1);
      expect(moderation.mergeCalls.first.$1, 'rep_2');
      expect(moderation.mergeCalls.first.$2, 'rep_1');
    },
  );

  testWidgets('batch scan lists a duplicate group and merges it in one flow', (
    tester,
  ) async {
    final older = _report('rep_1', description: 'Overflowing bin at gate.');
    final newer = _report('rep_2', description: 'Garbage bin overflowing.');
    final moderation = _FakeModerationService()
      ..pairs = const [
        DuplicatePair(
          pairId: 'rep_1|rep_2',
          confidence: 0.91,
          reason: 'Same overflowing bin at the ward office gate.',
          category: 'waste',
          reportA: DuplicatePairSide(
            reportId: 'rep_1',
            trackingCode: 'NS-AAAAAA',
            description: 'Overflowing bin at gate.',
          ),
          reportB: DuplicatePairSide(
            reportId: 'rep_2',
            trackingCode: 'NS-BBBBBB',
            description: 'Garbage bin overflowing.',
          ),
        ),
      ];

    await tester.pumpWidget(
      _app(
        ReportModerationScreen(
          moderationService: moderation,
          reportService: _FakeReportService([older, newer]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openAllReports(tester);
    await tester.tap(find.byKey(const Key('open-duplicate-scan')));
    await tester.pumpAndSettle();

    expect(find.textContaining('91% match'), findsOneWidget);
    expect(find.text('Duplicate groups (1)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('scan-all-duplicates')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('2 reports checked · 1 pairs found.'),
      findsOneWidget,
    );

    await tester.ensureVisible(find.byKey(const Key('merge-cluster-rep_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('merge-cluster-rep_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-group-merge')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-merge-duplicate')));
    await tester.pumpAndSettle();

    expect(moderation.mergeCalls.length, 1);
    expect(moderation.mergeCalls.first.$1, 'rep_1');
    expect(moderation.mergeCalls.first.$2, 'rep_2');
    expect(moderation.pairResolveCalls, [('rep_1|rep_2', 'merged')]);
  });

  testWidgets('a duplicate group of three merges all duplicates at once', (
    tester,
  ) async {
    final reports = [
      _report('rep_1', description: 'Bin overflowing.'),
      _report('rep_2', description: 'Bin overflowing.'),
      _report('rep_3', description: 'Bin overflowing.'),
    ];
    final moderation = _FakeModerationService()
      ..pairs = const [
        DuplicatePair(
          pairId: 'rep_1|rep_2',
          confidence: 0.9,
          reason: 'Same bin.',
          reportA: DuplicatePairSide(
            reportId: 'rep_1',
            trackingCode: 'NS-AAAAAA',
          ),
          reportB: DuplicatePairSide(
            reportId: 'rep_2',
            trackingCode: 'NS-BBBBBB',
          ),
        ),
        DuplicatePair(
          pairId: 'rep_2|rep_3',
          confidence: 0.85,
          reason: 'Same bin.',
          reportA: DuplicatePairSide(
            reportId: 'rep_2',
            trackingCode: 'NS-BBBBBB',
          ),
          reportB: DuplicatePairSide(
            reportId: 'rep_3',
            trackingCode: 'NS-CCCCCC',
          ),
        ),
      ];

    await tester.pumpWidget(
      _app(
        ReportModerationScreen(
          moderationService: moderation,
          reportService: _FakeReportService(reports),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openAllReports(tester);
    await tester.tap(find.byKey(const Key('open-duplicate-scan')));
    await tester.pumpAndSettle();

    expect(find.text('3 reports'), findsOneWidget);
    expect(find.text('Duplicate groups (1)'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('merge-cluster-rep_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('merge-cluster-rep_1')));
    await tester.pumpAndSettle();
    expect(find.text('Use as master and merge 2'), findsOneWidget);
    expect(find.byKey(const Key('merge-preview-totals')), findsOneWidget);
    expect(find.text('After merge: 3 upvotes · 3 subscribers'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-group-merge')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-merge-duplicate')));
    await tester.pumpAndSettle();

    expect(moderation.mergeGroupCalls.length, 1);
    expect(moderation.mergeGroupCalls.first.$1, 'rep_1');
    expect(moderation.mergeGroupCalls.first.$2, ['rep_2', 'rep_3']);
    expect(moderation.pairResolveCalls.length, 2);
  });

  testWidgets('ward filter narrows the report list', (tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final ward16 = _report('rep_16', description: 'Ward 16 bin.', ward: 16);
    final ward17 = _report('rep_17', description: 'Ward 17 light.', ward: 17);
    await tester.pumpWidget(
      _app(
        ReportModerationScreen(
          moderationService: _FakeModerationService(),
          reportService: _FakeReportService([ward16, ward17]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openAllReports(tester);

    expect(find.text('Ward 16 bin.'), findsOneWidget);
    expect(find.text('Ward 17 light.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('moderation-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ward-filter-17')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('moderation-filter-done')));
    await tester.pumpAndSettle();

    expect(find.text('Ward 16 bin.'), findsNothing);
    expect(find.text('Ward 17 light.'), findsOneWidget);
  });

  testWidgets('a disputed flag needs a reason before it is restored', (
    tester,
  ) async {
    final flagged = _report(
      'rep_1',
      hidden: true,
      moderationStatus: 'flagged',
      moderationReason: 'spam',
      disputeStatus: 'pending',
      disputeMessage: 'This is a real civic issue.',
    );
    final reportService = _FakeReportService([flagged]);
    final moderation = _FakeModerationService();

    await tester.pumpWidget(
      _app(
        ReportModerationScreen(
          moderationService: moderation,
          reportService: reportService,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Hidden · dispute pending'), findsOneWidget);
    expect(
      find.textContaining(
        'Author dispute: no reason given — This is a real civic issue.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('restore-report-rep_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-decision')));
    await tester.pumpAndSettle();

    expect(moderation.resolveCalls, [('rep_1', 'restore', 'valid_report')]);
    expect(find.textContaining('restored to public view'), findsOneWidget);
  });
}
