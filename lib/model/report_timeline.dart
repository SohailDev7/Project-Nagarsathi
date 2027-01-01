import 'report_progress.dart';

/// The stages a citizen's report moves through.
///
/// The declaration order is the lifecycle order, so a phase is reached when its
/// [index] is not greater than the current phase's index. `reopened` and
/// `reinspected` come after the first resolution.
enum ReportPhase {
  submitted('submitted'),
  assigned('assigned'),
  inProgress('in_progress'),
  resolved('resolved'),
  reopened('reopened'),
  reinspected('reinspected');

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
    this.cycle = 1,
  });

  /// The stage this milestone records.
  final ReportPhase phase;

  /// Lifecycle round: 1 for the first report, 2 for the re-opened report.
  final int cycle;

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
    this.rejectionReason,
    this.rejectionNote,
    this.reassignedFromWard,
    this.transferNote,
    this.progressNotes = const [],
    this.wardNumber,
    this.municipality,
    this.categoryKey,
    this.desk,
    this.submittedAt,
    this.slaHours = 48,
    this.slaExtendedUntil,
    this.slaExtensionReason,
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

  /// Wire value of the reason the ward rejected the report, when rejected.
  final String? rejectionReason;

  /// Optional note the ward added to the rejection.
  final String? rejectionNote;

  /// Ward the report came from when another ward moved it, when moved.
  final int? reassignedFromWard;

  /// Note the ward wrote when it moved the report, when moved.
  final String? transferNote;

  /// Public progress notes the ward posted, newest first (US-32).
  final List<ReportProgressNote> progressNotes;

  /// Numeric ward identifier when present on the report document (US-29).
  final int? wardNumber;

  /// Municipality name when present on the report document (US-29).
  final String? municipality;

  /// Issue category key used to resolve the handling department desk (US-29).
  final String? categoryKey;

  /// Explicit department desk key when stored on the report document (US-29).
  final String? desk;

  /// When the report was created, used as the SLA clock start (US-29).
  final DateTime? submittedAt;

  /// Standard SLA response window in hours, defaulting to 48 hours (US-29).
  final int slaHours;

  /// Extended SLA deadline when an officer issued a formal extension (US-29).
  final DateTime? slaExtendedUntil;

  /// Formal extension notice provided by the ward officer (US-29).
  final String? slaExtensionReason;

  /// The ward posted at least one public update.
  bool get hasProgressNotes => progressNotes.isNotEmpty;

  /// The ward refused this report.
  bool get hasRejection =>
      rejectionReason != null && rejectionReason!.trim().isNotEmpty;

  /// Another ward moved this report here.
  bool get wasReassigned => reassignedFromWard != null;

  /// The ward's note when it moved the report here, or null.
  String? get transferMessage {
    final note = transferNote?.trim();
    return note == null || note.isEmpty ? null : note;
  }

  /// The ward's note on a rejection, or null.
  String? get rejectionMessage {
    final note = rejectionNote?.trim();
    return note == null || note.isEmpty ? null : note;
  }

  /// The milestone for [phase] in [cycle], or null when none is recorded.
  ReportMilestone? milestoneFor(ReportPhase phase, {int cycle = 1}) {
    for (final milestone in milestones) {
      if (milestone.phase == phase && milestone.cycle == cycle) {
        return milestone;
      }
    }
    return null;
  }

  /// True once the citizen re-opened this report.
  bool get hasReopenHistory =>
      currentPhase.index >= ReportPhase.reopened.index ||
      milestones.any((milestone) => milestone.phase == ReportPhase.reopened);

  /// True when [phase] is the current phase or an earlier one.
  bool isReached(ReportPhase phase) => phase.index <= currentPhase.index;

  bool get isResolved => currentPhase == ReportPhase.resolved;
}
