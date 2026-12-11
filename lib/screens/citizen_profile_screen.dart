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
import '../widgets/ns_bottom_nav.dart';
import '../widgets/ns_mascot.dart';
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

/// The citizen's own profile: a large title, a centred identity block with
/// their photo, handle and ward, one pill action to edit it all, then grouped
/// settings rows and the civic activity list.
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
      case ReportAction.deleteNow:
        await _deleteWithdrawnReport(context, vm, fresh);
      case ReportAction.details:
      case ReportAction.share:
        break;
    }
  }

  /// Permanently deletes a withdrawn report during its restore window, so the
  /// citizen does not have to wait out the 10-day withdrawal period.
  Future<void> _deleteWithdrawnReport(
    BuildContext context,
    CitizenProfileViewModel vm,
    SubmittedReport report,
  ) async {
    HapticFeedback.selectionClick();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.l10n.reportDeleteNow),
        content: Text(context.l10n.reportDeleteNowHint),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(context.l10n.reportDeleteNow),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final status = await vm.delete(report);
    if (!context.mounted) return;
    _showReportMessage(context, switch (status) {
      ProfileDeleteStatus.deleted => context.l10n.reportDeleted,
      ProfileDeleteStatus.locked => context.l10n.reportLockedHint,
      ProfileDeleteStatus.failed => context.l10n.reportDeleteFailed,
    });
  }

  /// Puts a withdrawn report back on the community feed while its 10-day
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

  /// Withdraws a report after the citizen confirms, or permanently deletes
  /// it right away when that is what they chose.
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
    final choice = await showReportWithdrawSheet(context, report);
    if (choice != ReportWithdrawChoice.withdraw &&
        choice != ReportWithdrawChoice.deleteNow) {
      return;
    }
    if (!context.mounted) return;

    if (choice == ReportWithdrawChoice.deleteNow) {
      final status = await vm.delete(report);
      if (!context.mounted) return;
      _showReportMessage(context, switch (status) {
        ProfileDeleteStatus.deleted => context.l10n.reportDeleted,
        ProfileDeleteStatus.locked => context.l10n.reportLockedHint,
        ProfileDeleteStatus.failed => context.l10n.reportDeleteFailed,
      });
      return;
    }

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
                          const SizedBox(height: 26),
                          _SectionHeader(
                            title: strings.profileActivity,
                            trailing: '${vm.reportCount}',
                          ),
                          const SizedBox(height: 8),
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
  const _SectionHeader({required this.title, this.trailing});

  final String title;
  final String? trailing;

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
          if (trailing != null)
            Text(
              trailing!,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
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
        padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: tokens.hairline, width: 1),
        ),
        child: Row(
          children: [
            Icon(Icons.cloud_off_rounded, size: 19, color: tokens.accentText),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.offlineReportsTitle,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                      color: tokens.heading,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    strings.offlineReportsWaiting(count),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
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
    final photo = report.thumbnailUrl ?? report.photoUrl;
    final place = report.locationLabel ?? report.coordinates;
    final created = report.createdAt.toLocal();
    final (statusLabel, statusColor) = _statusStyle(strings, tokens);
    final reason = report.cancellationReason?.trim();

    return Container(
      key: Key('profile-report-${report.id}'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.hairline, width: 1),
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
                  width: 62,
                  height: 62,
                  child: photo == null || photo.isEmpty
                      ? Container(
                          color: tokens.surfaceSoft,
                          child: Icon(
                            report.category.icon,
                            size: 22,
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
                              size: 22,
                              color: tokens.heading,
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 12),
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
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.2,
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
                        fontSize: 12.5,
                        height: 1.35,
                        fontWeight: FontWeight.w500,
                        color: tokens.muted,
                      ),
                    ),
                    if (place.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.place_outlined,
                            size: 11,
                            color: tokens.muted,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              place,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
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
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: statusColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          statusLabel,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: tokens.ink,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            '· ${_metaLine(strings, created)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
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
                const SizedBox(height: 10),
                _CardNote(
                  icon: Icons.block_rounded,
                  text: '\u201c$reason\u201d',
                  italic: true,
                ),
              ],
              const SizedBox(height: 10),
              _CardNote(
                icon: report.canRestore
                    ? Icons.restore_rounded
                    : Icons.lock_outline_rounded,
                text: report.canRestore
                    ? strings.reportRestoreHint(report.restoreDaysLeft)
                    : strings.reportRestoreExpired,
              ),
            ] else if (!report.isPending) ...[
              const SizedBox(height: 10),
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

  (String, Color) _statusStyle(AppStrings strings, NsColors tokens) {
    return switch (report.status) {
      SubmittedReport.statusPending => (
        strings.reportStatusPending,
        tokens.muted,
      ),
      SubmittedReport.statusUnderReview => (
        strings.reportStatusUnderReview,
        AppColors.sky,
      ),
      SubmittedReport.statusAssigned => (
        strings.reportStatusAssigned,
        AppColors.sun,
      ),
      SubmittedReport.statusResolved => (
        strings.reportStatusResolved,
        tokens.accentText,
      ),
      SubmittedReport.statusCancelled => (
        strings.reportStatusCancelled,
        tokens.muted,
      ),
      _ => (strings.reportStatusSubmitted, AppColors.sun),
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
      color: Colors.transparent,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: busy ? null : onPressed,
        child: SizedBox(
          width: 32,
          height: 32,
          child: busy
              ? Padding(
                  padding: const EdgeInsets.all(9),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: tokens.accentText,
                  ),
                )
              : Icon(
                  Icons.more_horiz_rounded,
                  size: 19,
                  color: tokens.muted,
                ),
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
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: tokens.surfaceSoft,
        borderRadius: BorderRadius.circular(12),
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
                fontSize: 11.5,
                height: 1.35,
                fontStyle: italic ? FontStyle.italic : FontStyle.normal,
                fontWeight: FontWeight.w500,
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

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.hairline, width: 1),
      ),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: tokens.surfaceSoft,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: loading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    )
                  : const NsMascot(
                      size: 46,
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
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                    color: tokens.heading,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  strings.profileActivityEmptyBody,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    fontWeight: FontWeight.w500,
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
