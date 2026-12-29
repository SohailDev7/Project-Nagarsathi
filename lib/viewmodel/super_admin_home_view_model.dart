import 'package:flutter/foundation.dart';

import '../model/ward_officer.dart';
import '../repo/account_switcher_service.dart';
import '../repo/admin_officer_service.dart';
import '../repo/profile_service.dart';
import '../repo/session_service.dart';
import '../repo/staff_auth_service.dart';

/// Owns the super admin console overview: the officer roster summary and the
/// audit trail.
class SuperAdminHomeViewModel extends ChangeNotifier {
  SuperAdminHomeViewModel({AdminOfficerService? service})
    : _service = service ?? AdminOfficerService();

  final AdminOfficerService _service;

  List<WardOfficer> _officers = const [];
  List<OfficerAuditLog> _logs = const [];
  bool _loading = true;
  bool _disposed = false;

  List<WardOfficer> get officers => _officers;
  List<OfficerAuditLog> get logs => _logs;
  bool get loading => _loading;

  int get activeCount => _officers.where((officer) => officer.isActive).length;
  int get suspendedCount => _officers.length - activeCount;
  List<OfficerAuditLog> get recentLogs => _logs.take(3).toList();

  void start() {
    loadOverview();
  }

  Future<void> loadOverview() async {
    try {
      final results = await Future.wait<Object>([
        _service.getOfficers(),
        _service.getAuditLogs(),
      ]);
      if (_disposed) return;
      _officers = results[0] as List<WardOfficer>;
      _logs = results[1] as List<OfficerAuditLog>;
    } catch (_) {
      // The console still opens; the roster screen surfaces any real error.
    } finally {
      if (!_disposed) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  /// Deletes a citizen account with everything it owns. The worker holds the
  /// Firebase Admin credentials, so this only needs the citizen's email or uid.
  Future<int> deleteCitizenAccount({String? uid, String? email}) =>
      _service.deleteCitizenAccount(uid: uid, email: email);

  /// Deletes one feed post (report) with its comments and media.
  Future<void> deleteFeedPost({String? reportId, String? trackingCode}) =>
      _service.deleteFeedPost(reportId: reportId, trackingCode: trackingCode);

  Future<void> signOut() async {
    ProfileService.instance.clear();
    await AccountSwitcherService.instance.clearAll();
    await StaffAuthService.signOut();
    await const SessionService().clearStaffSession();
    await const SessionService().saveRememberMe(false);
    await const SessionService().saveAppLock(false);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
