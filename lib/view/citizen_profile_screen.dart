import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../viewmodel/citizen_profile_view_model.dart';
import '../constants/app_strings.dart';
import '../model/citizen_avatar.dart';
import '../model/user_profile.dart';
import '../repo/auth_service.dart';
import '../constants/app_theme.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_bottom_nav.dart';
import '../widgets/ns_primary_button.dart';
import '../widgets/ns_route.dart';
import '../widgets/ns_user_avatar.dart';
import '../widgets/ns_ward_picker.dart';
import 'edit_profile_screen.dart';
import 'feed_screen.dart';
import 'map_screen.dart';

/// The citizen's own profile: a large title, a centred identity block with
/// their photo, handle and ward, one pill action to edit it all, then grouped
/// settings rows. The report history lives in its own My Reports screen.
///
/// The bottom navigation stays visible, so leaving is a tab tap rather than a
/// back arrow.
class CitizenProfileScreen extends StatelessWidget {
  const CitizenProfileScreen({
    super.key,
    this.authService = const AuthService(),
    this.initialName,
    this.onOpenAccountMenu,
    this.onOpenFeed,
    this.onProfileChanged,
    this.showBottomNav = true,
  });

  final AuthService authService;

  /// Value already loaded by the home screen, shown before Firestore replies.
  final String? initialName;

  /// Opens the account actions sheet (settings, sign out, delete profile).
  final VoidCallback? onOpenAccountMenu;

  /// Opens the community feed after this screen pops.
  final VoidCallback? onOpenFeed;

  /// Called with the new display name after a successful edit.
  final ValueChanged<String>? onProfileChanged;

  /// False when the screen is hosted inside the persistent tab shell, which
  /// owns the single bottom navigation bar.
  final bool showBottomNav;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<CitizenProfileViewModel>(
      create: (_) => CitizenProfileViewModel(
        authService: authService,
        initialName: initialName,
      )..start(),
      child: _CitizenProfileView(
        authService: authService,
        onOpenAccountMenu: onOpenAccountMenu,
        onOpenFeed: onOpenFeed,
        onProfileChanged: onProfileChanged,
        showBottomNav: showBottomNav,
      ),
    );
  }
}

class _CitizenProfileView extends StatelessWidget {
  const _CitizenProfileView({
    required this.authService,
    this.onOpenAccountMenu,
    this.onOpenFeed,
    this.onProfileChanged,
    this.showBottomNav = true,
  });

  final AuthService authService;
  final VoidCallback? onOpenAccountMenu;
  final VoidCallback? onOpenFeed;
  final ValueChanged<String>? onProfileChanged;
  final bool showBottomNav;

  Future<void> _openEditProfile(
    BuildContext context,
    CitizenProfileViewModel vm,
  ) async {
    HapticFeedback.selectionClick();
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => EditProfileScreen(
          authService: authService,
          initialName: vm.name ?? '',
          initialUsername: vm.username ?? '',
          initialPhone: vm.phone ?? '',
          usernameChangedAt: vm.usernameChangedAt,
          initialAvatarColor: vm.avatarColor,
          initialLocation: vm.location,
          initialChannels:
              vm.profile?.notificationChannels ??
              const {NotificationChannel.push},
        ),
      ),
    );
    if (saved != true || !context.mounted) return;

    await vm.load();
    if (!context.mounted) return;
    onProfileChanged?.call(vm.displayName);
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(context.l10n.profileSaved)));
  }

  /// Lets the citizen correct their ward straight from the profile, instead of
  /// having to go back to the home screen first.
  Future<void> _changeWard(
    BuildContext context,
    CitizenProfileViewModel vm,
  ) async {
    HapticFeedback.selectionClick();
    final picked = await showWardPicker(
      context,
      initialMunicipality:
          vm.location?.municipality ?? vm.profile?.homeMunicipality,
    );
    if (picked == null || !context.mounted) return;

    final saved = await vm.changeWard(picked);
    if (!context.mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            !AuthService.isConfigured || saved == true
                ? context.l10n.wardSavedProfile
                : context.l10n.wardSyncFailed,
          ),
        ),
      );
  }

  /// Opens the native share sheet with a public link anyone can open.
  Future<void> _shareProfile(
    BuildContext context,
    CitizenProfileViewModel vm,
  ) async {
    HapticFeedback.selectionClick();
    final message = vm.shareText();

    try {
      await SharePlus.instance.share(
        ShareParams(text: message, subject: 'NagarSathi profile'),
      );
    } catch (_) {
      // No share sheet (or a test harness): copying still works.
      await Clipboard.setData(ClipboardData(text: message));
      if (!context.mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(context.l10n.profileLinkCopied)));
    }
  }

  Future<void> _openFeed(BuildContext context) async {
    HapticFeedback.selectionClick();
    if (onOpenFeed != null) {
      final openFeed = onOpenFeed!;
      Navigator.of(context).pop();
      openFeed();
      return;
    }
    await Navigator.of(context)
        .pushReplacement(NsPageRoute<void>(builder: (_) => const FeedScreen()));
  }

  Future<void> _openMap(BuildContext context) async {
    HapticFeedback.selectionClick();
    await Navigator.of(context).push(
      NsPageRoute<void>(
        builder: (_) => MapScreen(onOpenFeed: () => _openFeed(context)),
      ),
    );
  }

  void _onNavSelected(BuildContext context, int index) {
    switch (index) {
      case 0:
        Navigator.of(context).popUntil((route) => route.isFirst);
      case 1:
        _openFeed(context);
      case 2:
        _openMap(context);
      case 3:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final vm = context.watch<CitizenProfileViewModel>();

    return Scaffold(
      bottomNavigationBar: showBottomNav
          ? NsBottomNav(
              activeIndex: 3,
              onSelect: (index) => _onNavSelected(context, index),
            )
          : null,
      body: NsBackground(
        child: SafeArea(
          bottom: false,
          child: ValueListenableBuilder<UserProfile?>(
            valueListenable: vm.profileListenable,
            builder: (context, live, _) {
              return RefreshIndicator(
                color: AppColors.primary,
                onRefresh: vm.load,
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 430),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _LargeTitleBar(
                            title: vm.handle,
                            onMenu: onOpenAccountMenu,
                          ),
                          const SizedBox(height: 18),
                          _buildIdentityCard(context, vm, live, strings),
                          const SizedBox(height: 14),
                          NsPrimaryButton(
                            key: const Key('profile-edit'),
                            label: strings.editProfile,
                            height: 50,
                            applePill: true,
                            color: Theme.of(context).colorScheme.primary,
                            foregroundColor:
                                Theme.of(context).colorScheme.onPrimary,
                            onPressed: () => _openEditProfile(context, vm),
                          ),
                          const SizedBox(height: 22),
                          _buildStatsCard(context, vm, live, strings),
                          const SizedBox(height: 26),
                          _SectionHeader(title: 'Account'),
                          const SizedBox(height: 8),
                          _GroupedCard(
                            children: [
                              _ListRow(
                                key: const Key('profile-share'),
                                icon: Icons.ios_share_rounded,
                                title: strings.shareProfile,
                                onTap: () => _shareProfile(context, vm),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildIdentityCard(
    BuildContext context,
    CitizenProfileViewModel vm,
    UserProfile? live,
    AppStrings strings,
  ) {
    final tokens = NsColors.of(context);
    final name = live?.displayName.trim().isNotEmpty == true
        ? live!.displayName.trim()
        : vm.displayName;
    final ward = vm.location?.ward ?? live?.homeWard;
    final municipality =
        vm.location?.municipality ??
        live?.homeMunicipality ??
        'Kathmandu Metropolitan City';
    final wardLabel = ward == null
        ? strings.setYourLocation
        : '$municipality · Ward $ward';

    return _GroupedCard(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
      children: [
        Center(
          child: _AvatarButton(
            profile: live,
            color: vm.avatarColor,
            initials: vm.initials,
            onTap: () => _openEditProfile(context, vm),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          name,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 22,
            height: 1.2,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.6,
            color: tokens.heading,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          vm.handle,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w500,
            color: tokens.muted,
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: const Key('profile-ward'),
              onTap: () => _changeWard(context, vm),
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                decoration: BoxDecoration(
                  color: tokens.surfaceSoft,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: tokens.hairline, width: 1),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.place_rounded,
                      size: 14,
                      color: tokens.accentText,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        wardLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 15,
                      color: tokens.muted,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStatsCard(
    BuildContext context,
    CitizenProfileViewModel vm,
    UserProfile? live,
    AppStrings strings,
  ) {
    final ward = vm.location?.ward ?? live?.homeWard;

    return _GroupedCard(
      padding: const EdgeInsets.symmetric(vertical: 16),
      children: [
        Row(
          children: [
            _StatTile(value: '${vm.reportCount}', label: strings.profileReports),
            const _StatDivider(),
            _StatTile(
              value: ward == null ? '—' : '$ward',
              label: strings.profileWard,
            ),
            const _StatDivider(),
            _StatTile(
              value: vm.joinedAt == null ? '—' : '${vm.joinedAt!.year}',
              label: strings.profileSince,
            ),
          ],
        ),
      ],
    );
  }

}

/// The iOS large title: heavy, tight, left aligned, with one round button on
/// the trailing edge.
class _LargeTitleBar extends StatelessWidget {
  const _LargeTitleBar({required this.title, this.onMenu});

  final String title;
  final VoidCallback? onMenu;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 34,
              height: 1.1,
              fontWeight: FontWeight.w700,
              letterSpacing: -1.1,
              color: tokens.heading,
            ),
          ),
        ),
        if (onMenu != null) ...[
          const SizedBox(width: 10),
          _CircleButton(
            key: const Key('profile-menu'),
            icon: Icons.more_horiz_rounded,
            onTap: onMenu!,
          ),
        ],
      ],
    );
  }
}

/// A quiet section label above a grouped card, with an optional trailing
/// action or count.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.1,
                color: tokens.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One rounded surface that holds a stack of rows, the way iOS groups list
/// items. Rows draw their own dividers.
class _GroupedCard extends StatelessWidget {
  const _GroupedCard({
    required this.children,
    this.padding = EdgeInsets.zero,
  });

  final List<Widget> children;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      clipBehavior: Clip.antiAlias,
      padding: padding,
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: tokens.hairline, width: 1),
        boxShadow: [
          BoxShadow(
            color: tokens.shadow.withValues(alpha: isDark ? 0.0 : 0.05),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

/// A grouped-list row: tinted icon, label, chevron.
class _ListRow extends StatelessWidget {
  const _ListRow({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: tokens.surfaceSoft,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 16, color: tokens.accentText),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                        color: tokens.heading,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, size: 18, color: tokens.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class _AvatarButton extends StatelessWidget {
  const _AvatarButton({
    required this.profile,
    required this.color,
    required this.initials,
    required this.onTap,
  });

  final UserProfile? profile;
  final CitizenAvatarColor color;
  final String initials;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return SizedBox(
      width: 96,
      height: 96,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              customBorder: const CircleBorder(),
              child: NsUserAvatar(
                profile: profile,
                color: color,
                initials: initials,
                size: 92,
              ),
            ),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: const Key('profile-avatar-edit'),
                onTap: onTap,
                customBorder: const CircleBorder(),
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: tokens.surface,
                    shape: BoxShape.circle,
                    border: Border.all(color: tokens.hairline, width: 1),
                    boxShadow: [
                      BoxShadow(
                        color: tokens.shadow.withValues(alpha: 0.08),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Icon(
                    Icons.photo_camera_rounded,
                    size: 14,
                    color: tokens.accentText,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatDivider extends StatelessWidget {
  const _StatDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 28,
      color: NsColors.of(context).hairline,
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
              color: tokens.heading,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: tokens.muted,
            ),
          ),
        ],
      ),
    );
  }
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({super.key, required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: tokens.surface,
            shape: BoxShape.circle,
            border: Border.all(color: tokens.hairline, width: 1),
          ),
          child: Icon(icon, size: 20, color: tokens.heading),
        ),
      ),
    );
  }
}

