import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/model/civic_report.dart';
import 'package:projectnagarsathi/view/ward_case_detail_screen.dart';

void main() {
  test('all five report phases use the shared status identifiers', () {
    expect(SubmittedReport.statusReported, 'reported');
    expect(SubmittedReport.statusUnderReview, 'under_review');
    expect(SubmittedReport.statusAssigned, 'assigned');
    expect(SubmittedReport.statusInProgress, 'in_progress');
    expect(SubmittedReport.statusResolved, 'resolved');
  });

  test('the ward triage actions follow the five phases', () {
    final reported = caseNextAction(SubmittedReport.statusReported);
    expect(reported?.buttonKey, const Key('triage-approve-btn'));
    expect(reported?.nextStatus, SubmittedReport.statusUnderReview);

    final review = caseNextAction(SubmittedReport.statusUnderReview);
    expect(review?.buttonKey, const Key('triage-assign-btn'));
    expect(review?.nextStatus, SubmittedReport.statusAssigned);

    final accepted = caseNextAction(SubmittedReport.statusAccepted);
    expect(accepted?.buttonKey, const Key('triage-assign-btn'));
    expect(accepted?.nextStatus, SubmittedReport.statusAssigned);

    // The assigned field worker starts and resolves the job in the worker app.
    expect(caseNextAction(SubmittedReport.statusAssigned), isNull);
    expect(caseNextAction(SubmittedReport.statusInProgress), isNull);
    expect(caseNextAction(SubmittedReport.statusResolved), isNull);
  });

  test('every phase except reported has a readable status chip label', () {
    expect(caseStatusMeta(SubmittedReport.statusReported).label, 'Reported');
    expect(caseStatusMeta(SubmittedReport.statusUnderReview).label, 'Under review');
    expect(caseStatusMeta(SubmittedReport.statusAssigned).label, 'Assigned');
    expect(caseStatusMeta(SubmittedReport.statusInProgress).label, 'In progress');
    expect(caseStatusMeta(SubmittedReport.statusResolved).label, 'Resolved');
  });
}
