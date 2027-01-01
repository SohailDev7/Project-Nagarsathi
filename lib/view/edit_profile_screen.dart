import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../viewmodel/edit_profile_view_model.dart';
import '../constants/app_strings.dart';
import '../model/citizen_avatar.dart';
import '../model/citizen_location.dart';
import '../model/user_profile.dart';
import '../repo/auth_service.dart';
import '../constants/app_theme.dart';
import '../constants/validators.dart';
import '../widgets/ns_avatar_photo.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_card.dart';
import '../widgets/ns_citizen_avatar.dart';
import '../widgets/ns_primary_button.dart';
import '../widgets/ns_text_field.dart';
import '../widgets/ns_user_avatar.dart';
import '../widgets/ns_ward_picker.dart';

/// The single place a citizen edits their profile: photo and avatar colour,
/// name, username, phone, home ward and notification channels.
///
/// The username follows the seven-day rule enforced by
/// [AuthService.saveCitizenProfile]: until that window has passed the handle is
/// shown read-only with the date it unlocks.
class EditProfileScreen extends StatelessWidget {
  const EditProfileScreen({
    super.key,
    this.authService = const AuthService(),
    required this.initialName,
    required this.initialUsername,
    required this.initialPhone,
    this.usernameChangedAt,
    this.initialAvatarColor = CitizenAvatarColor.fallback,
    this.initialLocation,
    this.initialChannels = const {NotificationChannel.push},
    this.imagePicker,
  });

  final AuthService authService;
  final String initialName;
  final String initialUsername;
  final String initialPhone;
  final DateTime? usernameChangedAt;
  final CitizenAvatarColor initialAvatarColor;
  final CitizenLocation? initialLocation;
  final Set<NotificationChannel> initialChannels;

  /// Overridable for tests so the picker never opens a platform channel.
  final ImagePicker? imagePicker;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<EditProfileViewModel>(
      create: (_) => EditProfileViewModel(
        authService: authService,
        initialName: initialName,
        initialUsername: initialUsername,
        initialPhone: initialPhone,
        usernameChangedAt: usernameChangedAt,
        initialAvatarColor: initialAvatarColor,
        initialLocation: initialLocation,
        initialChannels: initialChannels,
        imagePicker: imagePicker,
      ),
      child: const _EditProfileView(),
    );
  }
}

class _EditProfileView extends StatefulWidget {
  const _EditProfileView();

  @override
  State<_EditProfileView> createState() => _EditProfileViewState();
}

class _EditProfileViewState extends State<_EditProfileView> {
  final _formKey = GlobalKey<FormState>();

  void _showMessage(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _changePhoto(EditProfileViewModel vm) async {
    if (vm.photoBusy) return;
    final bytes = await pickAvatarPhoto(context, picker: vm.imagePicker);
    if (bytes == null || !mounted) return;

    final result = await vm.saveAvatarBytes(bytes);
    if (!mounted) return;
    switch (result) {
      case EditProfilePhotoResult.saved:
        _showMessage('Profile photo updated.');
      case EditProfilePhotoResult.notPerson:
        _showMessage(
          'This photo is not an appropriate profile picture because it does '
          'not show a person. Please choose a photo that shows a person.',
        );
      case EditProfilePhotoResult.cloudFailed:
        _showMessage(
          'Photo saved on this device, but the cloud upload failed. '
          'Check your connection and try again.',
        );
      case EditProfilePhotoResult.failed:
        _showMessage('Could not update profile photo. Please try again.');
    }
  }

  Future<void> _removePhoto(EditProfileViewModel vm) async {
    if (vm.photoBusy) return;
    final removed = await vm.resetAvatar();
    if (!mounted) return;
    _showMessage(
      removed ? 'Profile photo removed.' : 'Could not remove your photo.',
    );
  }

  Future<void> _pickWard(EditProfileViewModel vm) async {
    HapticFeedback.selectionClick();
    final location = vm.location;
    final picked = await showWardPicker(
      context,
      initialMunicipality: location?.municipality,
      fix: location == null
          ? null
          : (latitude: location.latitude, longitude: location.longitude),
    );
    if (picked == null || !mounted) return;
    vm.selectLocation(picked);
  }

  Future<void> _save(EditProfileViewModel vm) async {
    if (vm.saving) return;
    final form = _formKey.currentState;
    if (form == null || !form.validate()) return;

    FocusScope.of(context).unfocus();
    final strings = context.l10n;
    final result = await vm.save();
    if (!mounted) return;

    switch (result) {
      case EditProfileSaved():
        Navigator.of(context).pop(true);
      case EditProfileUsernameTaken():
        vm.setError(strings.usernameTaken);
      case EditProfileUsernameCooldown(:final days):
        vm.setError(strings.usernameLocked('$days'));
      case EditProfileAuthFailure(:final message):
        vm.setError(message);
      case EditProfileSaveFailed():
        vm.setError('We could not save your profile. Please try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final vm = context.watch<EditProfileViewModel>();
    final location = vm.location;

    return Scaffold(
      body: NsBackground(
        ambientGlow: true,
        child: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(20, 8, 20, vm.dirty ? 118 : 28),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 430),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _TopBar(title: strings.profileEditTitle),
                            const SizedBox(height: 18),
                            _buildPhotoCard(context, vm, strings),
                            const SizedBox(height: 16),
                            NsCard(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const _SectionLabel('About you'),
                                  const SizedBox(height: 14),
                                  NsTextField(
                                    controller: vm.nameController,
                                    label: strings.fullName,
                                    hint: 'Sita Sharma',
                                    icon: Icons.person_rounded,
                                    textCapitalization:
                                        TextCapitalization.words,
                                    textInputAction: TextInputAction.next,
                                    validator: (value) => Validators.name(
                                      value,
                                      strings: strings,
                                    ),
                                    autofillHints: const [AutofillHints.name],
                                  ),
                                  const SizedBox(height: 14),
                                  NsTextField(
                                    controller: vm.usernameController,
                                    label: strings.username,
                                    hint: strings.usernameHint,
                                    icon: Icons.alternate_email_rounded,
                                    textInputAction: TextInputAction.next,
                                    validator: (value) => Validators.username(
                                      value,
                                      strings: strings,
                                    ),
                                    autocorrect: false,
                                    enabled: !vm.usernameLocked,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.allow(
                                        RegExp(r'[a-zA-Z0-9._]'),
                                      ),
                                    ],
                                    helper: vm.usernameLocked
                                        ? strings.usernameLocked(
                                            '${vm.daysUntilUnlock}',
                                          )
                                        : strings.usernameChangeReady,
                                  ),
                                  const SizedBox(height: 14),
                                  NsTextField(
                                    controller: vm.phoneController,
                                    label:
                                        '${strings.phone} (${strings.optional})',
                                    hint: '+977 98XXXXXXXX',
                                    icon: Icons.phone_iphone_rounded,
                                    keyboardType: TextInputType.phone,
                                    textInputAction: TextInputAction.done,
                                    validator: (value) =>
                                        Validators.optionalPhone(
                                          value,
                                          strings: strings,
                                        ),
                                    autofillHints: const [
                                      AutofillHints.telephoneNumber,
                                    ],
                                    inputFormatters: [
                                      FilteringTextInputFormatter.allow(
                                        RegExp(r'[0-9+\-\s()]'),
                                      ),
                                    ],
                                    helper: strings.signUpPhoneHelper,
                                    onFieldSubmitted: (_) => _save(vm),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                            NsCard(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const _SectionLabel('Home ward'),
                                  const SizedBox(height: 10),
                                  Material(
                                    color: Colors.transparent,
                                    child: InkWell(
                                      key: const Key('edit-profile-ward'),
                                      onTap: () => _pickWard(vm),
                                      borderRadius: BorderRadius.circular(14),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 13,
                                          vertical: 12,
                                        ),
                                        decoration: BoxDecoration(
                                          color: tokens.surfaceSoft,
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                          border: Border.all(
                                            color: tokens.controlBorder,
                                            width: 1.2,
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            Container(
                                              width: 34,
                                              height: 34,
                                              decoration: BoxDecoration(
                                                color: tokens.mint,
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                              ),
                                              child: Icon(
                                                Icons.location_on_rounded,
                                                size: 18,
                                                color: tokens.accentText,
                                              ),
                                            ),
                                            const SizedBox(width: 11),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    location == null
                                                        ? 'Set your ward'
                                                        : 'Ward ${location.ward}',
                                                    style: TextStyle(
                                                      fontSize: 14.5,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: tokens.heading,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 1),
                                                  Text(
                                                    location == null
                                                        ? 'Your feed and reports use this ward.'
                                                        : location.municipality,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: tokens.muted,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            Icon(
                                              Icons.chevron_right_rounded,
                                              size: 20,
                                              color: tokens.muted,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                            NsCard(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const _SectionLabel('Notifications'),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Choose how the municipality can reach you.',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.muted,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      for (final channel
                                          in NotificationChannel.values)
                                        FilterChip(
                                          key: Key('channel-${channel.key}'),
                                          label: Text(channel.label),
                                          selected: vm.channels.contains(
                                            channel,
                                          ),
                                          showCheckmark: true,
                                          checkmarkColor: tokens.accentText,
                                          selectedColor: tokens.mint,
                                          backgroundColor: tokens.surfaceSoft,
                                          side: BorderSide(
                                            color: vm.channels.contains(channel)
                                                ? tokens.accentText
                                                : tokens.controlBorder,
                                            width: 1.2,
                                          ),
                                          labelStyle: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: tokens.heading,
                                          ),
                                          onSelected: (selected) {
                                            HapticFeedback.selectionClick();
                                            vm.toggleChannel(channel, selected);
                                          },
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            if (vm.error != null) ...[
                              const SizedBox(height: 14),
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  vm.error!,
                                  key: const Key('edit-profile-error'),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    height: 1.4,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.errorBorder,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (vm.dirty)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _SaveBar(
                    label: strings.profileSetupSave,
                    saving: vm.saving,
                    onSave: () => _save(vm),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPhotoCard(
    BuildContext context,
    EditProfileViewModel vm,
    AppStrings strings,
  ) {
    final tokens = NsColors.of(context);

    return NsCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SectionLabel('Profile photo'),
          const SizedBox(height: 12),
          ValueListenableBuilder<UserProfile?>(
            valueListenable: vm.profileListenable,
            builder: (context, live, _) {
              final hasPhoto = live?.hasCustomAvatar == true;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      NsUserAvatar(
                        profile: live,
                        color: vm.avatarColor,
                        initials: vm.initials,
                        size: 82,
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            NsPrimaryButton(
                              key: const Key('edit-profile-photo'),
                              label: hasPhoto ? 'Change photo' : 'Add photo',
                              icon: Icons.photo_camera_rounded,
                              height: 44,
                              isLoading: vm.photoBusy,
                              onPressed: vm.photoBusy
                                  ? null
                                  : () => _changePhoto(vm),
                            ),
                            if (hasPhoto) ...[
                              const SizedBox(height: 4),
                              TextButton.icon(
                                key: const Key('edit-profile-photo-remove'),
                                onPressed: vm.photoBusy
                                    ? null
                                    : () => _removePhoto(vm),
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 17,
                                ),
                                label: const Text('Remove photo'),
                                style: TextButton.styleFrom(
                                  foregroundColor: tokens.muted,
                                  textStyle: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  // The colour only shows behind initials, so it is offered
                  // while there is no photo to cover it.
                  if (!hasPhoto) ...[
                    const SizedBox(height: 14),
                    _SectionLabel(strings.avatarColor),
                    const SizedBox(height: 2),
                    Text(
                      'Shown behind your initials while you have no photo.',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.muted,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _AvatarColorPicker(
                      selected: vm.avatarColor,
                      initials: vm.initials,
                      onSelected: (color) {
                        HapticFeedback.selectionClick();
                        vm.selectAvatarColor(color);
                      },
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SaveBar extends StatelessWidget {
  const _SaveBar({
    required this.label,
    required this.saving,
    required this.onSave,
  });

  final String label;
  final bool saving;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border(top: BorderSide(color: tokens.hairline, width: 1)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430),
          child: NsPrimaryButton(
            key: const Key('edit-profile-save'),
            label: label,
            icon: Icons.check_rounded,
            isLoading: saving,
            onPressed: onSave,
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Text(
      label,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.2,
        color: tokens.muted,
      ),
    );
  }
}

/// One tap picks the avatar colour; the initials preview updates with it.
class _AvatarColorPicker extends StatelessWidget {
  const _AvatarColorPicker({
    required this.selected,
    required this.initials,
    required this.onSelected,
  });

  final CitizenAvatarColor selected;
  final String initials;
  final ValueChanged<CitizenAvatarColor> onSelected;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final color in CitizenAvatarColor.values)
          Semantics(
            button: true,
            selected: color == selected,
            label: '${color.key} avatar',
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: Key('avatar-color-${color.key}'),
                onTap: () => onSelected(color),
                customBorder: const CircleBorder(),
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: color == selected
                          ? tokens.accentText
                          : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  child: NsCitizenAvatar(
                    initials: initials,
                    color: color,
                    size: 38,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Row(
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            key: const Key('edit-profile-back'),
            onTap: () => Navigator.of(context).pop(false),
            customBorder: const CircleBorder(),
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: tokens.surface,
                shape: BoxShape.circle,
                border: Border.all(color: tokens.border, width: 1.4),
              ),
              child: Icon(
                Icons.arrow_back_rounded,
                size: 20,
                color: tokens.heading,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
              color: tokens.heading,
            ),
          ),
        ),
      ],
    );
  }
}
