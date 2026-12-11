/// The four stages a citizen's report moves through.
///
/// The declaration order is the lifecycle order, so a phase is reached when its
/// [index] is not greater than the current phase's index.
enum ReportPhase {
  submitted('submitted'),
  assigned('assigned'),
  inProgress('in_progress'),
  resolved('resolved');

  const ReportPhase(this.key);

  /// Stable value used for persistence and audit entries.
  final String key;

  /// Reads a stored key, returning null for missing or unknown values.
  static ReportPhase? tryFromKey(Object? value) {
    if (value is! String) return null;
    final key = value.trim().toLowerCase();
    for (final phase in values) {
      if (phase.key == key) return phase;
    }
    return null;
  }

  /// Reads a stored key, falling back to the first phase for unknown values.
  static ReportPhase fromKey(Object? value) =>
      tryFromKey(value) ?? ReportPhase.submitted;
}

/// One dated step in a report's timeline.
class ReportMilestone {
  const ReportMilestone({
    required this.phase,
    required this.occurredAt,
    required this.officerDesignation,
    this.note,
  });

  /// The stage this milestone records.
  final ReportPhase phase;

  /// Exact moment the stage started, shown as date and time.
  final DateTime occurredAt;

  /// Designation of the officer who handled this stage, e.g. `Ward Officer`.
  final String officerDesignation;

  /// Optional short remark about what happened at this stage.
  final String? note;

  bool get hasNote => note != null && note!.trim().isNotEmpty;

  bool get hasOfficer => officerDesignation.trim().isNotEmpty;
}

/// The live status timeline of one citizen report.
///
/// Only the fields the timeline screen needs are kept here. Reading the data
/// from Firestore belongs to the service layer, not to this model.
class ReportTimeline {
  const ReportTimeline({
    required this.reportId,
    required this.title,
    required this.ward,
    required this.currentPhase,
    this.milestones = const [],
  });

  final String reportId;

  /// Short report title, e.g. `Overflowing bin`.
  final String title;

  /// Display label for the ward the report belongs to, e.g. `KMC · Ward 16`.
  final String ward;

  /// The furthest phase the report has reached.
  final ReportPhase currentPhase;

  /// Dated steps recorded so far, in lifecycle order.
  final List<ReportMilestone> milestones;

  /// The milestone for [phase], or null when that stage has no entry yet.
  ReportMilestone? milestoneFor(ReportPhase phase) {
    for (final milestone in milestones) {
      if (milestone.phase == phase) return milestone;
    }
    return null;
  }

  /// True when [phase] is the current phase or an earlier one.
  bool isReached(ReportPhase phase) => phase.index <= currentPhase.index;

  bool get isResolved => currentPhase == ReportPhase.resolved;
}
