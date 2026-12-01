import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/models/civic_report.dart';
import 'package:projectnagarsathi/models/issue_category.dart';
import 'package:projectnagarsathi/screens/offline_reports_screen.dart';
import 'package:projectnagarsathi/services/report_service.dart';
import 'package:projectnagarsathi/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('lists a queued report and removes it', (tester) async {
    SharedPreferences.setMockInitialValues({
      ReportService.queueKey: jsonEncode([
        SubmittedReport(
          id: 'rep_1',
          category: IssueCategory.waste,
          description: 'Garbage piled up outside the school gate',
          createdAt: DateTime.utc(2026, 11, 29, 10),
          locationLabel: 'P88F+VHW, Kathmandu',
          status: SubmittedReport.statusPending,
        ).toJson(),
      ]),
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: OfflineReportsScreen(service: ReportService()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Offline reports'), findsOneWidget);
    expect(find.text('1 report waiting to send'), findsOneWidget);
    expect(find.text('Waste'), findsOneWidget);
    expect(
      find.text('Garbage piled up outside the school gate'),
      findsOneWidget,
    );
    expect(find.text('P88F+VHW, Kathmandu'), findsOneWidget);

    await tester.tap(find.byKey(const Key('offline-report-remove-rep_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('offline-report-rep_1')), findsNothing);
    expect(await ReportService().pendingCount(), 0);
  });
}
