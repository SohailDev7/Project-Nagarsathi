import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/constants/app_strings.dart';
import 'package:projectnagarsathi/constants/app_theme.dart';
import 'package:projectnagarsathi/model/civic_report.dart';
import 'package:projectnagarsathi/model/issue_category.dart';
import 'package:projectnagarsathi/repo/report_service.dart';
import 'package:projectnagarsathi/view/feed_screen.dart';
import 'package:projectnagarsathi/viewmodel/feed_view_model.dart';
import 'package:projectnagarsathi/viewmodel/map_view_model.dart';
import 'package:projectnagarsathi/viewmodel/ward_triage_view_model.dart';
import 'package:projectnagarsathi/widgets/feed_detail_sheet.dart';
import 'package:projectnagarsathi/widgets/ns_upvote_button.dart';

class _FakeReportService extends ReportService {
  _FakeReportService({this.items = const [], this.mine = const []});

  final List<SubmittedReport> items;
  final List<SubmittedReport> mine;
  final String? uid = 'user_a';
  final List<(String id, bool liked)> likeCalls = [];
  final List<(String id, ReportVote? vote)> voteCalls = [];
  bool fail = false;

  @override
  String? get currentUserId => uid;

  @override
  Future<List<SubmittedReport>> allReports({int limit = 50}) async =>
      List<SubmittedReport>.of(items);

  @override
  Future<List<SubmittedReport>> myReports({int limit = 20}) async =>
      List<SubmittedReport>.of(mine);

  @override
  Future<void> setLiked(String reportId, {required bool liked}) async {
    likeCalls.add((reportId, liked));
    if (fail) throw const ReportActionException('upvote failed');
  }

  @override
  Future<void> setVote(String reportId, {required ReportVote? vote}) async {
    voteCalls.add((reportId, vote));
    if (fail) throw const ReportActionException('vote failed');
  }
}

SubmittedReport _report({
  String id = 'rep_1',
  ReportPriority priority = ReportPriority.medium,
  List<String> likedBy = const [],
  List<String> downvotedBy = const [],
  List<int> upvoteTimes = const [],
  int? upvoteCount,
  int downvoteCount = 0,
  DateTime? createdAt,
}) {
  return SubmittedReport(
    id: id,
    category: IssueCategory.pothole,
    description: 'Deep pothole outside the ward office.',
    createdAt: createdAt ?? DateTime.utc(2026, 12, 24, 8),
    ward: 10,
    latitude: 27.7172,
    longitude: 85.3240,
    priority: priority,
    likedBy: likedBy,
    upvoteTimes: upvoteTimes,
    upvoteCount: upvoteCount ?? likedBy.length,
    downvotedBy: downvotedBy,
    downvoteCount: downvoteCount,
  );
}

void main() {
  group('US-34 upvote model', () {
    test('velocity decays with time and reaches zero after 24 hours', () {
      final now = DateTime.utc(2026, 12, 24, 12);
      final ms = now.millisecondsSinceEpoch;
      final report = _report(
        likedBy: const ['a'],
        upvoteTimes: [
          ms - const Duration(hours: 1).inMilliseconds,
          ms - const Duration(hours: 8).inMilliseconds,
          ms - const Duration(hours: 24, seconds: 1).inMilliseconds,
        ],
      );
      // Fresh 1.0 + between 6 and 24 hours 0.5; the old one weighs 0.
      expect(report.upvoteVelocityAt(now), closeTo(1.5, 0.0001));
      expect(
        report.upvoteVelocityAt(now.add(const Duration(hours: 6))),
        closeTo(1.0, 0.0001),
      );
      expect(
        report.upvoteVelocityAt(now.add(const Duration(hours: 23))),
        0,
      );
    });

    test('parses upvote fields, dedupes supporters and preserves legacy counts', () {
      final now = DateTime.utc(2026, 12, 24, 12);
      final ms = now.millisecondsSinceEpoch;
      final parsed = SubmittedReport.tryFromJson({
        'id': 'r1',
        'category': 'roads',
        'subcategory': 'pothole',
        'description': 'Deep pothole outside the school.',
        'createdAt': now.toIso8601String(),
        'likedBy': ['a', 'a', 'b'],
        'upvoteCount': 2,
        'upvoteTimes': [ms],
      })!;
      expect(parsed.likedBy, ['a', 'b']);
      expect(parsed.upvoteCount, 2);
      expect(parsed.upvoteTimes, [ms]);

      final legacy = SubmittedReport.tryFromJson({
        'id': 'r2',
        'category': 'roads',
        'subcategory': 'pothole',
        'description': 'Legacy report with anonymous votes.',
        'createdAt': now.toIso8601String(),
        'likedBy': <String>[],
        'upvoteCount': 7,
      })!;
      expect(legacy.upvoteCount, 7);
      // The legacy offset survives an upvote list change.
      final withOneSupport = legacy.copyWith(likedBy: const ['a']);
      expect(withOneSupport.upvoteCount, 8);
      expect(withOneSupport.copyWith(likedBy: const []).upvoteCount, 7);
    });

    test('parses downvotes separately, dedupes them and never goes negative', () {
      final parsed = SubmittedReport.tryFromJson({
        'id': 'r1',
        'category': 'roads',
        'subcategory': 'pothole',
        'description': 'Deep pothole outside the school.',
        'createdAt': DateTime.utc(2026, 12, 24, 12).toIso8601String(),
        'likedBy': ['up-1'],
        'upvoteCount': 1,
        'downvotedBy': ['down-1', 'down-1', 'down-2'],
        'downvoteCount': -4,
      })!;
      expect(parsed.likedBy, ['up-1']);
      expect(parsed.downvotedBy, ['down-1', 'down-2']);
      expect(parsed.upvoteCount, 1);
      expect(parsed.downvoteCount, 2);
      expect(parsed.isUpvotedBy('up-1'), isTrue);
      expect(parsed.isDownvotedBy('down-1'), isTrue);
      expect(parsed.isLikedBy('down-1'), isFalse);
      expect(parsed.voteOf('up-1'), ReportVote.upvote);
      expect(parsed.voteOf('down-1'), ReportVote.downvote);
      expect(parsed.voteOf('nobody'), isNull);

      final legacy = SubmittedReport.tryFromJson({
        'id': 'r2',
        'category': 'roads',
        'subcategory': 'pothole',
        'description': 'Legacy report with no downvote fields.',
        'createdAt': DateTime.utc(2026, 12, 24, 12).toIso8601String(),
        'likedBy': ['a'],
        'upvoteCount': 1,
      })!;
      expect(legacy.downvotedBy, isEmpty);
      expect(legacy.downvoteCount, 0);
      expect(legacy.upvoteCount, 1);
    });

    test('withVote switches one active vote and keeps both legacy offsets', () {
      var report = _report(likedBy: const ['a'], upvoteCount: 7);
      // Add a second upvote: legacy offset of six stays.
      report = report.withVote('b', ReportVote.upvote);
      expect(report.upvoteCount, 8);
      expect(report.likedBy, ['a', 'b']);

      // a switches from upvote to downvote: upvote count drops to the
      // remaining supporter plus the six legacy votes; downvote is one.
      report = report.withVote('a', ReportVote.downvote);
      expect(report.likedBy, ['b']);
      expect(report.downvotedBy, ['a']);
      expect(report.upvoteCount, 7);
      expect(report.downvoteCount, 1);
      expect(report.voteOf('a'), ReportVote.downvote);

      // a switches back to upvote: downvote count drops; upvote returns to 8.
      report = report.withVote('a', ReportVote.upvote);
      expect(report.likedBy, unorderedEquals(['a', 'b']));
      expect(report.downvotedBy, isEmpty);
      expect(report.upvoteCount, 8);
      expect(report.downvoteCount, 0);

      // Removing the active vote leaves the legacy offset intact.
      report = report.withVote('a', null);
      expect(report.likedBy, ['b']);
      expect(report.upvoteCount, 7);
    });
  });

  group('US-34 feed and map view models', () {
    test('feed upvote is optimistic, removable and rolls back on failure', () async {
      final service = _FakeReportService(
        items: [
          _report(
            likedBy: const ['other'],
            upvoteTimes: [DateTime.now().millisecondsSinceEpoch - 60000],
          ),
        ],
      );
      final vm = FeedViewModel(reportService: service);
      addTearDown(vm.dispose);
      await vm.load();
      expect(vm.reports.single.upvoteCount, 1);

      await vm.toggleLike(vm.reports.single);
      expect(service.likeCalls.last, ('rep_1', false));
      expect(vm.reports.single.isLikedBy('user_a'), isTrue);
      expect(vm.reports.single.upvoteCount, 2);

      await vm.toggleLike(vm.reports.single);
      expect(service.likeCalls.last, ('rep_1', true));
      expect(vm.reports.single.isLikedBy('user_a'), isFalse);
      expect(vm.reports.single.upvoteCount, 1);

      service.fail = true;
      final status = await vm.toggleLike(vm.reports.single);
      expect(status, FeedActionStatus.failed);
      expect(vm.reports.single.isLikedBy('user_a'), isFalse);
      expect(vm.reports.single.upvoteCount, 1);
    });

    test('feed live snapshot merges counts and new reports', () async {
      final service = _FakeReportService(items: [_report()]);
      final vm = FeedViewModel(reportService: service);
      addTearDown(vm.dispose);
      await vm.load();
      final fresh = _report(
        likedBy: const ['a', 'b'],
        upvoteTimes: [DateTime.now().millisecondsSinceEpoch],
      );
      vm.applyLiveReports([fresh]);
      expect(vm.reportById('rep_1')!.upvoteCount, 2);

      vm.applyLiveReports([_report(id: 'rep_2')]);
      expect(vm.reports.map((r) => r.id), containsAll(['rep_1', 'rep_2']));
    });

    test('map upvote toggles, live merges and rolls back on failure', () async {
      final service = _FakeReportService(
        mine: [_report(likedBy: const ['other'])],
        items: [_report(likedBy: const ['other'])],
      );
      final vm = MapViewModel(reportService: service);
      addTearDown(vm.dispose);
      await vm.loadReports();
      await vm.loadCommunityReports();
      expect(vm.pinReports.single.upvoteCount, 1);

      final ok = await vm.toggleUpvote(vm.pinReports.single);
      expect(ok, isTrue);
      expect(service.likeCalls.last, ('rep_1', false));
      expect(vm.reportById('rep_1')!.isLikedBy('user_a'), isTrue);
      expect(vm.pinReports.single.upvoteCount, 2);

      vm.applyLiveReports([
        _report(
          likedBy: const ['other', 'third'],
          upvoteTimes: [DateTime.now().millisecondsSinceEpoch],
        ),
      ]);
      expect(vm.pinReports.single.upvoteCount, 2);
      expect(vm.pinReports.single.isLikedBy('third'), isTrue);

      service.fail = true;
      final failed = await vm.toggleUpvote(vm.pinReports.single);
      expect(failed, isFalse);
      // Rolled back to the live state from before the tap.
      expect(vm.pinReports.single.isLikedBy('user_a'), isFalse);
      expect(vm.pinReports.single.upvoteCount, 2);
    });

    test('feed downvote, switch and remove keep upvotes and times unchanged', () async {
      final times = [DateTime.now().millisecondsSinceEpoch - 60000];
      final service = _FakeReportService(
        items: [_report(likedBy: const ['other'], upvoteTimes: times)],
      );
      final vm = FeedViewModel(reportService: service);
      addTearDown(vm.dispose);
      await vm.load();

      await vm.toggleVote(vm.reports.single, ReportVote.downvote);
      expect(service.voteCalls.last, ('rep_1', ReportVote.downvote));
      expect(vm.reports.single.likedBy, ['other']);
      expect(vm.reports.single.downvotedBy, ['user_a']);
      expect(vm.reports.single.upvoteCount, 1);
      expect(vm.reports.single.downvoteCount, 1);
      expect(vm.reports.single.upvoteTimes, times);

      // Switching to upvote removes the downvote and adds the upvote.
      await vm.toggleVote(vm.reports.single, ReportVote.upvote);
      expect(service.voteCalls.last, ('rep_1', ReportVote.upvote));
      expect(vm.reports.single.downvotedBy, isEmpty);
      expect(vm.reports.single.downvoteCount, 0);
      expect(vm.reports.single.likedBy, ['other', 'user_a']);
      expect(vm.reports.single.upvoteCount, 2);

      // Switching back to downvote removes the upvote from likedBy.
      await vm.toggleVote(vm.reports.single, ReportVote.downvote);
      expect(vm.reports.single.likedBy, ['other']);
      expect(vm.reports.single.upvoteCount, 1);
      expect(vm.reports.single.downvotedBy, ['user_a']);

      // Tapping the active arrow again removes the vote.
      await vm.toggleVote(vm.reports.single, ReportVote.downvote);
      expect(service.voteCalls.last, ('rep_1', null));
      expect(vm.reports.single.downvotedBy, isEmpty);
      expect(vm.reports.single.downvoteCount, 0);
      expect(vm.reports.single.upvoteCount, 1);
      expect(vm.reports.single.upvoteTimes, times);
    });

    test('feed downvote rolls back on failure and live merge updates downvotes', () async {
      final service = _FakeReportService(items: [_report()]);
      final vm = FeedViewModel(reportService: service);
      addTearDown(vm.dispose);
      await vm.load();
      service.fail = true;
      final status = await vm.toggleVote(vm.reports.single, ReportVote.downvote);
      expect(status, FeedActionStatus.failed);
      expect(vm.reports.single.downvotedBy, isEmpty);
      expect(vm.reports.single.downvoteCount, 0);
      expect(vm.reports.single.upvoteCount, 0);

      vm.applyLiveReports([
        _report(
          likedBy: const ['up'],
          downvotedBy: const ['down-1', 'down-2'],
          downvoteCount: 2,
        ),
      ]);
      expect(vm.reportById('rep_1')!.upvoteCount, 1);
      expect(vm.reportById('rep_1')!.downvoteCount, 2);
      expect(vm.reportById('rep_1')!.isDownvotedBy('down-2'), isTrue);
    });

    test('map vote switches and rolls back with both counts intact', () async {
      final service = _FakeReportService(
        mine: [_report(likedBy: const ['other'])],
        items: [_report(likedBy: const ['other'])],
      );
      final vm = MapViewModel(reportService: service);
      addTearDown(vm.dispose);
      await vm.loadReports();
      await vm.loadCommunityReports();
      final ok = await vm.toggleVote(
        vm.pinReports.single,
        ReportVote.downvote,
      );
      expect(ok, isTrue);
      expect(service.voteCalls.last, ('rep_1', ReportVote.downvote));
      expect(vm.reportById('rep_1')!.upvoteCount, 1);
      expect(vm.reportById('rep_1')!.downvoteCount, 1);
      expect(vm.reportById('rep_1')!.likedBy, ['other']);

      service.fail = true;
      final failed = await vm.toggleVote(
        vm.reportById('rep_1')!,
        ReportVote.upvote,
      );
      expect(failed, isFalse);
      // Rolled back to the downvote state from before the tap.
      expect(vm.reportById('rep_1')!.downvotedBy, ['user_a']);
      expect(vm.reportById('rep_1')!.downvoteCount, 1);
      expect(vm.reportById('rep_1')!.likedBy, ['other']);
    });
  });

  group('US-34 ward priority score', () {
    test('recent upvotes raise the score; stale upvotes do not', () {
      final now = DateTime.utc(2026, 12, 24, 12);
      final ms = now.millisecondsSinceEpoch;
      final plain = _report(
        id: 'plain',
        priority: ReportPriority.medium,
        likedBy: const ['a', 'b', 'c', 'd', 'e'],
      );
      final recent = _report(
        id: 'recent',
        priority: ReportPriority.medium,
        likedBy: const ['a', 'b'],
        upvoteTimes: [
          ms - const Duration(hours: 1).inMilliseconds,
          ms - const Duration(hours: 2).inMilliseconds,
        ],
      );
      final stale = _report(
        id: 'stale',
        priority: ReportPriority.medium,
        likedBy: const ['a', 'b'],
        upvoteTimes: [
          ms - const Duration(hours: 25).inMilliseconds,
          ms - const Duration(hours: 30).inMilliseconds,
        ],
      );
      expect(
        wardPriorityScore(recent, now),
        greaterThan(wardPriorityScore(plain, now)),
      );
      expect(
        wardPriorityScore(stale, now),
        lessThan(wardPriorityScore(plain, now)),
      );
    });

    test('downvotes never change the priority score or upvote sort', () {
      final now = DateTime.utc(2026, 12, 24, 12);
      final ms = now.millisecondsSinceEpoch;
      final clean = _report(
        id: 'clean',
        likedBy: const ['a', 'b'],
        upvoteTimes: [ms - const Duration(hours: 1).inMilliseconds],
      );
      final downvoted = _report(
        id: 'downvoted',
        likedBy: const ['a', 'b'],
        upvoteTimes: [ms - const Duration(hours: 1).inMilliseconds],
        downvotedBy: const ['d1', 'd2', 'd3'],
        downvoteCount: 3,
      );
      expect(wardPriorityScore(downvoted, now), wardPriorityScore(clean, now));
      expect(downvoted.downvoteCount, 3);
      expect(downvoted.upvoteCount, 2);
      expect(downvoted.upvoteVelocityAt(now), closeTo(1.0, 0.0001));

      final vm = WardTriageViewModel(onNewReportChime: () {});
      addTearDown(vm.dispose);
      vm.bindToWard(10);
      vm.ingestReports([
        _report(
          id: 'more-upvotes',
          likedBy: const ['a', 'b', 'c'],
          downvotedBy: const ['d1'],
          downvoteCount: 1,
          createdAt: DateTime.utc(2026, 12, 24, 8),
        ),
        _report(
          id: 'more-downvotes',
          likedBy: const ['a', 'b'],
          downvotedBy: const ['d1', 'd2', 'd3', 'd4'],
          downvoteCount: 4,
          createdAt: DateTime.utc(2026, 12, 24, 7),
        ),
      ]);
      vm.setSort(WardTriageSort.upvotes);
      expect(vm.filteredReports.map((r) => r.id).toList(), [
        'more-upvotes',
        'more-downvotes',
      ]);
    });

    test('priority sort puts velocity ahead and drops it after the window', () {
      final now = DateTime.now();
      final ms = now.millisecondsSinceEpoch;
      final vm = WardTriageViewModel(onNewReportChime: () {});
      addTearDown(vm.dispose);
      vm.bindToWard(10);
      vm.ingestReports([
        _report(
          id: 'plain',
          priority: ReportPriority.medium,
          likedBy: const ['a', 'b', 'c', 'd', 'e'],
          createdAt: DateTime.utc(2026, 12, 24, 8),
        ),
        _report(
          id: 'recent',
          priority: ReportPriority.medium,
          likedBy: const ['a', 'b'],
          upvoteTimes: [
            ms - const Duration(hours: 1).inMilliseconds,
            ms - const Duration(hours: 2).inMilliseconds,
          ],
          createdAt: DateTime.utc(2026, 12, 24, 7),
        ),
        _report(
          id: 'stale',
          priority: ReportPriority.medium,
          likedBy: const ['a', 'b'],
          upvoteTimes: [ms - const Duration(hours: 25).inMilliseconds],
          createdAt: DateTime.utc(2026, 12, 24, 9),
        ),
        _report(
          id: 'critical',
          priority: ReportPriority.critical,
          likedBy: const ['a'],
          createdAt: DateTime.utc(2026, 12, 24, 6),
        ),
      ]);
      vm.setSort(WardTriageSort.priority);
      expect(vm.filteredReports.map((r) => r.id).toList(), [
        'critical',
        'recent',
        'plain',
        'stale',
      ]);
    });
  });

  group('US-34 upvote widget and translations', () {
    testWidgets('NsUpvoteButton shows the count and toggles', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: NsUpvoteButton(
                key: const Key('test-upvote'),
                count: 12,
                upvoted: true,
                onTap: () => taps++,
              ),
            ),
          ),
        ),
      );
      expect(find.text('12'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
      await tester.tap(find.byKey(const Key('test-upvote')));
      expect(taps, 1);
      expect(
        find.byTooltip(EnglishStrings.instance.feedRemoveUpvote),
        findsOneWidget,
      );
    });

    testWidgets('NsDownvoteButton shows a downward arrow, count and toggles', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: NsDownvoteButton(
                key: const Key('test-downvote'),
                count: 4,
                downvoted: false,
                onTap: () => taps++,
              ),
            ),
          ),
        ),
      );
      expect(find.text('4'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_downward_rounded), findsOneWidget);
      expect(
        find.byTooltip(EnglishStrings.instance.feedDownvote),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('test-downvote')));
      expect(taps, 1);
    });

    testWidgets('FeedDetailSheet shows separate counts and both arrows', (
      tester,
    ) async {
      var upTaps = 0;
      var downTaps = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: FeedDetailSheet(
              report: _report(likedBy: const ['a'], downvotedBy: const ['b']),
              isMine: false,
              liveProfile: null,
              busy: false,
              upvoted: true,
              downvoted: false,
              onUpvote: () => upTaps++,
              onDownvote: () => downTaps++,
              onOpenPhoto: (_) {},
              onEdit: () {},
              onWithdraw: () {},
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('feed-detail-upvote')), findsOneWidget);
      expect(find.byKey(const Key('feed-detail-downvote')), findsOneWidget);
      expect(find.text('1 upvote'), findsOneWidget);
      expect(find.text('1 downvote'), findsOneWidget);
      expect(
        find.byIcon(Icons.arrow_upward_rounded),
        findsOneWidget,
      );
      expect(
        find.byIcon(Icons.arrow_downward_rounded),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('feed-detail-upvote')));
      await tester.tap(find.byKey(const Key('feed-detail-downvote')));
      expect(upTaps, 1);
      expect(downTaps, 1);
    });

    testWidgets('feed card shows the live count and removes an upvote', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final service = _FakeReportService(
        items: [
          SubmittedReport(
            id: 'rep_card',
            category: IssueCategory.pothole,
            description: 'Deep pothole outside the ward office.',
            createdAt: DateTime.now().subtract(const Duration(minutes: 8)),
            municipality: 'KMC',
            ward: 11,
            reporterId: 'user_b',
            authorName: 'Aarav Sharma',
            authorUsername: 'aarav_ktm',
            authorAvatarColor: 'sky',
            photoUrls: const ['https://example.com/pothole.jpg'],
            likedBy: const ['u1', 'u2', 'u3'],
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: FeedScreen(reportService: service),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('3'), findsOneWidget);
      await tester.tap(find.byKey(const Key('feed-card-upvote')));
      await tester.pumpAndSettle();
      expect(service.likeCalls, [('rep_card', false)]);
      expect(find.text('4'), findsOneWidget);

      await tester.tap(find.byKey(const Key('feed-card-upvote')));
      await tester.pumpAndSettle();
      expect(service.likeCalls.last, ('rep_card', true));
      expect(find.text('3'), findsOneWidget);

      // The down arrow is separate and never lowers the upvote count.
      expect(find.byKey(const Key('feed-card-downvote')), findsOneWidget);
      await tester.tap(find.byKey(const Key('feed-card-downvote')));
      await tester.pumpAndSettle();
      expect(service.voteCalls.last, ('rep_card', ReportVote.downvote));
      expect(find.text('3'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);

      // Tapping the active down arrow again removes the downvote.
      await tester.tap(find.byKey(const Key('feed-card-downvote')));
      await tester.pumpAndSettle();
      expect(service.voteCalls.last, ('rep_card', null));
      expect(
        find.descendant(
          of: find.byKey(const Key('feed-card-downvote')),
          matching: find.text('0'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('feed-card-downvote')),
          matching: find.byIcon(Icons.arrow_downward_rounded),
        ),
        findsOneWidget,
      );
    });

    test('English and Nepali upvote strings exist and differ', () {
      const en = EnglishStrings.instance;
      const ne = NepaliStrings.instance;
      final pairs = <(String, String)>[
        (en.feedUpvote, ne.feedUpvote),
        (en.feedRemoveUpvote, ne.feedRemoveUpvote),
        (en.feedUpvoteFailed, ne.feedUpvoteFailed),
        (en.feedUpvotesCount(1), ne.feedUpvotesCount(1)),
        (en.feedUpvotesCount(4), ne.feedUpvotesCount(4)),
        (en.feedDownvote, ne.feedDownvote),
        (en.feedRemoveDownvote, ne.feedRemoveDownvote),
        (en.feedVoteFailed, ne.feedVoteFailed),
        (en.feedDownvotesCount(1), ne.feedDownvotesCount(1)),
        (en.feedDownvotesCount(4), ne.feedDownvotesCount(4)),
      ];
      for (final (e, n) in pairs) {
        expect(e.isNotEmpty, isTrue);
        expect(n.isNotEmpty, isTrue);
        expect(e != n, isTrue);
      }
      expect(en.feedUpvotesCount(1), '1 upvote');
      expect(en.feedUpvotesCount(4), '4 upvotes');
      expect(en.feedDownvotesCount(1), '1 downvote');
      expect(en.feedDownvotesCount(4), '4 downvotes');
    });
  });
}
