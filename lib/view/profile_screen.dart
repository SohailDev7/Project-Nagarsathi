import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../constants/wards_catalog.dart';
import '../viewmodel/profile_view_model.dart';
import '../model/user_profile.dart';
import '../repo/profile_service.dart';
import '../constants/app_theme.dart';
import '../constants/validators.dart';
import '../widgets/ns_avatar_photo.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_card.dart';
import '../widgets/ns_outline_button.dart';
import '../widgets/ns_primary_button.dart';
import '../widgets/ns_text_field.dart';
import '../widgets/ns_user_avatar.dart';

/// Citizen profile & preferences screen covering:
/// - US-09: Display name (3–40 chars, profanity-checked), JPEG/PNG/WebP <= 5MB
///   circular-cropped avatar, and reset to default icon.
/// - US-10: Home ward dropdown with landmarks and multi-select notification
///   channels (Push, Email).
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({
    super.key,
    this.profileService,
    this.imagePicker,
    this.showWardPreferences = true,
  });

  final ProfileService? profileService;
  final ImagePicker? imagePicker;
  final bool showWardPreferences;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<ProfileViewModel>(
      create: (_) => ProfileViewModel(
        profileService: profileService,
        imagePicker: imagePicker,
        showWardPreferences: showWardPreferences,
      )..start(),
      child: const _ProfileView(),
    );
  }
}

class _ProfileView extends StatefulWidget {
  const _ProfileView();

  @override
  State<_ProfileView> createState() => _ProfileViewState();
}

class _ProfileViewState extends State<_ProfileView> {
  final _nameFormKey = GlobalKey<FormState>();

  void _showSnack(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _pickAndCropPhoto(ProfileViewModel vm) async {
    if (vm.savingPhoto) return;

    final croppedBytes = await pickAvatarPhoto(context, picker: vm.imagePicker);
    if (croppedBytes == null || !mounted) return;

    final status = await vm.saveAvatar(croppedBytes);
    if (!mounted) return;
    switch (status) {
      case AvatarSaveStatus.saved:
        _showSnack('Profile photo updated.');
      case AvatarSaveStatus.notPerson:
        _showSnack(
          'This photo is not an appropriate profile picture because it does '
          'not show a person. Please choose a photo that shows a person.',
        );
      case AvatarSaveStatus.cloudFailed:
        _showSnack(
          'Photo saved on this device, but the cloud upload failed. '
          'Check your connection and try again.',
        );
      case AvatarSaveStatus.failed:
        _showSnack('Could not update profile photo. Please try again.');
    }
  }

  Future<void> _resetAvatar(ProfileViewModel vm) async {
    if (vm.savingPhoto) return;
    final status = await vm.resetAvatar();
    if (!mounted) return;
    _showSnack(
      status == AvatarSaveStatus.saved
          ? 'Avatar reset to default icon.'
          : 'Could not reset avatar.',
    );
  }

  Future<void> _saveDisplayName(ProfileViewModel vm) async {
    if (vm.savingName) return;
    FocusScope.of(context).unfocus();
    final valid = _nameFormKey.currentState?.validate() ?? false;

    final result = await vm.saveDisplayName(valid: valid);
    if (!mounted) return;
    switch (result.status) {
      case NameSaveStatus.saved:
        _showSnack(
          'Display name updated across your profile, posts, and comments.',
        );
      case NameSaveStatus.invalid:
        if (result.message != null) _showSnack(result.message!);
      case NameSaveStatus.failed:
        _showSnack('Could not update display name.');
    }
  }

  Future<void> _savePreferences(ProfileViewModel vm) async {
    if (vm.savingPreferences) return;
    final status = await vm.savePreferences();
    if (!mounted) return;
    switch (status) {
      case PreferencesSaveStatus.saved:
        _showSnack('Home ward and notification preferences saved.');
      case PreferencesSaveStatus.missingWard:
        _showSnack('Please select your home ward.');
      case PreferencesSaveStatus.failed:
        _showSnack('Could not save preferences.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final vm = context.watch<ProfileViewModel>();

    return Scaffold(
      appBar: AppBar(title: const Text('My Profile & Settings')),
      body: NsBackground(
        child: SafeArea(
          top: false,
          child: ValueListenableBuilder<UserProfile?>(
            valueListenable: vm.profileListenable,
            builder: (context, profile, _) {
              final hasCustomAvatar = profile?.hasCustomAvatar == true;

              return ListView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
                children: [
                  NsCard(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Profile Photo & Display Name',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: tokens.heading,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Updates appear immediately across your public posts and comments.',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: tokens.muted,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            NsUserAvatar(profile: profile, size: 76),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  NsPrimaryButton(
                                    label: hasCustomAvatar
                                        ? 'Change photo'
                                        : 'Upload photo',
                                    icon: Icons.camera_alt_rounded,
                                    isLoading: vm.savingPhoto,
                                    onPressed: () => _pickAndCropPhoto(vm),
                                  ),
                                  const SizedBox(height: 8),
                                  NsOutlineButton(
                                    label: 'Reset avatar',
                                    icon: Icons.refresh_rounded,
                                    onPressed:
                                        hasCustomAvatar && !vm.savingPhoto
                                        ? () => _resetAvatar(vm)
                                        : null,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Form(
                          key: _nameFormKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              NsTextField(
                                controller: vm.nameController,
                                label: 'Display name',
                                hint: '3 to 40 characters',
                                icon: Icons.person_outline_rounded,
                                validator: Validators.displayName,
                                maxLength: 40,
                              ),
                              const SizedBox(height: 12),
                              NsPrimaryButton(
                                label: 'Save display name',
                                icon: Icons.check_rounded,
                                isLoading: vm.savingName,
                                onPressed: () => _saveDisplayName(vm),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (vm.showWardPreferences) ...[
                    const SizedBox(height: 16),
                    NsCard(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Home Ward & Notifications',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: tokens.heading,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Your home feed defaults to reports from this ward.',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.muted,
                            ),
                          ),
                          const SizedBox(height: 14),
                          DropdownButtonFormField<int>(
                            key: const Key('home-ward-dropdown'),
                            initialValue: vm.selectedWard,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: 'Home Ward',
                              prefixIcon: const Icon(Icons.location_on_rounded),
                              filled: true,
                              fillColor: tokens.surface,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            hint: const Text('Select your municipal ward'),
                            items: [
                              for (final ward in WardsCatalog.kathmanduWards)
                                DropdownMenuItem<int>(
                                  value: ward.wardNumber,
                                  child: Text(
                                    ward.dropdownLabel,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: vm.selectWard,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Preferred notification channels',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: tokens.heading,
                            ),
                          ),
                          const SizedBox(height: 6),
                          for (final channel in NotificationChannel.values)
                            Material(
                              type: MaterialType.transparency,
                              child: CheckboxListTile(
                                key: Key('channel-checkbox-${channel.key}'),
                                contentPadding: EdgeInsets.zero,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                title: Text(
                                  channel.label,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.ink,
                                  ),
                                ),
                                value: vm.selectedChannels.contains(channel),
                                activeColor: AppColors.primary,
                                onChanged: (checked) =>
                                    vm.toggleChannel(channel, checked == true),
                              ),
                            ),
                          const SizedBox(height: 12),
                          NsPrimaryButton(
                            label: 'Save preferences',
                            icon: Icons.notifications_active_rounded,
                            isLoading: vm.savingPreferences,
                            onPressed: () => _savePreferences(vm),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
