import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/constants/app_theme.dart';
import 'package:projectnagarsathi/model/ward_officer.dart';
import 'package:projectnagarsathi/repo/admin_officer_service.dart';
import 'package:projectnagarsathi/view/superadmin_home_screen.dart';

class _FakeService extends AdminOfficerService {
  _FakeService() : super(adminId: 'admin_001');

  final List<(String?, String?)> calls = [];

  @override
  Future<List<WardOfficer>> getOfficers() async => [];

  @override
  Future<List<OfficerAuditLog>> getAuditLogs({String? officerId}) async => [];

  @override
  Future<int> deleteCitizenAccount({String? uid, String? email}) async {
    calls.add((uid, email));
    return 2;
  }
}

void main() {
  testWidgets('delete citizen account shows done message', (tester) async {
    final service = _FakeService();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: SuperAdminHomeScreen(
          staffIdentifier: 'admin@nagarsathi.gov',
          service: service,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Delete citizen account'), 200);
    await tester.tap(find.text('Delete citizen account'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'citizen@test.com');
    await tester.pump();
    await tester.tap(find.text('Delete permanently'));
    await tester.pumpAndSettle();

    expect(service.calls, [(null, 'citizen@test.com')]);
    expect(
      find.textContaining('Citizen account and reports deleted'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('delete-citizen-result-ok')));
    await tester.pumpAndSettle();
  });
}
