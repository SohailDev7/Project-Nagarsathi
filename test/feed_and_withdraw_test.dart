import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/models/civic_report.dart';
import 'package:projectnagarsathi/models/issue_category.dart';
import 'package:projectnagarsathi/screens/feed_screen.dart';
import 'package:projectnagarsathi/services/report_service.dart';
import 'package:projectnagarsathi/theme/app_theme.dart';
import 'package:projectnagarsathi/widgets/ns_user_avatar.dart';

class _FakeFeedReportService extends ReportService {
  _FakeFeedReportService(this.items);

  final List<SubmittedReport> items;
  final String uid = 'user_a';
  final List<String> deletedIds = [];

  @override
  String? get currentUserId => uid;

  @override
  Future<List<SubmittedReport>> allReports({int limit = 60}) async =>
      List<SubmittedReport>.of(items);

  @override
  Future<SubmittedReport> withdrawReport(String id, {String? reason}) async {
    deletedIds.add(id);
    final index = items.indexWhere((item) => item.id == id);
    final withdrawn = index == -1 ? items.first : items[index];
    items.removeWhere((item) => item.id == id);
    return withdrawn.copyWith(
      status: SubmittedReport.statusCancelled,
      cancellationReason: reason,
      clearCancellationReason: reason == null,
    );
  }
}

void main() {
  testWidgets('FeedScreen shows all users reports and deletes on withdraw', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final service = _FakeFeedReportService([
      SubmittedReport(
        id: 'rep_mine',
        category: IssueCategory.pothole,
        description: 'Deep pothole near Patan Durbar Square.',
        createdAt: DateTime.now().subtract(const Duration(minutes: 10)),
        municipality: 'LMC',
        ward: 11,
        reporterId: 'user_a',
        authorName: 'Sohail',
        authorUsername: 'sohail',
        authorAvatarColor: 'forest',
      ),
      SubmittedReport(
        id: 'rep_other',
        category: IssueCategory.waste,
        description: 'Uncollected garbage bags beside New Road.',
        createdAt: DateTime.now().subtract(const Duration(hours: 2)),
        municipality: 'KMC',
        ward: 22,
        reporterId: 'user_b',
        authorName: 'Aarav Sharma',
        authorUsername: 'aarav_ktm',
        authorAvatarColor: 'sky',
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: FeedScreen(reportService: service),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Community feed'), findsOneWidget);
    expect(find.text('Feed'), findsOneWidget);
    expect(find.byType(NsUserAvatar), findsNWidgets(2));
    expect(find.byKey(const Key('feed-report-rep_mine')), findsOneWidget);
    expect(find.byKey(const Key('feed-report-rep_other')), findsOneWidget);
    expect(find.text('Aarav Sharma'), findsOneWidget);
    expect(find.text('@aarav_ktm'), findsOneWidget);

    // Filter to KMC only.
    await tester.tap(find.text('KMC'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('feed-report-rep_mine')), findsNothing);
    expect(find.byKey(const Key('feed-report-rep_other')), findsOneWidget);

    // Back to All, then open and withdraw own report.
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('feed-report-rep_mine')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Withdraw'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('report-withdraw-confirm')));
    await tester.pumpAndSettle();

    expect(service.deletedIds, ['rep_mine']);
    expect(find.byKey(const Key('feed-report-rep_mine')), findsNothing);
    expect(find.byKey(const Key('feed-report-rep_other')), findsOneWidget);
  });
}
