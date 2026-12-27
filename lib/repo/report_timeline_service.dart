import 'package:cloud_firestore/cloud_firestore.dart';

import '../model/report_progress.dart';
import '../model/report_timeline.dart';
import 'auth_service.dart';

/// Thrown when a report timeline cannot be read. The message is already
/// citizen-friendly, so screens can show it directly.
class ReportTimelineServiceFailure implements Exception {
  const ReportTimelineServiceFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Reads a citizen report and its status timeline from Firestore.
///
/// This service is read-only. The app never creates or updates a report or a
/// milestone; those writes belong to the trusted back end.
///
/// Field names are listed once below so a schema change is a one-line edit.
/// `title`, `category` and `status` are confirmed by the data export reader in
/// `functions/export_helpers.js`. The ward and timeline fields are not defined
/// anywhere in this repository yet.
class ReportTimelineService {
  const ReportTimelineService({this.firestore});

  /// Injectable for tests; defaults to the app-wide instance.
  final FirebaseFirestore? firestore;

  FirebaseFirestore get _db => firestore ?? FirebaseFirestore.instance;

  static bool get isConfigured => AuthService.isConfigured;

  static const reportsCollection = 'reports';
  static const timelineCollection = 'timeline';

  /// Confirmed by the data export reader.
  static const descriptionField = 'description';
  static const titleField = 'title';
  static const categoryField = 'category';
  static const statusField = 'status';

  /// Not defined in the repository yet — needs confirmation.
  static const wardField = 'ward';
  static const municipalityField = 'municipality';

  /// Not defined in the repository yet — needs confirmation.
  static const phaseField = 'phase';
  static const occurredAtField = 'occurredAt';
  static const officerField = 'officerDesignation';
  static const noteField = 'note';

  /// Loads `reports/{reportId}` and `reports/{reportId}/timeline`.
  ///
  /// Returns `null` when Firebase is not configured, the report document does
  /// not exist, or [reportId] is empty. A permission or network failure throws
  /// [ReportTimelineServiceFailure].
  Future<ReportTimeline?> loadTimeline(String reportId) async {
    final id = reportId.trim();
    if (id.isEmpty || !isConfigured) return null;

    try {
      final reportRef = _db.collection(reportsCollection).doc(id);
      final reportSnapshot = await reportRef.get();
      if (!reportSnapshot.exists) return null;

      final milestones = await _loadMilestones(reportRef);

      return timelineFromDocuments(
        reportId: reportSnapshot.id,
        report: reportSnapshot.data(),
        milestones: milestones,
      );
    } on FirebaseException catch (error) {
      throw ReportTimelineServiceFailure(_messageFor(error));
    } catch (_) {
      throw const ReportTimelineServiceFailure(
        'We could not load this report timeline. Check your connection and '
        'try again.',
      );
    }
  }

  /// Reads the milestone documents of [reportRef].
  ///
  /// The steps are a separate read from the report and may be refused while the
  /// report itself is readable. A refusal then gives an empty step list, so the
  /// screen still shows the report and its status instead of an error.
  Future<List<Map<String, dynamic>>> _loadMilestones(
    DocumentReference<Map<String, dynamic>> reportRef,
  ) async {
    try {
      final snapshot = await reportRef.collection(timelineCollection).get();
      return [for (final doc in snapshot.docs) doc.data()];
    } on FirebaseException catch (error) {
      if (error.code == 'permission-denied') return const [];
      rethrow;
    }
  }

  /// Converts raw Firestore maps into a [ReportTimeline].
  ///
  /// Kept free of Firebase calls so the conversion can be unit tested. Returns
  /// `null` when the report document is missing or [reportId] is empty.
  /// Milestones with an unknown phase or an unreadable date are dropped rather
  /// than shown with a guessed value.
  static ReportTimeline? timelineFromDocuments({
    required String reportId,
    Map<String, dynamic>? report,
    List<Map<String, dynamic>> milestones = const [],
  }) {
    final id = reportId.trim();
    if (id.isEmpty || report == null) return null;

    final parsed = <ReportMilestone>[];
    for (final doc in milestones) {
      final milestone = _milestoneFromMap(doc);
      if (milestone != null) parsed.add(milestone);
    }
    parsed.sort((a, b) => a.occurredAt.compareTo(b.occurredAt));

    final slaHoursRaw = report['slaHours'];
    final slaHours = slaHoursRaw is num && slaHoursRaw.toInt() > 0
        ? slaHoursRaw.toInt()
        : 48;

    return ReportTimeline(
      reportId: id,
      // The citizen writes the description, so it reads best as the heading.
      // Older records fall back to the stored title, then the category.
      title:
          _text(report[descriptionField]) ??
          _text(report[titleField]) ??
          _text(report[categoryField]) ??
          '',
      ward: _wardLabel(report),
      currentPhase:
          ReportPhase.tryFromKey(report[statusField]) ?? _furthestPhase(parsed),
      milestones: List.unmodifiable(parsed),
      rejectionReason: _text(report['rejectionReason']),
      rejectionNote: _text(report['rejectionNote']),
      reassignedFromWard: _wardNumber(report['reassignedFromWard']),
      transferNote: _text(report['transferNote']),
      progressNotes: ReportProgressNote.listFrom(report['progressNotes']),
      wardNumber: _wardNumber(report[wardField]),
      municipality: _text(report[municipalityField]),
      categoryKey: _text(report[categoryField]),
      desk: _text(report['desk']),
      submittedAt: _dateTime(report['createdAt']),
      slaHours: slaHours,
      slaExtendedUntil: _dateTime(report['slaExtendedUntil']),
      slaExtensionReason: _text(report['slaExtensionReason']),
    );
  }

  static ReportMilestone? _milestoneFromMap(Map<String, dynamic> data) {
    final phase = ReportPhase.tryFromKey(data[phaseField]);
    if (phase == null) return null;

    final occurredAt = _dateTime(data[occurredAtField]);
    if (occurredAt == null) return null;

    return ReportMilestone(
      phase: phase,
      occurredAt: occurredAt,
      officerDesignation: _text(data[officerField]) ?? '',
      note: _text(data[noteField]),
    );
  }

  /// The latest phase the recorded milestones reached, or `submitted`.
  static ReportPhase _furthestPhase(List<ReportMilestone> milestones) {
    var phase = ReportPhase.submitted;
    for (final milestone in milestones) {
      if (milestone.phase.index > phase.index) phase = milestone.phase;
    }
    return phase;
  }

  /// Builds a display label such as `KMC · Ward 16`, or an empty string when
  /// the report has no ward data.
  static String _wardLabel(Map<String, dynamic> report) {
    final municipality = _text(report[municipalityField]);
    final ward = _wardNumber(report[wardField]);

    if (ward == null) return municipality ?? '';
    if (municipality == null) return 'Ward $ward';
    return '$municipality · Ward $ward';
  }

  static int? _wardNumber(Object? value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  /// Returns a trimmed non-empty string, or `null` for any other value.
  static String? _text(Object? value) {
    if (value is! String) return null;
    final text = value.trim();
    return text.isEmpty ? null : text;
  }

  /// Accepts the timestamp shapes used across the project: a Firestore
  /// [Timestamp], a [DateTime], or an ISO-8601 string.
  static DateTime? _dateTime(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value.trim());
    return null;
  }

  static String _messageFor(FirebaseException error) {
    switch (error.code) {
      case 'permission-denied':
        return 'This report timeline is not available to your account.';
      case 'unavailable':
      case 'deadline-exceeded':
        return 'You are offline. Check your connection and try again.';
      case 'not-found':
        return 'This report could not be found.';
      default:
        return 'We could not load this report timeline. Please try again.';
    }
  }
}
