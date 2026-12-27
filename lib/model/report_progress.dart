import 'issue_category.dart';

/// A maintenance team a ward office can hand a report to (US-32).
///
/// [key] is written to the report document, so it must never change. [label]
/// is what the officer sees in the assignment sheet.
class MaintenanceTeam {
  const MaintenanceTeam(this.key, this.label);

  final String key;
  final String label;

  static const roads = MaintenanceTeam('roads', 'Roads maintenance team');
  static const sanitation = MaintenanceTeam(
    'sanitation',
    'Sanitation maintenance team',
  );
  static const electricity = MaintenanceTeam(
    'electricity',
    'Electricity maintenance team',
  );
  static const water = MaintenanceTeam('water', 'Water maintenance team');
  static const drainage = MaintenanceTeam('drainage', 'Drainage maintenance team');
  static const parks = MaintenanceTeam('parks', 'Parks maintenance team');
  static const general = MaintenanceTeam('general', 'General works team');

  /// Every team a ward can pick from.
  static const values = <MaintenanceTeam>[
    roads,
    sanitation,
    electricity,
    water,
    drainage,
    parks,
    general,
  ];

  /// Reads a stored key, or null for a missing or unknown one.
  static MaintenanceTeam? tryFromKey(Object? value) {
    if (value is! String) return null;
    final key = value.trim().toLowerCase();
    for (final team in values) {
      if (team.key == key) return team;
    }
    return null;
  }

  /// Teams sorted for [category]: the desk that owns the category comes first.
  static List<MaintenanceTeam> forCategory(IssueCategory category) {
    final first = tryFromKey(category.desk) ?? general;
    return [
      first,
      for (final team in values)
        if (team.key != first.key) team,
    ];
  }
}

/// One public progress note a ward officer posts on a report (US-32).
///
/// The notes live on the report document in `progressNotes`, so a citizen reads
/// them with the report or its timeline. Internal notes are stored apart, in
/// the staff-only `internal_notes` subcollection.
class ReportProgressNote {
  const ReportProgressNote({
    required this.id,
    required this.body,
    required this.createdAt,
    this.author = '',
  });

  final String id;
  final String body;
  final DateTime createdAt;

  /// Name or role of the officer who wrote the note, when stored.
  final String author;

  bool get hasAuthor => author.trim().isNotEmpty;

  Map<String, Object?> toMap() => {
    'id': id,
    'body': body,
    'createdAt': createdAt.toUtc().toIso8601String(),
    if (hasAuthor) 'author': author.trim(),
  };

  /// Reads one stored note map, or null when it has no readable body.
  static ReportProgressNote? tryFromMap(Object? raw, {String? fallbackId}) {
    if (raw is! Map) return null;
    final body = raw['body'];
    if (body is! String || body.trim().isEmpty) return null;
    final createdAt = raw['createdAt'];
    final author = raw['author'];
    return ReportProgressNote(
      id: switch (raw['id']) {
        final String value when value.trim().isNotEmpty => value.trim(),
        _ => fallbackId ?? body.trim(),
      },
      body: body.trim(),
      createdAt: createdAt is DateTime
          ? createdAt
          : DateTime.tryParse('$createdAt')?.toUtc() ??
                DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      author: author is String ? author.trim() : '',
    );
  }

  /// Reads a stored list of notes, newest first.
  static List<ReportProgressNote> listFrom(Object? raw) {
    if (raw is! List) return const [];
    final notes = <ReportProgressNote>[
      for (final value in raw) ?tryFromMap(value),
    ];
    notes.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return notes;
  }
}

/// Shortest progress note a ward officer may post.
const int kMinProgressNoteLength = 5;

/// Longest progress note a ward officer may post.
const int kMaxProgressNoteLength = 280;

/// Shortest name accepted for a named field worker.
const int kMinFieldWorkerNameLength = 2;
