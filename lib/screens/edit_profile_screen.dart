import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../models/citizen_avatar.dart';
import '../models/citizen_location.dart';
import '../models/user_profile.dart';
import '../services/auth_service.dart';
import '../services/profile_service.dart';
import '../theme/app_theme.dart';
import '../utils/validators.dart';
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
class EditProfileScreen extends StatefulWidget {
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
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _usernameController;
  late final TextEditingController _phoneController;

  bool _saving = false;
  bool _photoBusy = false;
  String? _error;
  late CitizenAvatarColor _avatarColor;
  late CitizenLocation? _location;
  late Set<NotificationChannel> _channels;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
    _usernameController = TextEditingController(text: widget.initialUsername);
    _phoneController = TextEditingController(text: widget.initialPhone);
    _avatarColor = widget.initialAvatarColor;
    _location = widget.initialLocation;
    _channels = Set<NotificationChannel>.from(widget.initialChannels);
    if (_channels.isEmpty) _channels = {NotificationChannel.push};
  }

  @override
  void dispose() {
    _nameController.dispose();
    _usernameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  /// True when any field differs from the values the screen opened with, so
  /// the floating save bar only appears once there is something to save.
  bool get _dirty {
    if (_nameController.text.trim() != widget.initialName.trim()) return true;
    if (_usernameController.text.trim() != widget.initialUsername.trim()) {
      return true;
    }
    if (_phoneController.text.trim() != widget.initialPhone.trim()) return true;
    if (_avatarColor != widget.initialAvatarColor) return true;
    if (!_sameLocation(_location, widget.initialLocation)) return true;
    return !_sameChannels(_channels, widget.initialChannels);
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

  DateTime? get _unlocksAt =>
      widget.usernameChangedAt?.add(AuthService.usernameChangeInterval);

  bool get _usernameLocked {
    final unlocksAt = _unlocksAt;
    return unlocksAt != null && DateTime.now().isBefore(unlocksAt);
  }

  int get _daysUntilUnlock {
    final unlocksAt = _unlocksAt;
    if (unlocksAt == null) return 0;
    final remaining = unlocksAt.difference(DateTime.now());
    return (remaining.inSeconds / Duration.secondsPerDay).ceil().clamp(0, 7);
  }

  void _showMessage(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _changePhoto() async {
    if (_photoBusy) return;
    final bytes = await pickAvatarPhoto(context, picker: widget.imagePicker);
    if (bytes == null || !mounted) return;

    setState(() => _photoBusy = true);
    try {
      await ProfileService.instance.saveAvatarBytes(bytes);
      _showMessage('Profile photo updated.');
    } on AvatarUploadException {
      _showMessage(
        'Photo saved on this device, but the cloud upload failed. '
        'Check your connection and try again.',
      );
    } catch (_) {
      _showMessage('Could not update your photo. Please try again.');
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  Future<void> _removePhoto() async {
    if (_photoBusy) return;
    setState(() => _photoBusy = true);
    try {
      await ProfileService.instance.resetAvatar();
      _showMessage('Profile photo removed.');
    } catch (_) {
      _showMessage('Could not remove your photo.');
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  Future<void> _pickWard() async {
    HapticFeedback.selectionClick();
    final picked = await showWardPicker(
      context,
      initialMunicipality: _location?.municipality,
      fix: _location == null
          ? null
          : (latitude: _location!.latitude, longitude: _location!.longitude),
    );
    if (picked == null || !mounted) return;
    setState(() => _location = picked);
  }

  Future<void> _save() async {
    if (_saving) return;
    final form = _formKey.currentState;
    if (form == null || !form.validate()) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await widget.authService.saveCitizenProfile(
        name: _nameController.text,
        username: _usernameController.text,
        phone: _phoneController.text,
        avatarColor: _avatarColor.key,
      );

      // Keep the cached copy used by the home feed and the account sheet in
      // sync, then persist the ward and channels next to the profile.
      try {
        await ProfileService.instance.updateDisplayName(_nameController.text);
      } catch (_) {
        // Name validation already passed; a cache failure must not block save.
      }
      final location = _location;
      if (location != null) {
        await widget.authService.saveLocation(location);
      }
      await ProfileService.instance.updatePreferences(
        homeWard: location?.ward,
        homeMunicipality:
            location?.municipality ?? 'Kathmandu Metropolitan City',
        notificationChannels: _channels,
      );

      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on UsernameUnavailable {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = context.l10n.usernameTaken;
      });
    } on UsernameCooldown catch (error) {
      if (!mounted) return;
      final days =
          (error.availableAt.difference(DateTime.now()).inSeconds /
                  Duration.secondsPerDay)
              .ceil()
              .clamp(1, 7)
              .toString();
      setState(() {
        _saving = false;
        _error = context.l10n.usernameLocked(days);
      });
    } on AuthFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'We could not save your profile. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final location = _location;

    return Scaffold(
      body: NsBackground(
        ambientGlow: true,
        child: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(20, 8, 20, _dirty ? 118 : 28),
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
                            _buildPhotoCard(strings),
                            const SizedBox(height: 16),
                            NsCard(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const _SectionLabel('About you'),
                                  const SizedBox(height: 14),
                                  NsTextField(
                                    controller: _nameController,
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
                                    onChanged: (_) => _onFieldChanged(),
                                  ),
                                  const SizedBox(height: 14),
                                  NsTextField(
                                    controller: _usernameController,
                                    label: strings.username,
                                    hint: strings.usernameHint,
                                    icon: Icons.alternate_email_rounded,
                                    textInputAction: TextInputAction.next,
                                    validator: (value) => Validators.username(
                                      value,
                                      strings: strings,
                                    ),
                                    autocorrect: false,
                                    enabled: !_usernameLocked,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.allow(
                                        RegExp(r'[a-zA-Z0-9._]'),
                                      ),
                                    ],
                                    helper: _usernameLocked
                                        ? strings.usernameLocked(
                                            '$_daysUntilUnlock',
                                          )
                                        : strings.usernameChangeReady,
                                    onChanged: (_) => _onFieldChanged(),
                                  ),
                                  const SizedBox(height: 14),
                                  NsTextField(
                                    controller: _phoneController,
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
                                    onChanged: (_) => _onFieldChanged(),
                                    onFieldSubmitted: (_) => _save(),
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
                                      onTap: _pickWard,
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
                                          selected: _channels.contains(channel),
                                          showCheckmark: true,
                                          checkmarkColor: tokens.accentText,
                                          selectedColor: tokens.mint,
                                          backgroundColor: tokens.surfaceSoft,
                                          side: BorderSide(
                                            color: _channels.contains(channel)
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
                                            setState(() {
                                              if (selected) {
                                                _channels.add(channel);
                                              } else if (_channels.length > 1) {
                                                _channels.remove(channel);
                                              }
                                            });
                                          },
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            if (_error != null) ...[
                              const SizedBox(height: 14),
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  _error!,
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
              if (_dirty)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _SaveBar(
                    label: strings.profileSetupSave,
                    saving: _saving,
                    onSave: _save,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPhotoCard(AppStrings strings) {
    final tokens = NsColors.of(context);

    return NsCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SectionLabel('Profile photo'),
          const SizedBox(height: 12),
          ValueListenableBuilder<UserProfile?>(
            valueListenable: ProfileService.instance.notifier,
            builder: (context, live, _) {
              final hasPhoto = live?.hasCustomAvatar == true;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      NsUserAvatar(
                        profile: live,
                        color: _avatarColor,
                        initials: _initials,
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
                              isLoading: _photoBusy,
                              onPressed: _photoBusy ? null : _changePhoto,
                            ),
                            if (hasPhoto) ...[
                              const SizedBox(height: 4),
                              TextButton.icon(
                                key: const Key('edit-profile-photo-remove'),
                                onPressed: _photoBusy ? null : _removePhoto,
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
                      selected: _avatarColor,
                      initials: _initials,
                      onSelected: (color) {
                        HapticFeedback.selectionClick();
                        setState(() => _avatarColor = color);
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

  void _onFieldChanged() {
    setState(() {
      _error = null;
    });
  }

  String get _initials {
    final parts = _nameController.text
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'NS';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }
}

/// Floating save bar: it only exists while the form differs from what the
/// screen opened with, so a clean profile has nothing to submit.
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
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border(top: BorderSide(color: tokens.border, width: 1.2)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.08),
            offset: const Offset(0, -6),
            blurRadius: 18,
          ),
        ],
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
        fontWeight: FontWeight.w900,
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
              fontWeight: FontWeight.w900,
              letterSpacing: -0.4,
              color: tokens.heading,
            ),
          ),
        ),
      ],
    );
  }
}
