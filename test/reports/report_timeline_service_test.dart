import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectnagarsathi/model/report_timeline.dart';
import 'package:projectnagarsathi/repo/report_timeline_service.dart';

void main() {
  group('ReportPhase', () {
    test('maps stored keys and rejects unknown values', () {
      expect(ReportPhase.tryFromKey('submitted'), ReportPhase.submitted);
      expect(ReportPhase.tryFromKey('assigned'), ReportPhase.assigned);
      expect(ReportPhase.tryFromKey('IN_PROGRESS'), ReportPhase.inProgress);
      expect(ReportPhase.tryFromKey('resolved'), ReportPhase.resolved);
      expect(ReportPhase.tryFromKey('closed'), isNull);
      expect(ReportPhase.tryFromKey(null), isNull);
      expect(ReportPhase.tryFromKey(3), isNull);
    });

    test('fromKey falls back to submitted', () {
      expect(ReportPhase.fromKey('closed'), ReportPhase.submitted);
    });
  });

  group('ReportTimeline helpers', () {
    final submitted = DateTime(2026, 12, 1, 9, 30);
    final assigned = DateTime(2026, 12, 2, 11, 15);

    final timeline = ReportTimeline(
      reportId: 'rep-1',
      title: 'Overflowing bin',
      ward: 'KMC · Ward 16',
      currentPhase: ReportPhase.assigned,
      milestones: [
        ReportMilestone(
          phase: ReportPhase.submitted,
          occurredAt: submitted,
          officerDesignation: 'Citizen',
        ),
        ReportMilestone(
          phase: ReportPhase.assigned,
          occurredAt: assigned,
          officerDesignation: 'Ward Officer',
        ),
      ],
    );

    test('finds a milestone by phase', () {
      expect(timeline.milestoneFor(ReportPhase.assigned)?.occurredAt, assigned);
      expect(timeline.milestoneFor(ReportPhase.resolved), isNull);
    });

    test('reports reached phases and resolution', () {
      expect(timeline.isReached(ReportPhase.submitted), isTrue);
      expect(timeline.isReached(ReportPhase.assigned), isTrue);
      expect(timeline.isReached(ReportPhase.inProgress), isFalse);
      expect(timeline.isResolved, isFalse);
    });
  });

  group('ReportTimelineService.timelineFromDocuments', () {
    Map<String, dynamic> report({
      Object? description,
      Object? title = 'Overflowing bin',
      Object? category,
      Object? status,
      Object? ward = 16,
      Object? municipality = 'KMC',
    }) {
      return {
        'description': ?description,
        'title': ?title,
        'category': ?category,
        'status': ?status,
        'ward': ?ward,
        'municipality': ?municipality,
      };
    }

    test('builds a timeline from report and milestone maps', () {
      final timeline = ReportTimelineService.timelineFromDocuments(
        reportId: 'rep-1',
        report: report(status: 'resolved'),
        milestones: [
          {
            'phase': 'submitted',
            'occurredAt': '2026-12-01T09:30:00.000Z',
            'officerDesignation': 'Citizen',
          },
          {
            'phase': 'assigned',
            'occurredAt': Timestamp.fromDate(DateTime(2026, 12, 2, 11, 15)),
            'officerDesignation': 'Ward Officer',
            'note': 'Assigned to the Sanitation team.',
          },
          {
            'phase': 'in_progress',
            'occurredAt': DateTime(2026, 12, 3, 8),
            'officerDesignation': 'Sanitation Lead',
          },
          {
            'phase': 'resolved',
            'occurredAt': '2026-12-05T15:45:00.000Z',
            'officerDesignation': 'Ward Officer',
          },
        ],
      );

      expect(timeline, isNotNull);
      expect(timeline!.reportId, 'rep-1');
      expect(timeline.title, 'Overflowing bin');
      expect(timeline.ward, 'KMC · Ward 16');
      expect(timeline.currentPhase, ReportPhase.resolved);
      expect(timeline.isResolved, isTrue);
      expect(timeline.milestones, hasLength(4));
      expect(timeline.milestones.map((m) => m.phase), [
        ReportPhase.submitted,
        ReportPhase.assigned,
        ReportPhase.inProgress,
        ReportPhase.resolved,
      ]);
      expect(
        timeline.milestoneFor(ReportPhase.assigned)?.note,
        'Assigned to the Sanitation team.',
      );
      expect(timeline.milestones[0].occurredAt.isUtc, isTrue);
    });

    test('sorts milestones by date and drops unreadable dates', () {
      final timeline = ReportTimelineService.timelineFromDocuments(
        reportId: 'rep-2',
        report: report(),
        milestones: [
          {
            'phase': 'assigned',
            'occurredAt': DateTime(2026, 12, 4, 10),
            'officerDesignation': 'Ward Officer',
          },
          {
            'phase': 'submitted',
            'occurredAt': DateTime(2026, 12, 1, 10),
            'officerDesignation': 'Citizen',
          },
          {
            'phase': 'resolved',
            'occurredAt': 'not a date',
            'officerDesignation': 'Ward Officer',
          },
          {
            'phase': 'resolved',
            'occurredAt': null,
            'officerDesignation': 'Ward Officer',
          },
        ],
      );

      expect(timeline!.milestones, hasLength(2));
      expect(timeline.milestones.first.phase, ReportPhase.submitted);
      expect(timeline.milestones.last.phase, ReportPhase.assigned);
      expect(timeline.milestoneFor(ReportPhase.resolved), isNull);
    });

    test('skips milestones with an invalid or missing phase', () {
      final timeline = ReportTimelineService.timelineFromDocuments(
        reportId: 'rep-3',
        report: report(),
        milestones: [
          {
            'phase': 'closed',
            'occurredAt': DateTime(2026, 12, 1),
            'officerDesignation': 'Ward Officer',
          },
          {'occurredAt': DateTime(2026, 12, 1)},
          {
            'phase': 'submitted',
            'occurredAt': DateTime(2026, 12, 1),
            'officerDesignation': 'Citizen',
          },
        ],
      );

      expect(timeline!.milestones, hasLength(1));
      expect(timeline.milestones.single.phase, ReportPhase.submitted);
    });

    test(
      'derives the current phase from milestones when status is unknown',
      () {
        final timeline = ReportTimelineService.timelineFromDocuments(
          reportId: 'rep-4',
          report: report(status: 'reported'),
          milestones: [
            {
              'phase': 'submitted',
              'occurredAt': DateTime(2026, 12, 1),
              'officerDesignation': 'Citizen',
            },
            {
              'phase': 'in_progress',
              'occurredAt': DateTime(2026, 12, 2),
              'officerDesignation': 'Sanitation Lead',
            },
          ],
        );

        expect(timeline!.currentPhase, ReportPhase.inProgress);
      },
    );

    test('falls back to submitted when nothing is recorded', () {
      final timeline = ReportTimelineService.timelineFromDocuments(
        reportId: 'rep-5',
        report: report(title: null, ward: null, municipality: null),
      );

      expect(timeline, isNotNull);
      expect(timeline!.title, '');
      expect(timeline.ward, '');
      expect(timeline.currentPhase, ReportPhase.submitted);
      expect(timeline.milestones, isEmpty);
    });

    test('prefers the description over the title', () {
      final timeline = ReportTimelineService.timelineFromDocuments(
        reportId: 'rep-desc',
        report: report(
          description: 'Waste near Navodit College',
          title: 'Waste',
        ),
      );

      expect(timeline!.title, 'Waste near Navodit College');
    });

    test('uses the category when the title is missing', () {
      final timeline = ReportTimelineService.timelineFromDocuments(
        reportId: 'rep-6',
        report: report(title: '   ', category: 'Sanitation'),
      );

      expect(timeline!.title, 'Sanitation');
    });

    test('handles ward values of different shapes', () {
      final numeric = ReportTimelineService.timelineFromDocuments(
        reportId: 'rep-7',
        report: report(ward: 4, municipality: null),
      );
      final text = ReportTimelineService.timelineFromDocuments(
        reportId: 'rep-8',
        report: report(ward: ' 5 ', municipality: 'LMC'),
      );
      final invalid = ReportTimelineService.timelineFromDocuments(
        reportId: 'rep-9',
        report: report(ward: 'sixteen', municipality: 'KMC'),
      );

      expect(numeric!.ward, 'Ward 4');
      expect(text!.ward, 'LMC · Ward 5');
      expect(invalid!.ward, 'KMC');
    });

    test('treats missing milestone fields as empty, never as errors', () {
      final timeline = ReportTimelineService.timelineFromDocuments(
        reportId: 'rep-10',
        report: report(),
        milestones: [
          {'phase': 'submitted', 'occurredAt': DateTime(2026, 12, 1)},
          {
            'phase': 'assigned',
            'occurredAt': DateTime(2026, 12, 2),
            'officerDesignation': '   ',
            'note': '   ',
          },
        ],
      );

      expect(timeline!.milestones, hasLength(2));
      expect(timeline.milestones.first.officerDesignation, '');
      expect(timeline.milestones.first.hasOfficer, isFalse);
      expect(timeline.milestones.last.hasNote, isFalse);
    });

    test('keeps the first resolution and adds a second after re-open', () {
      final first = DateTime(2026, 12, 2, 10);
      final reopened = DateTime(2026, 12, 3, 10);
      final second = DateTime(2026, 12, 4, 10);
      final timeline = ReportTimelineService.timelineFromDocuments(
        reportId: 'rep-reopen',
        report: {
          ...report(status: 'resolved'),
          'reopenedAt': reopened,
          'reopenExplanation': 'Pothole is still open.',
          'firstResolvedAt': first,
          'resolvedAt': second,
          'resolutionNote': 'Filled with concrete.',
        },
        milestones: [
          {
            'phase': 'submitted',
            'occurredAt': DateTime(2026, 12, 1),
            'officerDesignation': 'Citizen',
          },
          {
            'phase': 'resolved',
            'occurredAt': first,
            'officerDesignation': 'Ward Officer',
          },
          {
            'phase': 'resolved_reopened',
            'occurredAt': second,
            'officerDesignation': 'Ward Officer',
            'cycle': 2,
            'note': 'Filled with concrete.',
          },
        ],
      );

      expect(
        timeline!.milestoneFor(ReportPhase.resolved, cycle: 1)?.occurredAt,
        first,
      );
      expect(
        timeline.milestoneFor(ReportPhase.resolved, cycle: 2)?.occurredAt,
        second,
      );
      expect(
        timeline.milestoneFor(ReportPhase.reopened, cycle: 2)?.occurredAt,
        reopened,
      );
      expect(timeline.hasReopenHistory, isTrue);
    });

    test('returns null for a missing report or empty id', () {
      expect(ReportTimelineService.timelineFromDocuments(reportId: 'rep-11'), isNull);
      expect(
        ReportTimelineService.timelineFromDocuments(reportId: '  ', report: report()),
        isNull,
      );
    });
  });
}
