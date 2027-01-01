import 'dart:async';

import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../viewmodel/staff_home_view_model.dart';
import '../viewmodel/ward_triage_view_model.dart';
import '../constants/app_strings.dart';
import '../model/user_profile.dart';
import '../model/civic_report.dart';
import '../repo/emergency_alert_coordinator.dart';
import '../repo/emergency_alert_service.dart';
import '../repo/push_token_service.dart';
import '../repo/emergency_dispatch_sender.dart';
import '../repo/staff_auth_service.dart';
import '../model/emergency_alert.dart';
import '../repo/profile_service.dart';
import '../constants/app_theme.dart';
import '../widgets/ns_app_lock_prompt.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_entrance.dart';
import '../widgets/ns_ios_widgets.dart';
import '../widgets/ns_user_avatar.dart';
import '../repo/account_switcher_service.dart';
import '../widgets/ns_remember_me_notification.dart';
import '../widgets/ns_route.dart';
import '../widgets/ward_triage_dashboard.dart';
import 'settings_screen.dart';
import 'staff_login_screen.dart';

/// Ward staff dashboard: the citizen home's layout and navigation, with ward
/// work instead of citizen reporting.
class StaffHomeScreen extends StatelessWidget {
  const StaffHomeScreen({
    super.key,
    required this.staffIdentifier,
    this.isPhone = false,
    this.showRememberMePrompt = false,
    this.triageViewModel,
  });

  final String staffIdentifier;
  final bool isPhone;
  final bool showRememberMePrompt;
  final WardTriageViewModel? triageViewModel;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<StaffHomeViewModel>(
      create: (_) =>
          StaffHomeViewModel(staffIdentifier: staffIdentifier, isPhone: isPhone)
            ..start(),
      child: Builder(
        builder: (context) =>
            ChangeNotifierProxyProvider<
              StaffHomeViewModel,
              WardTriageViewModel
            >(
              create: (_) => triageViewModel ?? WardTriageViewModel(),
              update: (_, staffViewModel, triageViewModel) {
                final viewModel = triageViewModel!;
                final wardNumber = staffViewModel.assignedWard;
                if (wardNumber != null) viewModel.bindToWard(wardNumber);
                return viewModel;
              },
              child: _StaffHomeView(
                staffIdentifier: staffIdentifier,
                isPhone: isPhone,
                showRememberMePrompt: showRememberMePrompt,
              ),
            ),
      ),
    );
  }
}

class _StaffHomeView extends StatefulWidget {
  const _StaffHomeView({
    required this.staffIdentifier,
    required this.isPhone,
    required this.showRememberMePrompt,
  });

  final String staffIdentifier;
  final bool isPhone;
  final bool showRememberMePrompt;

  @override
  State<_StaffHomeView> createState() => _StaffHomeViewState();
}

class _StaffHomeViewState extends State<_StaffHomeView> {
  @override
  void initState() {
    super.initState();
    // US-38: this ward officer workspace receives emergency responder alerts.
    // Mark ready and prepare the responder channel in the same post-frame
    // callback, after the navigator exists. Preparing after readiness lets a
    // cold-start tap open the modal instead of being queued and cancelled.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      EmergencyAlertCoordinator.instance.markResponderReady();
      unawaited(EmergencyAlertService.instance.prepareForResponder());
      // US-38: ward officers register as emergency responders. Mirror the
      // field-worker flow so a cold start that missed startup registration
      // still ends with a registered device.
      unawaited(PushTokenService.instance.startForSignedInResponder());
    });
    unawaited(_loadOfficerProfile());
    if (widget.showRememberMePrompt) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _maybePromptRememberMe();
      });
    }
  }

  @override
  void dispose() {
    EmergencyAlertCoordinator.instance.markResponderNotReady();
    super.dispose();
  }

  Future<void> _loadOfficerProfile() async {
    try {
      final profile = await const StaffAuthService().loadStaffProfile();
      if (!mounted) return;
      final ward = profile.assignedWard;
      if (ward == null) return;
      // Re-assert readiness and recover any emergency dispatch that was
      // skipped because this device was not registered or ready when the
      // report was submitted.
      EmergencyAlertCoordinator.instance.markResponderReady();
      unawaited(EmergencyAlertService.instance.prepareForResponder());
      unawaited(PushTokenService.instance.startForSignedInResponder());
      await _recoverPendingEmergencyAlerts(ward);
    } catch (_) {
      // Best effort: registration and recovery must never break the dashboard.
    }
  }

  Future<void> _recoverPendingEmergencyAlerts(int ward) async {
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('reports')
          .where('ward', isEqualTo: ward)
          .where('isEmergency', isEqualTo: true)
          .get();
      for (final doc in snapshot.docs) {
        final data = doc.data();
        final reportStatus = (data['status'] ?? '').toString();
        if (reportStatus == SubmittedReport.statusResolved ||
            reportStatus == SubmittedReport.statusRejected ||
            reportStatus == SubmittedReport.statusCancelled) {
          EmergencyAlertCoordinator.instance
              .dismissRejectedReport(doc.id);
          continue;
        }
        final payload = EmergencyAlertPayload(
          reportId: doc.id,
          trackingCode: (data['trackingCode'] ?? '').toString(),
          category: (data['subcategory'] ?? data['category'] ?? '').toString(),
          severity: 'critical',
          latitude: (data['latitude'])?.toString(),
          longitude: (data['longitude'])?.toString(),
          title:
              'EMERGENCY HAZARD: ${(data['category'] ?? '').toString()}',
          body: (data['description'] ?? '').toString(),
        );
        if (payload.reportId.isEmpty) continue;
        EmergencyAlertCoordinator.instance.handleAlert(payload);
        unawaited(const EmergencyDispatchSender().dispatch(reportId: doc.id));
      }
    } catch (_) {
      // Recovery is best effort.
    }
  }

  Future<void> _maybePromptRememberMe() async {
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    final remembered = await showRememberMeNotification(
      context: context,
      isStaff: true,
      staffIdentifier: widget.staffIdentifier,
      isPhone: widget.isPhone,
    );
    if (!mounted || remembered != true) return;

    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;
    await showAppLockOffer(context: context, isStaff: true);
  }

  void _selectTab(StaffHomeViewModel vm, int index) {
    if (index == vm.tab) return;
    HapticFeedback.selectionClick();
    vm.selectTab(index);
  }

  Future<void> _signOut(StaffHomeViewModel vm) async {
    await EmergencyAlertCoordinator.instance.clearPending();
    await AccountSwitcherService.instance.clearAll();
    await vm.signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      NsPageRoute<void>(
        style: NsTransitionStyle.fade,
        builder: (_) => const StaffLoginScreen(),
      ),
      (route) => false,
    );
  }

  Future<void> _openSettings() async {
    await Navigator.of(
      context,
    ).push(NsPageRoute<void>(builder: (_) => const SettingsScreen()));
  }

  Future<void> _showAccountSheet(StaffHomeViewModel vm) async {
    HapticFeedback.selectionClick();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => _StaffAccountSheet(
        identifier: widget.staffIdentifier,
        isPhone: widget.isPhone,
        onOpenSettings: () {
          Navigator.of(sheetContext).pop();
          _openSettings();
        },
        onSignOut: () {
          Navigator.of(sheetContext).pop();
          _signOut(vm);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<StaffHomeViewModel>();
    final triageViewModel = context.watch<WardTriageViewModel>();
    return Scaffold(
      bottomNavigationBar: _StaffNavBar(
        index: vm.tab,
        unreadCount: triageViewModel.unreadCount,
        priorityCount: triageViewModel.priorityReports.length,
        onSelected: (index) => _selectTab(vm, index),
      ),
      body: NsBackground(
        staff: true,
        ambientGlow: true,
        child: SafeArea(
          bottom: false,
          child: NsEntrance(
            child: switch (vm.tab) {
              1 => _buildReports(context, vm),
              2 => _buildPriority(context, vm),
              3 => _buildProfile(context, vm),
              _ => _buildHome(context, vm),
            },
          ),
        ),
      ),
    );
  }

  Widget _page(List<Widget> children) {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }

  String _wardText(StaffHomeViewModel vm, AppStrings strings) =>
      vm.wardLabel ?? strings.staffWardLabel;

  Widget _buildHome(BuildContext context, StaffHomeViewModel vm) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final triage = context.watch<WardTriageViewModel>();
    final queueCount = triage.totalWardReports;
    final unread = triage.unreadCount;

    return _page([
      _StaffTopBar(
        title: strings.staffWorkspace,
        onAccount: () => _showAccountSheet(vm),
      ),
      const SizedBox(height: 18),
      _WardPills(
        ward: _wardText(vm, strings),
        badge: strings.staffBadgeShort,
      ),
      const SizedBox(height: 26),
      const NsIosSectionTitle('Ward queue'),
      NsIosGroup(
        children: [
          NsIosRow(
            key: const Key('staff-home-reports'),
            icon: Icons.assignment_rounded,
            title: strings.staffWardReports,
            trailing: Text(
              '$queueCount',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
            chevron: true,
            onTap: () => _selectTab(vm, 1),
          ),
          if (unread > 0)
            NsIosRow(
              key: const Key('staff-home-unread'),
              icon: Icons.mark_email_unread_rounded,
              title: 'New reports',
              trailing: NsChip(
                label: '$unread new',
                tone: NsChipTone.sun,
                compact: true,
              ),
              chevron: true,
              onTap: () => _selectTab(vm, 1),
            ),
        ],
      ),
    ]);
  }

  Widget _buildReports(BuildContext context, StaffHomeViewModel vm) {
    final strings = context.l10n;
    final triage = context.watch<WardTriageViewModel>();

    return _page([
      _StaffTopBar(
        title: strings.staffWardReports,
        onAccount: () => _showAccountSheet(vm),
      ),
      const SizedBox(height: 18),
      WardTriageDashboard(viewModel: triage, wardLabel: vm.wardLabel),
    ]);
  }

  Widget _buildPriority(BuildContext context, StaffHomeViewModel vm) {
    final strings = context.l10n;
    final triage = context.watch<WardTriageViewModel>();

    return _page([
      _StaffTopBar(
        title: strings.navPriority,
        onAccount: () => _showAccountSheet(vm),
      ),
      const SizedBox(height: 18),
      WardPriorityDashboard(viewModel: triage),
    ]);
  }

  Widget _buildProfile(BuildContext context, StaffHomeViewModel vm) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final valueStyle = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w500,
      color: tokens.muted,
    );

    return _page([
      _StaffTopBar(
        title: strings.staffProfileTitle,
        onAccount: () => _showAccountSheet(vm),
      ),
      const SizedBox(height: 22),
      const NsIosSectionTitle('Account'),
      NsIosGroup(
        children: [
          NsIosRow(
            icon: Icons.badge_rounded,
            title: strings.staffAccessLevel,
            trailing: _TrailingValue(strings.staffBadge, style: valueStyle),
          ),
          NsIosRow(
            icon: Icons.location_on_rounded,
            title: strings.staffAssignedWard,
            trailing: _TrailingValue(
              _wardText(vm, strings),
              style: valueStyle,
            ),
          ),
          NsIosRow(
            icon: widget.isPhone
                ? Icons.phone_android_rounded
                : Icons.alternate_email_rounded,
            title: strings.staffSignedInLabel,
            trailing: _TrailingValue(
              widget.staffIdentifier,
              style: valueStyle,
            ),
          ),
        ],
      ),
      const SizedBox(height: 26),
      NsIosGroup(
        children: [
          NsIosRow(
            icon: Icons.tune_rounded,
            title: strings.settings,
            chevron: true,
            onTap: _openSettings,
          ),
          NsIosRow(
            icon: Icons.logout_rounded,
            title: strings.signOutOfStaff,
            danger: true,
            onTap: () => _signOut(vm),
          ),
        ],
      ),
    ]);
  }
}

class _TrailingValue extends StatelessWidget {
  const _TrailingValue(this.value, {required this.style});

  final String value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 170),
      child: Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.right,
        style: style,
      ),
    );
  }
}

class _StaffTopBar extends StatelessWidget {
  const _StaffTopBar({required this.title, this.onAccount});

  final String title;
  final VoidCallback? onAccount;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 28,
              height: 1.1,
              fontWeight: FontWeight.w700,
              color: tokens.heading,
              letterSpacing: -0.6,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Semantics(
          button: true,
          label: 'Account',
          child: _StaffAvatarButton(
            key: const Key('staff-open-account'),
            onTap: onAccount ?? () {},
          ),
        ),
      ],
    );
  }
}

class _StaffAvatarButton extends StatelessWidget {
  const _StaffAvatarButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ValueListenableBuilder<UserProfile?>(
      valueListenable: ProfileService.instance.notifier,
      builder: (context, profile, _) {
        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: profile?.hasCustomAvatar == true
                ? NsUserAvatar(profile: profile, size: 44)
                : Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: isDark ? tokens.mint : AppColors.forest,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isDark
                            ? tokens.accentText.withValues(alpha: 0.7)
                            : AppColors.primaryLight,
                        width: 2,
                      ),
                    ),
                    child: Icon(
                      Icons.badge_rounded,
                      size: 20,
                      color: isDark ? tokens.accentText : Colors.white,
                    ),
                  ),
          ),
        );
      },
    );
  }
}

/// Ward and role labels under the page title.
class _WardPills extends StatelessWidget {
  const _WardPills({required this.ward, required this.badge});

  final String ward;
  final String badge;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final wardBorder = AppColors.primary.withValues(
      alpha: isDark ? 0.65 : 0.35,
    );

    return Row(
      children: [
        Flexible(
          child: Container(
            key: const Key('staff-ward-pill'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: tokens.mint,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: wardBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.location_on_rounded,
                  size: 15,
                  color: tokens.accentText,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    ward,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.1,
                      color: tokens.accentText,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: tokens.hairline),
          ),
          child: Text(
            badge,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: tokens.muted,
            ),
          ),
        ),
      ],
    );
  }
}

class _StaffNavBar extends StatelessWidget {
  const _StaffNavBar({
    required this.index,
    required this.onSelected,
    this.unreadCount = 0,
    this.priorityCount = 0,
  });

  final int index;
  final ValueChanged<int> onSelected;
  final int unreadCount;
  final int priorityCount;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;

    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: tokens.surface,
          border: Border(
            top: BorderSide(color: tokens.hairline, width: 0.66),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
        child: Row(
          children: [
            _NavItem(
              icon: Icons.home_outlined,
              activeIcon: Icons.home_rounded,
              label: strings.navHome,
              active: index == 0,
              onTap: () => onSelected(0),
            ),
            _NavItem(
              icon: Icons.assignment_outlined,
              activeIcon: Icons.assignment_rounded,
              label: strings.navReports,
              active: index == 1,
              badgeCount: unreadCount,
              onTap: () => onSelected(1),
            ),
            _NavItem(
              icon: Icons.bolt_outlined,
              activeIcon: Icons.bolt_rounded,
              label: strings.navPriority,
              active: index == 2,
              badgeCount: priorityCount,
              badgeKey: const Key('staff-priority-badge'),
              onTap: () => onSelected(2),
            ),
            _NavItem(
              icon: Icons.person_outline_rounded,
              activeIcon: Icons.person_rounded,
              label: strings.navProfile,
              active: index == 3,
              onTap: () => onSelected(3),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.activeIcon,
    this.badgeCount = 0,
    this.badgeKey = const Key('staff-reports-unread-badge'),
  });

  final IconData icon;
  final IconData? activeIcon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final int badgeCount;
  final Key badgeKey;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = active ? tokens.accentText : tokens.muted;

    return Expanded(
      child: Semantics(
        button: true,
        selected: active,
        label: label,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOut,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 17,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: active ? tokens.mint : Colors.transparent,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: active
                            ? AppColors.primary.withValues(
                                alpha: isDark ? 0.65 : 0.4,
                              )
                            : Colors.transparent,
                        width: 1.5,
                      ),
                    ),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Icon(
                          active ? (activeIcon ?? icon) : icon,
                          size: 21,
                          color: color,
                        ),
                        if (badgeCount > 0)
                          Positioned(
                            top: -5,
                            right: -9,
                            child: Container(
                              key: badgeKey,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.error,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                badgeCount > 99 ? '99+' : '$badgeCount',
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: color,
                      letterSpacing: 0.1,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StaffAccountSheet extends StatelessWidget {
  const _StaffAccountSheet({
    required this.identifier,
    required this.isPhone,
    required this.onOpenSettings,
    required this.onSignOut,
  });

  final String identifier;
  final bool isPhone;
  final VoidCallback onOpenSettings;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final profile = ProfileService.instance.notifier.value;
    final displayTitle = (profile?.displayName.trim().isNotEmpty == true)
        ? profile!.displayName.trim()
        : strings.staffWorkspace;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 4, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                profile?.hasCustomAvatar == true
                    ? NsUserAvatar(profile: profile, size: 50)
                    : Container(
                        width: 50,
                        height: 50,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: tokens.mint,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Theme.of(context).colorScheme.primary,
                            width: 2,
                          ),
                        ),
                        child: Icon(
                          isPhone
                              ? Icons.phone_android_rounded
                              : Icons.badge_rounded,
                          size: 24,
                          color: tokens.accentText,
                        ),
                      ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: tokens.heading,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        identifier,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            NsIosGroup(
              children: [
                NsIosRow(
                  key: const Key('staff-open-settings'),
                  icon: Icons.tune_rounded,
                  title: strings.settings,
                  chevron: true,
                  onTap: onOpenSettings,
                ),
                NsIosRow(
                  icon: Icons.logout_rounded,
                  title: strings.signOutOfStaff,
                  danger: true,
                  onTap: onSignOut,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
