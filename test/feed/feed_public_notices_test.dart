import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/constants/app_theme.dart';
import 'package:projectnagarsathi/model/civic_report.dart';
import 'package:projectnagarsathi/model/issue_category.dart';
import 'package:projectnagarsathi/model/report_progress.dart';
import 'package:projectnagarsathi/widgets/feed_detail_sheet.dart';
import 'package:projectnagarsathi/widgets/ns_ward_notice_card.dart';

void main() {
  SubmittedReport makeReport({
    String status = SubmittedReport.statusUnderReview,
    List<ReportProgressNote> progressNotes = const [],
    DateTime? slaExtendedUntil,
    String? slaExtensionReason,
  }) {
    return SubmittedReport(
      id: 'rep-feed-1',
      category: IssueCategory.fromStoredKey('pothole'),
      description: 'Large pothole near Patan Durbar entrance.',
      createdAt: DateTime.utc(2026, 12, 10, 9, 0),
      ward: 12,
      municipality: 'kmc',
      status: status,
      progressNotes: progressNotes,
      slaHours: 48,
      slaExtendedUntil: slaExtendedUntil,
      slaExtensionReason: slaExtensionReason,
    );
  }

  group('SubmittedReport SLA and public notices serialization', () {
    test('round-trips progressNotes and SLA fields through JSON', () {
      final extendedUntil = DateTime.utc(2026, 12, 14, 9, 0);
      final note = ReportProgressNote(
        id: 'pn-1',
        body: 'Crew dispatched to inspect.',
        createdAt: DateTime.utc(2026, 12, 11, 10, 30),
        author: 'Ward Officer',
      );
      final report = makeReport(
        progressNotes: [note],
        slaExtendedUntil: extendedUntil,
        slaExtensionReason: 'Waiting for asphalt truck.',
      );

      final json = report.toJson();
      final decoded = SubmittedReport.tryFromJson(json);

      expect(decoded, isNotNull);
      expect(decoded!.isSlaExtended, isTrue);
      expect(decoded.slaHours, 48);
      expect(decoded.slaExtendedUntil, extendedUntil);
      expect(decoded.slaExtensionReason, 'Waiting for asphalt truck.');
      expect(decoded.progressNotes, hasLength(1));
      expect(decoded.progressNotes.single.body, 'Crew dispatched to inspect.');
      expect(decoded.hasWardAcknowledgement, isTrue);
    });
  });

  group('Highlighted ward notices in Feed', () {
    testWidgets('renders acknowledgement banner, SLA extension, and official notice in light and dark mode', (
      tester,
    ) async {
      final report = makeReport(
        status: SubmittedReport.statusAccepted,
        slaExtendedUntil: DateTime.utc(2026, 12, 14, 9, 0),
        slaExtensionReason: 'Awaiting heavy roller dispatch.',
        progressNotes: [
          ReportProgressNote(
            id: 'note-1',
            body: 'Ward team acknowledged and scheduled repair.',
            createdAt: DateTime.utc(2026, 12, 11, 8, 15),
            author: 'Ward 12 Desk',
          ),
        ],
      );

      for (final brightness in [Brightness.light, Brightness.dark]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(brightness: brightness),
            home: Scaffold(
              body: Column(
                children: [
                  NsWardAcknowledgementBanner(report: report),
                  NsSlaExtensionNoticeCard(
                    reason: report.slaExtensionReason!,
                    extendedUntil: report.slaExtendedUntil,
                  ),
                  NsOfficialNoticeCard(note: report.progressNotes.first),
                ],
              ),
            ),
          ),
        );

        expect(find.byKey(const Key('ward-acknowledgement-banner')), findsOneWidget);
        expect(find.textContaining('Ward 12 has acknowledged'), findsOneWidget);
        expect(find.byKey(const Key('sla-extension-notice')), findsOneWidget);
        expect(find.text('Awaiting heavy roller dispatch.'), findsOneWidget);
        expect(find.text('OFFICIAL NOTICE'), findsOneWidget);
        expect(
          find.text('Ward team acknowledged and scheduled repair.'),
          findsOneWidget,
        );
      }
    });

    testWidgets('FeedDetailSheet shows ward notice preview and opens timeline', (
      tester,
    ) async {
      var openedTimeline = false;
      final report = makeReport(
        status: SubmittedReport.statusUnderReview,
        progressNotes: [
          ReportProgressNote(
            id: 'note-2',
            body: 'Engineer assigned for site survey.',
            createdAt: DateTime.utc(2026, 12, 11, 12, 0),
            author: 'Ward 12 Office',
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: FeedDetailSheet(
              report: report,
              isMine: false,
              liveProfile: null,
              busy: false,
              onOpenPhoto: (_) {},
              onEdit: () {},
              onWithdraw: () {},
              onOpenTimeline: () => openedTimeline = true,
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('ward-acknowledgement-banner')), findsOneWidget);
      expect(find.text('Engineer assigned for site survey.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('feed-detail-more')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('feed-detail-open-timeline')), findsOneWidget);

      await tester.tap(find.byKey(const Key('feed-detail-open-timeline')));
      await tester.pumpAndSettle();
      expect(openedTimeline, isTrue);
    });
  });
}
