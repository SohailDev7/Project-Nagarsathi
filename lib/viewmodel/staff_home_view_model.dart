import 'package:flutter/foundation.dart';

import '../repo/account_switcher_service.dart';
import '../repo/profile_service.dart';
import '../repo/session_service.dart';
import '../repo/staff_auth_service.dart';

/// Owns the ward staff dashboard: the selected tab, the officer's ward label
/// and signing out.
class StaffHomeViewModel extends ChangeNotifier {
  StaffHomeViewModel({required this.staffIdentifier, this.isPhone = false});

  final String staffIdentifier;
  final bool isPhone;

  int _tab = 0;
  int? _assignedWard;
  String? _wardLabel;
  bool _disposed = false;

  int get tab => _tab;
  int? get assignedWard => _assignedWard;

  /// The officer's real ward, e.g. `LMC · Ward 5`, read from their record.
  String? get wardLabel => _wardLabel;

  void start() {
    loadProfile();
    ProfileService.instance.loadProfile();
  }

  Future<void> loadProfile() async {
    try {
      final profile = await const StaffAuthService().loadStaffProfile();
      if (_disposed) return;
      _assignedWard = profile.assignedWard;
      _wardLabel = profile.wardLabel;
      notifyListeners();
    } catch (_) {
      // Keep the placeholder label when the record cannot be read.
    }
  }

  void selectTab(int index) {
    if (index == _tab) return;
    _tab = index;
    notifyListeners();
  }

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
