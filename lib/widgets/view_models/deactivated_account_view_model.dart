import 'package:flutter/foundation.dart';

import '../../services/auth_service.dart';

/// What the citizen picked on the deactivated-account notice.
enum DeactivatedAccountChoice { logIn, continueDeactivation }

/// Owns the deactivated-account notice: restoring the account or keeping the
/// deactivation going.
class DeactivatedAccountViewModel extends ChangeNotifier {
  DeactivatedAccountViewModel({required this.state, required this.authService});

  final CitizenDeletionState state;
  final AuthService authService;

  bool _busy = false;
  String? _error;
  bool _disposed = false;

  bool get busy => _busy;
  String? get error => _error;

  String get schedule {
    final deleteAt = state.deleteAt;
    if (deleteAt == null) {
      return 'It will be permanently deleted when the 30-day window ends.';
    }
    return 'It will be permanently deleted on ${formatDeletionDate(deleteAt)}, '
        '30 days after your request.';
  }

  /// Cancels the deletion. Returns the choice to pop with, or null when the
  /// restore failed and the error field was filled instead.
  Future<DeactivatedAccountChoice?> logIn() async {
    if (_busy) return null;
    _busy = true;
    _error = null;
    _notify();
    try {
      await authService.cancelProfileDeletion();
      if (_disposed) return null;
      _busy = false;
      _notify();
      return DeactivatedAccountChoice.logIn;
    } on AuthFailure catch (error) {
      if (_disposed) return null;
      _busy = false;
      _error = error.message;
      _notify();
    } catch (_) {
      if (_disposed) return null;
      _busy = false;
      _error = 'We could not restore your account. Please try again.';
      _notify();
    }
    return null;
  }

  DeactivatedAccountChoice? continueDeactivation() {
    if (_busy) return null;
    return DeactivatedAccountChoice.continueDeactivation;
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Formats a purge date the same way the deletion screens do.
String formatDeletionDate(DateTime value) {
  final local = value.toLocal();
  return '${local.day} ${_months[local.month - 1]} ${local.year}';
}

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
