import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/constants/app_strings.dart';
import 'package:projectnagarsathi/constants/app_theme.dart';
import 'package:projectnagarsathi/constants/wards_catalog.dart';
import 'package:projectnagarsathi/model/report_timeline.dart';
import 'package:projectnagarsathi/model/ward_sla.dart';
import 'package:projectnagarsathi/repo/report_timeline_service.dart';
import 'package:projectnagarsathi/view/report_timeline_screen.dart';
import 'package:projectnagarsathi/widgets/ns_ward_accountability_card.dart';

class _StubTimelineService extends ReportTimelineService {
  _StubTimelineService(this.timeline);
  final ReportTimeline? timeline;

  @override
  Future<ReportTimeline?> loadTimeline(String reportId) async => timeline;
}

void main() {
  const en = EnglishStrings.instance;
  const ne = NepaliStrings.instance;

  group('US-29 Ward desk & SLA accountability', () {
    test('WardsCatalog.officeFor resolves ward office name and phone', () {
      final ward16 = WardsCatalog.officeFor(
        wardNumber: 16,
        municipality: 'Kathmandu Metropolitan City',
      );
      expect(ward16.officeName, 'Ward 16 Office, Kathmandu Metropolitan City');
      expect(ward16.contactPhone, '01-4351616');

      final fallback = WardsCatalog.officeFor(wardNumber: 99);
      expect(fallback.officeName, 'Ward 99 Office, Municipal Office');
      expect(fallback.contactPhone, WardsCatalog.defaultContactPhone);
    });

    test('ReportTimelineService parses ward, desk, and SLA extension fields', () {
      final createdAt = DateTime.utc(2026, 12, 10, 8, 0);
      final extendedUntil = DateTime.utc(2026, 12, 13, 8, 0);

      final timeline = ReportTimelineService.timelineFromDocuments(
        reportId: 'rep-29',
        report: {
          'description': 'Broken street light near chowk',
          'category': 'streetlight',
          'ward': 16,
          'municipality': 'Kathmandu Metropolitan City',
          'status': 'assigned',
          'createdAt': createdAt.toIso8601String(),
          'slaHours': 48,
          'slaExtendedUntil': extendedUntil.toIso8601String(),
          'slaExtensionReason': 'Awaiting high-mast pole crane.',
        },
      );

      expect(timeline, isNotNull);
      expect(timeline!.wardNumber, 16);
      expect(timeline.municipality, 'Kathmandu Metropolitan City');
      expect(timeline.categoryKey, 'streetlight');
      expect(timeline.submittedAt, createdAt);
      expect(timeline.slaHours, 48);
      expect(timeline.slaExtendedUntil, extendedUntil);
      expect(timeline.slaExtensionReason, 'Awaiting high-mast pole crane.');
    });

    test('WardSlaSummary computes remaining time, overdue, and extension', () {
      final submittedAt = DateTime.utc(2026, 12, 10, 10, 0);
      final timeline = ReportTimeline(
        reportId: 'rep-1',
        title: 'Overflowing bin',
        ward: 'KMC · Ward 16',
        wardNumber: 16,
        municipality: 'Kathmandu Metropolitan City',
        categoryKey: 'waste',
        currentPhase: ReportPhase.assigned,
        submittedAt: submittedAt,
      );

      final summary = WardSlaSummary.fromTimeline(timeline, en);
      expect(summary.wardOfficeName, 'Ward 16 Office, Kathmandu Metropolitan City');
      expect(summary.departmentDesk, en.deskSanitation);
      expect(summary.contactNumber, '01-4351616');
      expect(summary.slaHours, 48);
      expect(summary.isExtended, isFalse);

      final check12hLater = submittedAt.add(const Duration(hours: 12));
      final rem = summary.remainingAt(check12hLater);
      expect(rem, const Duration(hours: 36));
      expect(WardSlaSummary.formatCountdown(rem!, en), '1d 12h remaining');
      expect(summary.isOverdueAt(check12hLater), isFalse);

      final check50hLater = submittedAt.add(const Duration(hours: 50));
      expect(summary.isOverdueAt(check50hLater), isTrue);
      expect(
        WardSlaSummary.formatCountdown(summary.remainingAt(check50hLater)!, en),
        'Overdue by 2h',
      );
    });

    test('Nepali localization strings for US-29 are non-empty and distinct', () {
      final pairs = <(String, String)>[
        (en.wardAccountabilityTitle, ne.wardAccountabilityTitle),
        (en.wardOfficeLabel, ne.wardOfficeLabel),
        (en.departmentDeskLabel, ne.departmentDeskLabel),
        (en.contactOfficeLabel, ne.contactOfficeLabel),
        (en.slaWindowLabel, ne.slaWindowLabel),
        (en.slaWithinHours(48), ne.slaWithinHours(48)),
        (en.slaExtendedBadge, ne.slaExtendedBadge),
        (en.slaOnTrackBadge, ne.slaOnTrackBadge),
        (en.deskSanitation, ne.deskSanitation),
      ];
      for (final (e, n) in pairs) {
        expect(e, isNotEmpty);
        expect(n, isNotEmpty);
        expect(e != n, isTrue);
      }
    });

    testWidgets('NsWardAccountabilityCard renders desk, phone, SLA, and countdown', (
      tester,
    ) async {
      final submittedAt = DateTime.utc(2026, 12, 10, 10, 0);
      final fixedNow = submittedAt.add(const Duration(hours: 12));
      final timeline = ReportTimeline(
        reportId: 'rep-29',
        title: 'Blocked drainage',
        ward: 'KMC · Ward 16',
        wardNumber: 16,
        municipality: 'Kathmandu Metropolitan City',
        categoryKey: 'sewer',
        currentPhase: ReportPhase.assigned,
        submittedAt: submittedAt,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: NsWardAccountabilityCard(
              timeline: timeline,
              nowProvider: () => fixedNow,
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('ward-accountability-card')), findsOneWidget);
      expect(
        find.text('Ward 16 Office, Kathmandu Metropolitan City'),
        findsOneWidget,
      );
      expect(find.text('Drainage & Sewerage Desk'), findsOneWidget);
      expect(find.textContaining('01-4351616'), findsOneWidget);
      expect(find.text('Within 48 hours'), findsOneWidget);
      expect(find.text('1d 12h remaining'), findsOneWidget);
      expect(find.text('On track'), findsOneWidget);
    });

    testWidgets('NsWardAccountabilityCard shows SLA Extended badge and notice', (
      tester,
    ) async {
      final submittedAt = DateTime.utc(2026, 12, 10, 10, 0);
      final extendedUntil = submittedAt.add(const Duration(hours: 72));
      final fixedNow = submittedAt.add(const Duration(hours: 24));
      final timeline = ReportTimeline(
        reportId: 'rep-29-ext',
        title: 'Road cave-in',
        ward: 'KMC · Ward 10',
        wardNumber: 10,
        municipality: 'Kathmandu Metropolitan City',
        categoryKey: 'pothole',
        currentPhase: ReportPhase.inProgress,
        submittedAt: submittedAt,
        slaExtendedUntil: extendedUntil,
        slaExtensionReason: 'Awaiting asphalt crew availability.',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: NsWardAccountabilityCard(
              timeline: timeline,
              nowProvider: () => fixedNow,
            ),
          ),
        ),
      );

      expect(find.text('SLA Extended'), findsOneWidget);
      expect(
        find.text('Awaiting asphalt crew availability.'),
        findsOneWidget,
      );
      expect(find.text('Roads & Infrastructure Desk'), findsOneWidget);
      expect(find.text('2d remaining'), findsOneWidget);
    });

    testWidgets('ReportTimelineScreen displays Ward Accountability Card', (
      tester,
    ) async {
      final timeline = ReportTimeline(
        reportId: 'rep-screen',
        title: 'Overflowing bin',
        ward: 'KMC · Ward 16',
        wardNumber: 16,
        municipality: 'Kathmandu Metropolitan City',
        categoryKey: 'waste',
        currentPhase: ReportPhase.submitted,
        submittedAt: DateTime.now().subtract(const Duration(hours: 4)),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: ReportTimelineScreen(
            reportId: 'rep-screen',
            service: _StubTimelineService(timeline),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ward-accountability-card')), findsOneWidget);
      expect(find.text('Sanitation & Waste Desk'), findsOneWidget);
      expect(find.text('Within 48 hours'), findsOneWidget);
    });
  });
}
