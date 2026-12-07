import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../features/profile/view_models/citizen_profile_view_model.dart';
import '../l10n/app_strings.dart';
import '../models/citizen_avatar.dart';
import '../models/civic_report.dart';
import '../models/user_profile.dart';
import '../services/auth_service.dart';
import '../services/report_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_bottom_nav.dart';
import '../widgets/ns_card.dart';
import '../widgets/ns_mascot.dart';
import '../widgets/ns_outline_button.dart';
import '../widgets/ns_primary_button.dart';
import '../widgets/ns_route.dart';
import '../widgets/ns_user_avatar.dart';
import '../widgets/ns_ward_picker.dart';
import '../widgets/report_actions_sheet.dart';
import '../widgets/report_withdraw_sheet.dart';
import 'edit_profile_screen.dart';
import 'edit_report_screen.dart';
import 'feed_screen.dart';
import 'map_screen.dart';
import 'offline_reports_screen.dart';

/// The citizen's own profile: a header card with their photo, handle and civic
/// stats, one "Edit profile" action that covers photo, name, ward and
/// notification channels, then the civic activity feed.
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

  /// Opens the edit form for a report the ward has not accepted yet.
  Future<void> _editReport(
    BuildContext context,
    CitizenProfileViewModel vm,
    SubmittedReport report,
  ) async {
    HapticFeedback.selectionClick();
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => EditReportScreen(report: report)),
    );
    if (saved == true && context.mounted) {
      _showReportMessage(context, context.l10n.reportEditSaved);
      await vm.loadReports();
    }
  }

  /// Three-dot menu for a report, so Edit and Withdraw stay out of the card
  /// and a long list of reports reads as a calm stack.
  Future<void> _openReportMenu(
    BuildContext context,
    CitizenProfileViewModel vm,
    SubmittedReport report,
  ) async {
    HapticFeedback.selectionClick();
    // Re-read the report so a ward acceptance that landed since the list was
    // loaded hides Edit and Withdraw here as well.
    final fresh = await ReportService.instance.fetchReport(report.id) ?? report;
    if (!context.mounted) return;
    final action = await showReportActionsSheet(context, report: fresh);
    if (!context.mounted || action == null) return;
    switch (action) {
      case ReportAction.edit:
        await _editReport(context, vm, fresh);
      case ReportAction.withdraw:
        await _withdrawReport(context, vm, fresh);
      case ReportAction.restore:
        await _restoreReport(context, vm, fresh);
      case ReportAction.details:
      case ReportAction.share:
        break;
    }
  }

  /// Puts a withdrawn report back on the community feed while its 30-day
  /// restore window is still open.
  Future<void> _restoreReport(
    BuildContext context,
    CitizenProfileViewModel vm,
    SubmittedReport report,
  ) async {
    HapticFeedback.selectionClick();
    try {
      await ReportService.instance.restoreReport(report.id);
      if (!context.mounted) return;
      _showReportMessage(context, context.l10n.reportRestored);
      await vm.loadReports();
    } catch (error) {
      if (!context.mounted) return;
      _showReportMessage(
        context,
        error is ReportActionException
            ? error.message
            : context.l10n.reportRestoreFailed,
      );
    }
  }

  /// Withdraws (deletes) a report after the citizen confirms.
  Future<void> _withdrawReport(
    BuildContext context,
    CitizenProfileViewModel vm,
    SubmittedReport report,
  ) async {
    HapticFeedback.selectionClick();
    // The worker refuses an accepted report too; this keeps the confirmation
    // sheet from opening for one in the first place.
    if (!report.canEditOrWithdraw) {
      _showReportMessage(context, context.l10n.reportLockedHint);
      return;
    }
    final confirmed = await showReportWithdrawSheet(context, report);
    if (confirmed != true || !context.mounted) return;

    final status = await vm.withdraw(report);
    if (!context.mounted) return;
    _showReportMessage(context, switch (status) {
      ProfileWithdrawStatus.withdrew => context.l10n.reportWithdrawn,
      ProfileWithdrawStatus.locked => context.l10n.reportLockedHint,
      ProfileWithdrawStatus.failed => context.l10n.reportWithdrawFailed,
    });
  }

  void _showReportMessage(BuildContext context, String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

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

  /// Shows what is still unsent on this phone, then refreshes the count.
  Future<void> _openOfflineReports(
    BuildContext context,
    CitizenProfileViewModel vm,
  ) async {
    HapticFeedback.selectionClick();
    await Navigator.of(context)
        .push(NsPageRoute<void>(builder: (_) => const OfflineReportsScreen()));
    if (!context.mounted) return;
    unawaited(vm.loadReports());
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
        ambientGlow: true,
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
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 430),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _ProfileBar(
                            title: vm.handle,
                            onMenu: onOpenAccountMenu,
                          ),
                          const SizedBox(height: 18),
                          _buildIdentityCard(context, vm, live, strings),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: NsPrimaryButton(
                                  key: const Key('profile-edit'),
                                  label: strings.editProfile,
                                  icon: Icons.edit_rounded,
                                  height: 46,
                                  onPressed: () =>
                                      _openEditProfile(context, vm),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: NsOutlineButton(
                                  key: const Key('profile-share'),
                                  label: strings.shareProfile,
                                  icon: Icons.ios_share_rounded,
                                  height: 46,
                                  onPressed: () => _shareProfile(context, vm),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 24),
                          _buildPreferencesCard(context, vm, live),
                          const SizedBox(height: 24),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  strings.profileActivity,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -0.4,
                                    color: NsColors.of(context).heading,
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.grid_view_rounded,
                                size: 19,
                                color: NsColors.of(context).muted,
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (vm.pendingCount > 0) ...[
                            _PendingReportsTile(
                              count: vm.pendingCount,
                              onTap: () => _openOfflineReports(context, vm),
                            ),
                            const SizedBox(height: 10),
                          ],
                          if (vm.reports.isEmpty)
                            _ActivityEmptyState(
                              loading: vm.reportsLoading || vm.loading,
                            )
                          else
                            for (final report in vm.reports) ...[
                              _ReportActivityCard(
                                report: report,
                                busy: vm.busyReportId == report.id,
                                onMenu: () =>
                                    _openReportMenu(context, vm, report),
                              ),
                              const SizedBox(height: 10),
                            ],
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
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

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [tokens.surfaceSoft, tokens.surface],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: tokens.border, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.05),
            offset: const Offset(0, 8),
            blurRadius: 20,
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            top: -46,
            right: -34,
            width: 140,
            height: 140,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: tokens.mint.withValues(alpha: isDark ? 0.55 : 0.8),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    _AvatarButton(
                      profile: live,
                      color: vm.avatarColor,
                      initials: vm.initials,
                      onTap: () => _openEditProfile(context, vm),
                    ),
                    const SizedBox(width: 15),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 19,
                              height: 1.15,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.5,
                              color: tokens.heading,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            vm.handle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: tokens.muted,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Material(
                            color: Colors.transparent,
                            child: InkWell(
                              key: const Key('profile-ward'),
                              onTap: () => _changeWard(context, vm),
                              borderRadius: BorderRadius.circular(999),
                              child: Container(
                                padding: const EdgeInsets.fromLTRB(8, 5, 9, 5),
                                decoration: BoxDecoration(
                                  color: tokens.mint,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: tokens.accentText.withValues(
                                      alpha: 0.25,
                                    ),
                                    width: 1.1,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.place_rounded,
                                      size: 13,
                                      color: tokens.accentText,
                                    ),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        wardLabel,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w800,
                                          color: tokens.heading,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(
                                      Icons.edit_location_alt_outlined,
                                      size: 12,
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
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: tokens.border.withValues(alpha: 0.8),
                      width: 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      _StatTile(
                        value: '${vm.reportCount}',
                        label: strings.profileReports,
                      ),
                      _StatDivider(),
                      _StatTile(
                        value: ward == null ? '—' : '$ward',
                        label: strings.profileWard,
                      ),
                      _StatDivider(),
                      _StatTile(
                        value: vm.joinedAt == null
                            ? '—'
                            : '${vm.joinedAt!.year}',
                        label: strings.profileSince,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreferencesCard(
    BuildContext context,
    CitizenProfileViewModel vm,
    UserProfile? live,
  ) {
    final tokens = NsColors.of(context);
    final ward = vm.location?.ward ?? live?.homeWard;
    final municipality =
        vm.location?.municipality ??
        live?.homeMunicipality ??
        'Kathmandu Metropolitan City';
    final channels =
        live?.notificationChannels ?? const <NotificationChannel>{};

    return NsCard(
      key: const Key('profile-preferences'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Your preferences',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.3,
                    color: tokens.heading,
                  ),
                ),
              ),
              TextButton(
                key: const Key('profile-preferences-edit'),
                onPressed: () => _openEditProfile(context, vm),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  'Manage',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    color: tokens.accentText,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _PreferenceTile(
            icon: Icons.location_on_rounded,
            title: 'Home ward',
            value: ward == null ? 'Not set yet' : '$municipality · Ward $ward',
            onTap: () => _changeWard(context, vm),
          ),
          Divider(height: 1, color: tokens.hairline),
          _PreferenceTile(
            icon: Icons.notifications_active_rounded,
            title: 'Notifications',
            value: channels.isEmpty
                ? 'None selected'
                : channels.map((channel) => channel.label).join(' · '),
            onTap: () => _openEditProfile(context, vm),
          ),
        ],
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
      width: 92,
      height: 92,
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
                size: 88,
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
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: tokens.surface,
                    shape: BoxShape.circle,
                    border: Border.all(color: tokens.border, width: 1.3),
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
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 30,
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
              fontSize: 17,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.4,
              color: tokens.heading,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: tokens.muted,
            ),
          ),
        ],
      ),
    );
  }
}

class _PreferenceTile extends StatelessWidget {
  const _PreferenceTile({
    required this.icon,
    required this.title,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: tokens.mint,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 16, color: tokens.accentText),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: tokens.heading,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 18, color: tokens.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileBar extends StatelessWidget {
  const _ProfileBar({required this.title, this.onMenu});

  final String title;
  final VoidCallback? onMenu;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return SizedBox(
      height: 40,
      child: Row(
        children: [
          const SizedBox(width: 40),
          Expanded(
            child: Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.3,
                color: tokens.heading,
              ),
            ),
          ),
          if (onMenu == null)
            const SizedBox(width: 40)
          else
            _CircleButton(
              key: const Key('profile-menu'),
              icon: Icons.more_horiz_rounded,
              onTap: onMenu!,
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
            border: Border.all(color: tokens.border, width: 1.4),
          ),
          child: Icon(icon, size: 20, color: tokens.heading),
        ),
      ),
    );
  }
}

/// Leads from the activity feed to the reports still waiting on this phone.
class _PendingReportsTile extends StatelessWidget {
  const _PendingReportsTile({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;

    return GestureDetector(
      key: const Key('profile-offline-reports'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        decoration: BoxDecoration(
          color: tokens.mint,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: tokens.border, width: 1.2),
        ),
        child: Row(
          children: [
            Icon(Icons.cloud_off_rounded, size: 20, color: tokens.accentText),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.offlineReportsTitle,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w900,
                      color: tokens.heading,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    strings.offlineReportsWaiting(count),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.muted,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 20, color: tokens.muted),
          ],
        ),
      ),
    );
  }
}

/// One report the citizen filed: photo, category, live status and where it
/// is. While the ward has not accepted it the card carries a ⋯ button that
/// opens Edit and Withdraw; afterwards it is read-only.
class _ReportActivityCard extends StatelessWidget {
  const _ReportActivityCard({
    required this.report,
    required this.busy,
    required this.onMenu,
  });

  final SubmittedReport report;
  final bool busy;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final photo = report.thumbnailUrl ?? report.photoUrl;
    final place = report.locationLabel ?? report.coordinates;
    final created = report.createdAt.toLocal();
    final (statusLabel, statusTone) = _statusStyle(strings);
    final reason = report.cancellationReason?.trim();

    return Container(
      key: Key('profile-report-${report.id}'),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            tokens.surface,
            tokens.surfaceSoft.withValues(alpha: isDark ? 0.55 : 0.72),
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.border, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.26 : 0.05),
            offset: const Offset(0, 6),
            blurRadius: 16,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 66,
                  height: 66,
                  child: photo == null || photo.isEmpty
                      ? Container(
                          color: tokens.surfaceSoft,
                          child: Icon(
                            report.category.icon,
                            size: 24,
                            color: tokens.heading,
                          ),
                        )
                      : Image.network(
                          photo,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(
                            color: tokens.surfaceSoft,
                            child: Icon(
                              report.category.icon,
                              size: 24,
                              color: tokens.heading,
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            report.category.label(strings),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w900,
                              color: tokens.heading,
                            ),
                          ),
                        ),
                        if (report.canEditOrWithdraw || report.canRestore) ...[
                          const SizedBox(width: 4),
                          _ReportMenuButton(
                            key: Key('report-actions-${report.id}'),
                            busy: busy,
                            onPressed: onMenu,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      report.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        color: tokens.ink,
                      ),
                    ),
                    if (place.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.place_outlined,
                            size: 11,
                            color: tokens.accentText,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              place,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: tokens.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        NsChip(
                          label: statusLabel,
                          tone: statusTone,
                          compact: true,
                        ),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Text(
                            _metaLine(strings, created),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: tokens.muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (!report.canEditOrWithdraw) ...[
            if (report.isCancelled) ...[
              if (reason != null && reason.isNotEmpty) ...[
                const SizedBox(height: 9),
                _CardNote(
                  icon: Icons.block_rounded,
                  text: '\u201c$reason\u201d',
                  italic: true,
                ),
              ],
              const SizedBox(height: 9),
              _CardNote(
                icon: report.canRestore
                    ? Icons.restore_rounded
                    : Icons.lock_outline_rounded,
                text: report.canRestore
                    ? strings.reportRestoreHint(report.restoreDaysLeft)
                    : strings.reportRestoreExpired,
              ),
            ] else if (!report.isPending) ...[
              const SizedBox(height: 9),
              _CardNote(
                icon: Icons.lock_outline_rounded,
                text: strings.reportLockedHint,
              ),
            ],
          ],
        ],
      ),
    );
  }

  String _metaLine(AppStrings strings, DateTime created) {
    final filed = '${created.day}/${created.month}/${created.year}';
    final editedAt = report.updatedAt;
    if (!report.wasEdited || editedAt == null) return filed;
    return '$filed · ${strings.reportEditedNote(_formatDate(editedAt))}';
  }

  static String _formatDate(DateTime date) {
    final local = date.toLocal();
    return '${local.day}/${local.month}/${local.year}';
  }

  (String, NsChipTone) _statusStyle(AppStrings strings) {
    return switch (report.status) {
      SubmittedReport.statusPending => (
        strings.reportStatusPending,
        NsChipTone.muted,
      ),
      SubmittedReport.statusUnderReview => (
        strings.reportStatusUnderReview,
        NsChipTone.sky,
      ),
      SubmittedReport.statusAssigned => (
        strings.reportStatusAssigned,
        NsChipTone.sun,
      ),
      SubmittedReport.statusResolved => (
        strings.reportStatusResolved,
        NsChipTone.green,
      ),
      SubmittedReport.statusCancelled => (
        strings.reportStatusCancelled,
        NsChipTone.muted,
      ),
      _ => (strings.reportStatusSubmitted, NsChipTone.sun),
    };
  }
}

/// The ⋯ button tucked into a report card. It opens the actions sheet.
class _ReportMenuButton extends StatelessWidget {
  const _ReportMenuButton({
    super.key,
    required this.busy,
    required this.onPressed,
  });

  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Material(
      color: tokens.surface,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: busy ? null : onPressed,
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: tokens.border, width: 1.1),
          ),
          child: busy
              ? Padding(
                  padding: const EdgeInsets.all(9),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: tokens.accentText,
                  ),
                )
              : Icon(Icons.more_horiz_rounded, size: 19, color: tokens.heading),
        ),
      ),
    );
  }
}

/// A quiet tinted strip for a withdrawn reason or a locked-report note.
class _CardNote extends StatelessWidget {
  const _CardNote({
    required this.icon,
    required this.text,
    this.italic = false,
  });

  final IconData icon;
  final String text;
  final bool italic;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Container(
      padding: const EdgeInsets.fromLTRB(9, 7, 10, 7),
      decoration: BoxDecoration(
        color: tokens.surfaceSoft.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.hairline, width: 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 13, color: tokens.muted),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 11,
                height: 1.35,
                fontStyle: italic ? FontStyle.italic : FontStyle.normal,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivityEmptyState extends StatelessWidget {
  const _ActivityEmptyState({required this.loading});

  final bool loading;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.border, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.05),
            offset: const Offset(0, 6),
            blurRadius: 16,
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              color: tokens.mint,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: loading
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    )
                  : const NsMascot(
                      size: 50,
                      mood: NsMascotMood.curious,
                      look: Offset(0, 0.2),
                    ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.profileActivityEmptyTitle,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: tokens.heading,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  strings.profileActivityEmptyBody,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                    color: tokens.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
