import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/model/civic_report.dart';
import 'package:projectnagarsathi/model/issue_category.dart';
import 'package:projectnagarsathi/model/user_profile.dart';
import 'package:projectnagarsathi/view/feed_screen.dart';
import 'package:projectnagarsathi/repo/profile_service.dart';
import 'package:projectnagarsathi/repo/report_service.dart';
import 'package:projectnagarsathi/constants/app_theme.dart';

Future<void> _loadFonts() async {
  final loader = FontLoader('Nunito');
  for (final weight in [400, 600, 700, 800, 900]) {
    final file = File('assets/fonts/Nunito-$weight.ttf');
    loader.addFont(Future.value(ByteData.view(file.readAsBytesSync().buffer)));
  }
  await loader.load();

  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? r'C:\flutter';
  final icons = FontLoader('MaterialIcons')
    ..addFont(
      Future.value(
        ByteData.view(
          File(
            '$flutterRoot/bin/cache/artifacts/material_fonts/'
            'materialicons-regular.otf',
          ).readAsBytesSync().buffer,
        ),
      ),
    );
  await icons.load();
}

class _FakeFeedReportService extends ReportService {
  _FakeFeedReportService(this.items);

  final List<SubmittedReport> items;

  @override
  String? get currentUserId => 'user_a';

  @override
  Future<List<SubmittedReport>> allReports({int limit = 60}) async =>
      List<SubmittedReport>.of(items);
}

void main() {
  testWidgets('feed filters by area, ward, search and category', (
    tester,
  ) async {
    await _loadFonts();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() => ProfileService.instance.notifier.value = null);

    ProfileService.instance.notifier.value = const UserProfile(
      uid: 'user_a',
      displayName: 'Sohail',
      username: 'sohail',
      homeWard: 11,
      homeMunicipality: 'LMC',
    );

    final now = DateTime.now();
    final service = _FakeFeedReportService([
      SubmittedReport(
        id: 'rep_mine',
        category: IssueCategory.pothole,
        description: 'Deep pothole near Patan Durbar Square.',
        createdAt: now.subtract(const Duration(minutes: 10)),
        municipality: 'LMC',
        ward: 11,
        locationLabel: 'Patan Durbar Square',
        reporterId: 'user_a',
        authorName: 'Sohail',
        authorUsername: 'sohail',
      ),
      SubmittedReport(
        id: 'rep_other',
        category: IssueCategory.waste,
        description: 'Uncollected garbage bags beside New Road.',
        createdAt: now.subtract(const Duration(hours: 2)),
        municipality: 'KMC',
        ward: 22,
        locationLabel: 'New Road',
        reporterId: 'user_b',
        authorName: 'Aarav Sharma',
        authorUsername: 'aarav_ktm',
      ),
      SubmittedReport(
        id: 'rep_resolved',
        category: IssueCategory.streetlight,
        description: 'Street light dark for a week.',
        createdAt: now.subtract(const Duration(days: 1)),
        municipality: 'LMC',
        ward: 11,
        locationLabel: 'Jhamsikhel',
        reporterId: 'user_c',
        authorName: 'Nima Gurung',
        authorUsername: 'nima',
        status: SubmittedReport.statusResolved,
      ),
      // Extra KMC reports keep the filtered list scrollable so the collapse
      // behaviour can be exercised after narrowing the feed.
      for (var i = 1; i <= 4; i++)
        SubmittedReport(
          id: 'rep_kmc_$i',
          category: i.isEven
              ? IssueCategory.streetlight
              : IssueCategory.pothole,
          description: 'KMC road issue number $i.',
          createdAt: now.subtract(Duration(hours: 3 + i)),
          municipality: 'KMC',
          ward: 22,
          locationLabel: 'Kathmandu',
          reporterId: 'user_b',
          authorName: 'Aarav Sharma',
          authorUsername: 'aarav_ktm',
        ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: FeedScreen(reportService: service),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('feed-report-rep_mine')), findsOneWidget);
    expect(find.byKey(const Key('feed-report-rep_other')), findsOneWidget);
    expect(find.text('My ward 11'), findsOneWidget);

    // Search narrows the feed, and closing search restores it.
    await tester.tap(find.byIcon(Icons.search_rounded));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'garbage');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('feed-report-rep_mine')), findsNothing);
    expect(find.byKey(const Key('feed-report-rep_other')), findsOneWidget);
    await tester.tap(find.byTooltip('Clear search').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('feed-report-rep_mine')), findsOneWidget);

    // Category sheet filters to one category, then Clear filters resets it.
    await tester.tap(find.text('Category'));
    await tester.pumpAndSettle();
    // Categories have two levels: pick the parent group, then the subcategory.
    await tester.tap(find.text('Sanitation'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Waste').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('feed-report-rep_other')), findsOneWidget);
    expect(find.byKey(const Key('feed-report-rep_mine')), findsNothing);
    await tester.tap(find.byTooltip('Clear filters'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('feed-report-rep_mine')), findsOneWidget);

    // My ward is a narrowing toggle, not a competing area choice.
    await tester.tap(find.text('My ward 11'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('feed-report-rep_mine')), findsOneWidget);
    expect(find.byKey(const Key('feed-report-rep_other')), findsNothing);

    // Choosing KMC drops the contradictory My ward narrowing.
    await tester.tap(find.text('KMC'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('feed-report-rep_other')), findsOneWidget);
    expect(find.byKey(const Key('feed-report-rep_mine')), findsNothing);

    // The filter panel collapses after scrolling, keeping a compact summary.
    await tester.drag(find.byType(ListView), const Offset(0, -320));
    await tester.pumpAndSettle();
    expect(find.text('Near me'), findsNothing);
    expect(find.byIcon(Icons.expand_more_rounded), findsOneWidget);
    expect(find.text('KMC'), findsOneWidget);
  });
}
