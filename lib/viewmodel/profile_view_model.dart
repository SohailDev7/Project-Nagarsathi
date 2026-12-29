import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:image_picker/image_picker.dart';

import '../constants/wards_catalog.dart';
import '../model/user_profile.dart';
import '../repo/profile_service.dart';

/// Result of an avatar change.
enum AvatarSaveStatus { saved, notPerson, cloudFailed, failed }

/// Result of saving the display name.
enum NameSaveStatus { saved, invalid, failed }

/// Result of saving ward and notification preferences.
enum PreferencesSaveStatus { saved, missingWard, failed }

/// Owns the citizen profile form: display name, avatar and ward preferences.
class ProfileViewModel extends ChangeNotifier {
  ProfileViewModel({
    ProfileService? profileService,
    this.imagePicker,
    this.showWardPreferences = true,
  }) : _service = profileService ?? ProfileService.instance;

  final ProfileService _service;
  final ImagePicker? imagePicker;
  final bool showWardPreferences;

  final TextEditingController nameController = TextEditingController();

  int? _selectedWard;
  Set<NotificationChannel> _selectedChannels = {NotificationChannel.push};
  bool _savingName = false;
  bool _savingPhoto = false;
  bool _savingPreferences = false;
  bool _initialized = false;
  bool _disposed = false;

  /// The live profile the header and avatar follow.
  ValueListenable<UserProfile?> get profileListenable => _service.notifier;

  int? get selectedWard => _selectedWard;
  Set<NotificationChannel> get selectedChannels => _selectedChannels;
  bool get savingName => _savingName;
  bool get savingPhoto => _savingPhoto;
  bool get savingPreferences => _savingPreferences;

  void start() {
    _syncFromProfile(_service.notifier.value);
    _service.loadProfile().then((profile) {
      if (_disposed) return;
      _syncFromProfile(profile);
    });
  }

  void _syncFromProfile(UserProfile? profile) {
    if (profile == null) return;
    if (!_initialized || nameController.text.isEmpty) {
      nameController.text = profile.displayName;
    }
    _selectedWard = profile.homeWard ?? _selectedWard;
    _selectedChannels = Set<NotificationChannel>.from(
      profile.notificationChannels,
    );
    _initialized = true;
    notifyListeners();
  }

  void selectWard(int? ward) {
    _selectedWard = ward;
    notifyListeners();
  }

  void toggleChannel(NotificationChannel channel, bool checked) {
    if (checked) {
      _selectedChannels.add(channel);
    } else {
      _selectedChannels.remove(channel);
    }
    notifyListeners();
  }

  Future<AvatarSaveStatus> saveAvatar(Uint8List bytes) async {
    if (_savingPhoto) return AvatarSaveStatus.failed;
    _savingPhoto = true;
    notifyListeners();
    try {
      await _service.saveAvatarBytes(bytes);
      return AvatarSaveStatus.saved;
    } on AvatarNotPersonException {
      return AvatarSaveStatus.notPerson;
    } on AvatarUploadException {
      return AvatarSaveStatus.cloudFailed;
    } catch (_) {
      return AvatarSaveStatus.failed;
    } finally {
      _savingPhoto = false;
      _notify();
    }
  }

  Future<AvatarSaveStatus> resetAvatar() async {
    if (_savingPhoto) return AvatarSaveStatus.failed;
    _savingPhoto = true;
    notifyListeners();
    try {
      await _service.resetAvatar();
      return AvatarSaveStatus.saved;
    } catch (_) {
      return AvatarSaveStatus.failed;
    } finally {
      _savingPhoto = false;
      _notify();
    }
  }

  /// Saves the display name. [valid] comes from the form validator.
  Future<({NameSaveStatus status, String? message})> saveDisplayName({
    required bool valid,
  }) async {
    if (_savingName) {
      return (status: NameSaveStatus.failed, message: null);
    }
    if (!valid) {
      return (status: NameSaveStatus.invalid, message: null);
    }

    _savingName = true;
    notifyListeners();
    try {
      await _service.updateDisplayName(nameController.text);
      return (status: NameSaveStatus.saved, message: null);
    } on ArgumentError catch (error) {
      return (status: NameSaveStatus.invalid, message: '${error.message}');
    } catch (_) {
      return (status: NameSaveStatus.failed, message: null);
    } finally {
      _savingName = false;
      _notify();
    }
  }

  Future<PreferencesSaveStatus> savePreferences() async {
    if (_savingPreferences) return PreferencesSaveStatus.failed;
    final wardNumber = _selectedWard;
    if (wardNumber == null) return PreferencesSaveStatus.missingWard;

    _savingPreferences = true;
    notifyListeners();
    try {
      final ward = WardsCatalog.byNumber(wardNumber);
      await _service.updatePreferences(
        homeWard: wardNumber,
        homeMunicipality: ward?.municipality ?? 'Kathmandu Metropolitan City',
        notificationChannels: _selectedChannels,
      );
      return PreferencesSaveStatus.saved;
    } catch (_) {
      return PreferencesSaveStatus.failed;
    } finally {
      _savingPreferences = false;
      _notify();
    }
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    nameController.dispose();
    super.dispose();
  }
}
