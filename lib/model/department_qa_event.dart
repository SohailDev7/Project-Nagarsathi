import 'package:cloud_firestore/cloud_firestore.dart';

/// One dispute step logged by the trusted worker in `department_qa`:
/// `reopened`, `responded`, `reinspection_scheduled`, `escalated` or
/// `resolved_after_dispute`. The admin console reads these rows as the
/// department quality assurance metrics.
class DepartmentQaEvent {
  const DepartmentQaEvent({
    required this.id,
    required this.reportId,
    required this.event,
    required this.department,
    required this.category,
    required this.ward,
    required this.municipality,
    required this.trackingCode,
    required this.actorEmail,
    required this.createdAt,
    this.responseHours,
    this.answeredWithinWindow,
  });

  final String id;
  final String reportId;
  final String event;

  /// Ward desk that owns the report: `roads`, `sanitation`, `electricity`, etc.
  final String department;
  final String category;
  final int ward;
  final String municipality;
  final String trackingCode;
  final String actorEmail;
  final DateTime? createdAt;

  /// Hours between the citizen re-opening the report and this action.
  final double? responseHours;

  /// True when the ward answered inside the 24-hour dispute window.
  final bool? answeredWithinWindow;

  String get eventLabel => switch (event) {
    'reopened' => 'Re-opened by citizen',
    'responded' => 'Officer replied',
    'reinspection_scheduled' => 'Re-inspection scheduled',
    'escalated' => 'Escalated',
    'resolved_after_dispute' => 'Closed after dispute',
    _ => 'Dispute event',
  };

  static DepartmentQaEvent? tryFromMap(String id, Map<String, dynamic> raw) {
    final reportId = (raw['reportId'] as String?)?.trim() ?? '';
    final event = (raw['event'] as String?)?.trim() ?? '';
    if (reportId.isEmpty || event.isEmpty) return null;
    final wardRaw = raw['ward'];
    final hoursRaw = raw['responseHours'];
    return DepartmentQaEvent(
      id: id,
      reportId: reportId,
      event: event,
      department: (raw['department'] as String?)?.trim() ?? 'general',
      category: (raw['category'] as String?)?.trim() ?? '',
      ward: wardRaw is num ? wardRaw.toInt() : int.tryParse('$wardRaw') ?? 0,
      municipality: (raw['municipality'] as String?)?.trim() ?? '',
      trackingCode: (raw['trackingCode'] as String?)?.trim() ?? '',
      actorEmail: (raw['actorEmail'] as String?)?.trim() ?? '',
      createdAt: _parseDate(raw['createdAt']),
      responseHours: hoursRaw is num ? hoursRaw.toDouble() : null,
      answeredWithinWindow: raw['answeredWithinWindow'] is bool
          ? raw['answeredWithinWindow'] as bool
          : null,
    );
  }

  static DateTime? _parseDate(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }
}
