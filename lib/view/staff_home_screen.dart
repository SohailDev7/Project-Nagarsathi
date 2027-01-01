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
import '../widgets/ns_logo.dart';
import '../widgets/ns_settings_sheet.dart';
import '../widgets/ns_user_avatar.dart';
import '../repo/developer_mode_service.dart';
import '../repo/account_switcher_service.dart';
import '../widgets/ns_remember_me_notification.dart';
import '../widgets/ns_rotating_line.dart';
import '../widgets/ns_route.dart';
import '../widgets/ward_triage_dashboard.dart';
import 'profile_screen.dart';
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
  /// Developer mode flag, cached for the account sheet.
  bool _devMode = DeveloperModeService.cachedEnabled;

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
    unawaited(_refreshDevMode());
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

  void _comingSoon() {
    HapticFeedback.selectionClick();
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(context.l10n.comingSoon),
        duration: const Duration(milliseconds: 1600),
      ),
    );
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
    await Navigator.of(context)
        .push(NsPageRoute<void>(builder: (_) => const SettingsScreen()));
    await _refreshDevMode();
  }

  Future<void> _refreshDevMode() async {
    await const DeveloperModeService().refresh();
    if (!mounted) return;
    final enabled = DeveloperModeService.cachedEnabled;
    if (enabled != _devMode) setState(() => _devMode = enabled);
  }

  void _openProfile() {
    Navigator.of(context).push(
      NsPageRoute<void>(
        builder: (_) => const ProfileScreen(showWardPreferences: false),
      ),
    );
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
        onOpenProfile: () {
          Navigator.of(sheetContext).pop();
          _openProfile();
        },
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
              2 => _buildProgress(context),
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
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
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

    return _page([
      _StaffTopBar(onProfile: () => _showAccountSheet(vm)),
      const SizedBox(height: 18),
      NsIosLargeTitle(
        title: strings.staffWorkspace,
        subtitleWidget: NsRotatingLine(
          lines: strings.staffTips,
          style: TextStyle(
            fontSize: 13,
            height: 1.4,
            fontWeight: FontWeight.w500,
            color: tokens.muted,
          ),
        ),
      ),
      const SizedBox(height: 14),
      Align(
        alignment: Alignment.centerLeft,
        child: _WardPill(label: _wardText(vm, strings)),
      ),
      const SizedBox(height: 20),
      _WardHeroCard(onOpenQueue: () => _selectTab(vm, 1)),
      const SizedBox(height: 26),
      _SectionTitle(strings.staffWardSnapshot),
      const SizedBox(height: 12),
      const _StatsRow(),
      const SizedBox(height: 26),
      _SectionTitle(strings.quickActions),
      const SizedBox(height: 12),
      _QuickActionRow(
        onReports: () => _selectTab(vm, 1),
        onProgress: () => _selectTab(vm, 2),
        onQueue: () => _selectTab(vm, 1),
        onSettings: _openSettings,
      ),
      const SizedBox(height: 26),
      _SectionTitle(
        strings.aroundYou,
        action: strings.seeAll,
        onAction: () => _selectTab(vm, 1),
      ),
      const SizedBox(height: 12),
      _ReportList(onTap: () => _selectTab(vm, 1)),
    ]);
  }

  Widget _buildReports(BuildContext context, StaffHomeViewModel vm) {
    final strings = context.l10n;
    final triageViewModel = context.watch<WardTriageViewModel>();

    return _page([
      _StaffTopBar(onProfile: () => _showAccountSheet(vm)),
      const SizedBox(height: 24),
      _TabHeading(
        title: strings.staffWardReports,
        subtitle: strings.todaysQueue,
        icon: Icons.assignment_rounded,
      ),
      const SizedBox(height: 18),
      WardTriageDashboard(viewModel: triageViewModel, wardLabel: vm.wardLabel),
    ]);
  }

  Widget _buildProgress(BuildContext context) {
    final strings = context.l10n;

    return _page([
      const _StaffTopBar(),
      const SizedBox(height: 24),
      _TabHeading(
        title: strings.staffProgress,
        subtitle: strings.staffWardSnapshot,
        icon: Icons.trending_up_rounded,
      ),
      const SizedBox(height: 18),
      const _StatsRow(),
      const SizedBox(height: 18),
      const _ProgressCard(),
      const SizedBox(height: 18),
      _SectionTitle(strings.staffWardSnapshot),
      const SizedBox(height: 12),
      _ReportList(onTap: _comingSoon),
    ]);
  }

  Widget _buildProfile(BuildContext context, StaffHomeViewModel vm) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;

    return _page([
      const _StaffTopBar(),
      const SizedBox(height: 18),
      NsIosLargeTitle(
        title: strings.staffProfileTitle,
        subtitle: strings.staffWardSnapshot,
      ),
      const SizedBox(height: 16),
      _WardHeroCard(onOpenQueue: () => _selectTab(vm, 1)),
      const SizedBox(height: 26),
      NsIosSectionTitle(strings.staffSignedInLabel),
      NsIosGroup(
        children: [
          NsIosRow(
            icon: Icons.badge_rounded,
            title: strings.staffAccessLevel,
            trailing: Text(
              strings.staffBadge,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: tokens.muted,
              ),
            ),
          ),
          NsIosRow(
            icon: Icons.location_on_rounded,
            title: strings.staffAssignedWard,
            trailing: Text(
              _wardText(vm, strings),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: tokens.muted,
              ),
            ),
          ),
          NsIosRow(
            icon: widget.isPhone
                ? Icons.phone_android_rounded
                : Icons.alternate_email_rounded,
            title: strings.staffSignedInLabel,
            trailing: Text(
              widget.staffIdentifier,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: tokens.muted,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 26),
      NsIosGroup(
        children: [
          NsIosRow(
            key: const Key('staff-open-settings'),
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

class _StaffTopBar extends StatelessWidget {
  const _StaffTopBar({this.onProfile});

  final VoidCallback? onProfile;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Row(
      children: [
        const NsLogo(size: 32, depth: 0),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            'NagarSathi',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16.5,
              height: 1.05,
              fontWeight: FontWeight.w700,
              color: tokens.heading,
              letterSpacing: -0.5,
            ),
          ),
        ),
        const SizedBox(width: 8),
        const NsSettingsButton(),
        const SizedBox(width: 8),
        _StaffAvatarButton(onTap: onProfile ?? () {}),
      ],
    );
  }
}

class _StaffAvatarButton extends StatelessWidget {
  const _StaffAvatarButton({required this.onTap});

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
                ? NsUserAvatar(profile: profile, size: 40)
                : Container(
                    width: 40,
                    height: 40,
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
                      size: 19,
                      color: isDark ? tokens.accentText : Colors.white,
                    ),
                  ),
          ),
        );
      },
    );
  }
}

class _WardPill extends StatelessWidget {
  const _WardPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: NsIosPill(icon: Icons.location_on_rounded, label: label),
        ),
        const SizedBox(width: 6),
        NsIosPill(label: context.l10n.staffBadgeShort),
      ],
    );
  }
}

class _WardHeroCard extends StatelessWidget {
  const _WardHeroCard({required this.onOpenQueue});

  final VoidCallback onOpenQueue;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.hairline),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: tokens.mint,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.engineering_rounded,
                    size: 13,
                    color: tokens.accentText,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    strings.staffSignedInLabel,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.accentText,
                      letterSpacing: 1.0,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 13),
            Text(
              strings.staffWelcomeTitle,
              style: TextStyle(
                fontSize: 21,
                height: 1.18,
                fontWeight: FontWeight.w700,
                color: tokens.heading,
                letterSpacing: -0.6,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              strings.staffClearedBody,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.45,
                fontWeight: FontWeight.w500,
                color: tokens.muted,
              ),
            ),
            const SizedBox(height: 16),
            NsIosTintedButton(
              label: strings.staffUpdateQueue,
              icon: Icons.assignment_rounded,
              onPressed: onOpenQueue,
            ),
          ],
        ),
      ),
    );
  }
}

class _TabHeading extends StatelessWidget {
  const _TabHeading({
    required this.title,
    required this.subtitle,
    required this.icon,
  });

  final String title;
  final String subtitle;

  /// Kept so the call sites stay short. iOS titles have no icon.
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return NsIosLargeTitle(title: title, subtitle: subtitle);
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.label, {this.action, this.onAction});

  final String label;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return NsIosSectionTitle(label, action: action, onAction: onAction);
  }
}

class _FilterRow extends StatefulWidget {
  const _FilterRow({required this.onSelected});

  final ValueChanged<int> onSelected;

  @override
  State<_FilterRow> createState() => _FilterRowState();
}

class _FilterRowState extends State<_FilterRow> {
  int _selected = 0;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final labels = [
      strings.allStatuses,
      strings.statusNew,
      strings.statusInProgress,
      strings.statResolved,
    ];

    return Row(
      children: [
        for (var index = 0; index < labels.length; index++) ...[
          if (index > 0) const SizedBox(width: 8),
          Expanded(
            child: _FilterPill(
              label: labels[index],
              selected: _selected == index,
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _selected = index);
                widget.onSelected(index);
              },
            ),
          ),
        ],
      ],
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? tokens.mint : tokens.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? AppColors.primary : tokens.border,
              width: 1.4,
            ),
          ),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w700,
                  color: selected ? tokens.accentText : tokens.muted,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickActionRow extends StatelessWidget {
  const _QuickActionRow({
    required this.onReports,
    required this.onProgress,
    required this.onQueue,
    required this.onSettings,
  });

  final VoidCallback onReports;
  final VoidCallback onProgress;
  final VoidCallback onQueue;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final actions = <(IconData, String, VoidCallback)>[
      (Icons.assignment_rounded, strings.staffWardReports, onReports),
      (Icons.trending_up_rounded, strings.staffProgress, onProgress),
      (Icons.schedule_rounded, strings.todaysQueue, onQueue),
      (Icons.tune_rounded, strings.settings, onSettings),
    ];

    return NsIosGroup(
      children: [
        for (var index = 0; index < actions.length; index++)
          _QuickActionTile(
            key: index == 3
                ? const Key('staff-open-settings')
                : ValueKey<int>(index),
            icon: actions[index].$1,
            label: actions[index].$2,
            onTap: actions[index].$3,
          ),
      ],
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return NsIosRow(icon: icon, title: label, chevron: true, onTap: onTap);
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow();

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    return NsIosStatGroup(
      stats: [
        NsIosStat(value: '12', label: strings.statOpen),
        NsIosStat(value: '8', label: strings.statResolved),
        NsIosStat(value: '2.4h', label: strings.statAvgTime),
      ],
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard();

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;

    final rows = <(String, double, Color)>[
      (strings.statResolved, 0.68, AppColors.primary),
      (strings.statusInProgress, 0.24, AppColors.sky),
      (strings.statOpen, 0.08, AppColors.sun),
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            strings.staffProgress,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: tokens.heading,
            ),
          ),
          const SizedBox(height: 14),
          for (var index = 0; index < rows.length; index++) ...[
            if (index > 0) const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    rows[index].$1,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: tokens.ink,
                    ),
                  ),
                ),
                Text(
                  '${(rows[index].$2 * 100).round()}%',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.muted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: rows[index].$2,
                minHeight: 9,
                backgroundColor: tokens.surfaceSoft,
                valueColor: AlwaysStoppedAnimation<Color>(rows[index].$3),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ReportList extends StatelessWidget {
  const _ReportList({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final reports = [
      (
        Icons.construction_rounded,
        strings.queueRoadRepair,
        strings.queueRoadRepairMeta,
        strings.statusPriority,
        NsChipTone.sun,
      ),
      (
        Icons.lightbulb_outline_rounded,
        strings.queueStreetlight,
        strings.queueStreetlightMeta,
        strings.statusNew,
        NsChipTone.sky,
      ),
      (
        Icons.delete_outline_rounded,
        strings.queueWaste,
        strings.queueWasteMeta,
        strings.statusOpen,
        NsChipTone.green,
      ),
    ];

    return NsIosGroup(
      children: [
        for (var index = 0; index < reports.length; index++)
          _ReportRow(
            icon: reports[index].$1,
            title: reports[index].$2,
            subtitle: reports[index].$3,
            status: reports[index].$4,
            tone: reports[index].$5,
            onTap: onTap,
          ),
      ],
    );
  }
}

class _ReportRow extends StatelessWidget {
  const _ReportRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.status,
    required this.tone,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String status;
  final NsChipTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return NsIosRow(
      icon: icon,
      title: title,
      subtitle: subtitle,
      trailing: NsChip(label: status, tone: tone, compact: true),
      onTap: onTap,
    );
  }
}

class _StaffNavBar extends StatelessWidget {
  const _StaffNavBar({
    required this.index,
    required this.onSelected,
    this.unreadCount = 0,
  });

  final int index;
  final ValueChanged<int> onSelected;
  final int unreadCount;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.zero,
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
                icon: Icons.trending_up_rounded,
                activeIcon: Icons.show_chart_rounded,
                label: strings.navProgress,
                active: index == 2,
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
  });

  final IconData icon;
  final IconData? activeIcon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = active
        ? (isDark ? tokens.accentText : tokens.accentText)
        : tokens.muted;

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
                              key: const Key('staff-reports-unread-badge'),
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
                      fontWeight: active ? FontWeight.w700 : FontWeight.w700,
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
    required this.onOpenProfile,
    required this.onOpenSettings,
    required this.onSignOut,
  });

  final String identifier;
  final bool isPhone;
  final VoidCallback onOpenProfile;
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
                const SizedBox(width: 8),
                NsChip(label: strings.staffBadge, compact: true),
              ],
            ),
            const SizedBox(height: 18),
            NsIosGroup(
              children: [
                NsIosRow(
                  icon: Icons.person_outline_rounded,
                  title: 'Edit profile',
                  chevron: true,
                  onTap: onOpenProfile,
                ),
                NsIosRow(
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
