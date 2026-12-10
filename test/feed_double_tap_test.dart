import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/models/civic_report.dart';
import 'package:projectnagarsathi/models/issue_category.dart';
import 'package:projectnagarsathi/screens/feed_screen.dart';
import 'package:projectnagarsathi/services/report_service.dart';
import 'package:projectnagarsathi/theme/app_theme.dart';

class _FakeLikeReportService extends ReportService {
  _FakeLikeReportService(this.items);

  final List<SubmittedReport> items;
  final List<(String id, bool liked)> likeCalls = [];

  @override
  String? get currentUserId => 'user_a';

  @override
  Future<List<SubmittedReport>> allReports({int limit = 60}) async =>
      List<SubmittedReport>.of(items);

  @override
  Future<void> setLiked(String reportId, {required bool liked}) async {
    likeCalls.add((reportId, liked));
  }
}

void main() {
  testWidgets('double tapping a photo likes the report', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final service = _FakeLikeReportService([
      SubmittedReport(
        id: 'rep_photo',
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
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: FeedScreen(reportService: service),
      ),
    );
    await tester.pumpAndSettle();

    final media = find.byKey(const Key('feed-media-rep_photo'));
    expect(media, findsOneWidget);

    await tester.tap(media);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(media);
    await tester.pumpAndSettle();

    expect(service.likeCalls, [('rep_photo', false)]);
  });
}
