import 'package:material_ui/material_ui.dart';

import '../../l10n/app_strings.dart';
import '../../services/auth_service.dart';

/// What the citizen chose in the first-login profile dialog.
class ProfileSetupResult {
  const ProfileSetupResult({required this.name, required this.rememberMe});

  final String name;

  /// "Remember me on this device", ticked by default.
  final bool rememberMe;
}

/// Owns the first-login profile form: the text controllers, the Remember me
/// checkbox and saving the profile.
class ProfileSetupViewModel extends ChangeNotifier {
  ProfileSetupViewModel({
    required this.profile,
    this.authService = const AuthService(),
    bool rememberMeDefault = true,
  }) : _rememberMe = rememberMeDefault {
    nameController = TextEditingController(
      text: (profile?['name'] as String?)?.trim() ?? '',
    );
    usernameController = TextEditingController(
      text: (profile?['username'] as String?)?.trim() ?? '',
    );
    phoneController = TextEditingController(
      text: (profile?['phone'] as String?)?.trim() ?? '',
    );
  }

  final Map<String, dynamic>? profile;
  final AuthService authService;

  final formKey = GlobalKey<FormState>();
  late final TextEditingController nameController;
  late final TextEditingController usernameController;
  late final TextEditingController phoneController;

  bool _saving = false;
  bool _rememberMe;
  String? _error;
  bool _disposed = false;

  bool get saving => _saving;
  bool get rememberMe => _rememberMe;
  String? get error => _error;

  void toggleRememberMe([bool? value]) {
    _rememberMe = value ?? !_rememberMe;
    _notify();
  }

  void clearError() {
    if (_error == null) return;
    _error = null;
    _notify();
  }

  /// Saves the profile. Returns the result the caller should pop with, or null
  /// when validation or the network stopped it (the error field is set).
  Future<ProfileSetupResult?> save(AppStrings strings) async {
    if (_saving) return null;
    final form = formKey.currentState;
    if (form == null || !form.validate()) return null;

    _saving = true;
    _error = null;
    _notify();

    final name = nameController.text.trim();
    try {
      await authService.saveCitizenProfile(
        name: name,
        username: usernameController.text,
        phone: phoneController.text,
      );
      if (_disposed) return null;
      _saving = false;
      _notify();
      return ProfileSetupResult(name: name, rememberMe: _rememberMe);
    } on UsernameUnavailable {
      if (_disposed) return null;
      _saving = false;
      _error = strings.usernameTaken;
      _notify();
    } on AuthFailure catch (error) {
      if (_disposed) return null;
      _saving = false;
      _error = error.message;
      _notify();
    } catch (_) {
      if (_disposed) return null;
      _saving = false;
      _error = 'We could not save your profile. Please try again.';
      _notify();
    }
    return null;
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    nameController.dispose();
    usernameController.dispose();
    phoneController.dispose();
    super.dispose();
  }
}
