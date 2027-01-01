import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:image_picker/image_picker.dart';

import '../model/citizen_avatar.dart';
import '../model/citizen_location.dart';
import '../model/user_profile.dart';
import '../repo/auth_service.dart';
import '../repo/profile_service.dart';

/// Result of saving the edit-profile form.
sealed class EditProfileSaveResult {
  const EditProfileSaveResult();
}

class EditProfileSaved extends EditProfileSaveResult {
  const EditProfileSaved();
}

class EditProfileUsernameTaken extends EditProfileSaveResult {
  const EditProfileUsernameTaken();
}

class EditProfileUsernameCooldown extends EditProfileSaveResult {
  const EditProfileUsernameCooldown(this.days);
  final int days;
}

class EditProfileAuthFailure extends EditProfileSaveResult {
  const EditProfileAuthFailure(this.message);
  final String message;
}

class EditProfileSaveFailed extends EditProfileSaveResult {
  const EditProfileSaveFailed();
}

/// Result of saving the profile photo from the edit-profile screen.
enum EditProfilePhotoResult { saved, notPerson, cloudFailed, failed }

/// Owns the edit-profile form: photo, avatar colour, name, username, phone,
/// home ward and notification channels.
class EditProfileViewModel extends ChangeNotifier {
  EditProfileViewModel({
    this.authService = const AuthService(),
    required this.initialName,
    required this.initialUsername,
    required this.initialPhone,
    this.usernameChangedAt,
    this.initialAvatarColor = CitizenAvatarColor.fallback,
    this.initialLocation,
    this.initialChannels = const {NotificationChannel.push},
    this.imagePicker,
  }) {
    nameController = TextEditingController(text: initialName);
    usernameController = TextEditingController(text: initialUsername);
    phoneController = TextEditingController(text: initialPhone);
    _avatarColor = initialAvatarColor;
    _location = initialLocation;
    _channels = Set<NotificationChannel>.from(initialChannels);
    if (_channels.isEmpty) _channels = {NotificationChannel.push};

    nameController.addListener(_onFieldChanged);
    usernameController.addListener(_onFieldChanged);
    phoneController.addListener(_onFieldChanged);
  }

  final AuthService authService;
  final String initialName;
  final String initialUsername;
  final String initialPhone;
  final DateTime? usernameChangedAt;
  final CitizenAvatarColor initialAvatarColor;
  final CitizenLocation? initialLocation;
  final Set<NotificationChannel> initialChannels;
  final ImagePicker? imagePicker;

  late final TextEditingController nameController;
  late final TextEditingController usernameController;
  late final TextEditingController phoneController;

  bool _saving = false;
  bool _photoBusy = false;
  String? _error;
  late CitizenAvatarColor _avatarColor;
  late CitizenLocation? _location;
  late Set<NotificationChannel> _channels;
  bool _disposed = false;

  bool get saving => _saving;
  bool get photoBusy => _photoBusy;
  String? get error => _error;
  CitizenAvatarColor get avatarColor => _avatarColor;
  CitizenLocation? get location => _location;
  Set<NotificationChannel> get channels => _channels;
  ValueListenable<UserProfile?> get profileListenable =>
      ProfileService.instance.notifier;

  void setError(String? message) {
    _error = message;
    notifyListeners();
  }

  /// True when any field differs from the values the screen opened with, so
  /// the floating save bar only appears once there is something to save.
  bool get dirty {
    if (nameController.text.trim() != initialName.trim()) return true;
    if (usernameController.text.trim() != initialUsername.trim()) return true;
    if (phoneController.text.trim() != initialPhone.trim()) return true;
    if (_avatarColor != initialAvatarColor) return true;
    if (!_sameLocation(_location, initialLocation)) return true;
    return !_sameChannels(_channels, initialChannels);
  }

  static bool _sameLocation(CitizenLocation? a, CitizenLocation? b) {
    if (a == null || b == null) return a == b;
    return a.ward == b.ward && a.municipality == b.municipality;
  }

  static bool _sameChannels(
    Set<NotificationChannel> a,
    Set<NotificationChannel> b,
  ) {
    final left = a.isEmpty ? {NotificationChannel.push} : a;
    final right = b.isEmpty ? {NotificationChannel.push} : b;
    return left.length == right.length && left.containsAll(right);
  }

  DateTime? get unlocksAt =>
      usernameChangedAt?.add(AuthService.usernameChangeInterval);

  bool get usernameLocked {
    final unlocksAt = this.unlocksAt;
    return unlocksAt != null && DateTime.now().isBefore(unlocksAt);
  }

  int get daysUntilUnlock {
    final unlocksAt = this.unlocksAt;
    if (unlocksAt == null) return 0;
    final remaining = unlocksAt.difference(DateTime.now());
    return (remaining.inSeconds / Duration.secondsPerDay).ceil().clamp(0, 7);
  }

  String get initials {
    final parts = nameController.text
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'NS';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }

  void selectAvatarColor(CitizenAvatarColor color) {
    _avatarColor = color;
    notifyListeners();
  }

  void selectLocation(CitizenLocation location) {
    _location = location;
    notifyListeners();
  }

  void toggleChannel(NotificationChannel channel, bool selected) {
    if (selected) {
      _channels.add(channel);
    } else if (_channels.length > 1) {
      _channels.remove(channel);
    }
    notifyListeners();
  }

  Future<void> setPhotoBusy(bool busy) async {
    _photoBusy = busy;
    notifyListeners();
  }

  /// Saves an already-picked, already-cropped avatar.
  Future<EditProfilePhotoResult> saveAvatarBytes(Uint8List bytes) async {
    if (_photoBusy) return EditProfilePhotoResult.failed;
    _photoBusy = true;
    notifyListeners();
    try {
      await ProfileService.instance.saveAvatarBytes(bytes);
      return EditProfilePhotoResult.saved;
    } on AvatarNotPersonException {
      return EditProfilePhotoResult.notPerson;
    } on AvatarUploadException {
      return EditProfilePhotoResult.cloudFailed;
    } catch (_) {
      return EditProfilePhotoResult.failed;
    } finally {
      _photoBusy = false;
      _notify();
    }
  }

  /// Returns false when the avatar could not be removed.
  Future<bool> resetAvatar() async {
    if (_photoBusy) return false;
    _photoBusy = true;
    notifyListeners();
    try {
      await ProfileService.instance.resetAvatar();
      return true;
    } catch (_) {
      return false;
    } finally {
      _photoBusy = false;
      _notify();
    }
  }

  /// Saves the form. The view has already validated the fields.
  Future<EditProfileSaveResult> save() async {
    if (_saving) return const EditProfileSaveFailed();
    _saving = true;
    _error = null;
    notifyListeners();

    try {
      await authService.saveCitizenProfile(
        name: nameController.text,
        username: usernameController.text,
        phone: phoneController.text,
        avatarColor: _avatarColor.key,
      );

      // Keep the cached copy used by the home feed and the account sheet in
      // sync, then persist the ward and channels next to the profile.
      try {
        await ProfileService.instance.updateDisplayName(nameController.text);
      } catch (_) {
        // Name validation already passed; a cache failure must not block save.
      }
      final location = _location;
      if (location != null) {
        await authService.saveLocation(location);
      }
      await ProfileService.instance.updatePreferences(
        homeWard: location?.ward,
        homeMunicipality:
            location?.municipality ?? 'Kathmandu Metropolitan City',
        notificationChannels: _channels,
      );

      _saving = false;
      _notify();
      return const EditProfileSaved();
    } on UsernameUnavailable {
      _saving = false;
      _notify();
      return const EditProfileUsernameTaken();
    } on UsernameCooldown catch (error) {
      final days =
          (error.availableAt.difference(DateTime.now()).inSeconds /
                  Duration.secondsPerDay)
              .ceil()
              .clamp(1, 7);
      _saving = false;
      _notify();
      return EditProfileUsernameCooldown(days);
    } on AuthFailure catch (error) {
      _saving = false;
      _notify();
      return EditProfileAuthFailure(error.message);
    } catch (_) {
      _saving = false;
      _notify();
      return const EditProfileSaveFailed();
    }
  }

  void _onFieldChanged() {
    _error = null;
    _notify();
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    nameController.removeListener(_onFieldChanged);
    usernameController.removeListener(_onFieldChanged);
    phoneController.removeListener(_onFieldChanged);
    nameController.dispose();
    usernameController.dispose();
    phoneController.dispose();
    super.dispose();
  }
}
