import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../repo/developer_mode_service.dart';
import '../viewmodel/super_admin_home_view_model.dart';
import '../constants/app_strings.dart';
import '../model/ward_officer.dart';
import '../repo/admin_officer_service.dart';
import '../constants/app_theme.dart';
import '../widgets/ns_app_lock_prompt.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_entrance.dart';
import '../widgets/ns_ios_widgets.dart';
import '../widgets/ns_logo.dart';
import '../widgets/ns_mascot.dart';
import '../widgets/ns_remember_me_notification.dart';
import '../widgets/ns_dev_switch_sheet.dart';
import '../repo/account_switcher_service.dart';
import '../widgets/ns_route.dart';
import '../widgets/ns_settings_sheet.dart';
import 'category_management_screen.dart';
import 'feed_post_delete_screen.dart';
import 'field_worker_management_screen.dart';
import 'official_info_editor_screen.dart';
import 'report_moderation_screen.dart';
import 'ward_officer_management_screen.dart';
import 'ward_zone_management_screen.dart';
import 'settings_screen.dart';
import 'staff_login_screen.dart';

/// Super admin console.
///
/// Deliberately not the ward workspace: a super admin only creates and manages
/// ward officer accounts and reviews the audit trail.
class SuperAdminHomeScreen extends StatelessWidget {
  const SuperAdminHomeScreen({
    super.key,
    required this.staffIdentifier,
    this.showRememberMePrompt = false,
    this.service,
  });

  final String staffIdentifier;
  final bool showRememberMePrompt;

  /// Injection point for previews and tests.
  final AdminOfficerService? service;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<SuperAdminHomeViewModel>(
      create: (_) => SuperAdminHomeViewModel(service: service)..start(),
      child: _SuperAdminHomeView(
        staffIdentifier: staffIdentifier,
        showRememberMePrompt: showRememberMePrompt,
      ),
    );
  }
}

class _SuperAdminHomeView extends StatefulWidget {
  const _SuperAdminHomeView({
    required this.staffIdentifier,
    required this.showRememberMePrompt,
  });

  final String staffIdentifier;
  final bool showRememberMePrompt;

  @override
  State<_SuperAdminHomeView> createState() => _SuperAdminHomeViewState();
}

class _SuperAdminHomeViewState extends State<_SuperAdminHomeView> {
  /// Developer mode flag, cached for the account sheet.
  bool _devMode = DeveloperModeService.cachedEnabled;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshDevMode());
    if (widget.showRememberMePrompt) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _maybePromptRememberMe();
      });
    }
  }

  Future<void> _maybePromptRememberMe() async {
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    final remembered = await showRememberMeNotification(
      context: context,
      isStaff: true,
      staffIdentifier: widget.staffIdentifier,
      isSuperAdmin: true,
    );
    if (!mounted || remembered != true) return;

    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;
    await showAppLockOffer(context: context, isStaff: true);
  }

  void _openOfficers({int tab = 0}) {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      NsPageRoute<void>(
        builder: (_) => WardOfficerManagementScreen(initialTab: tab),
      ),
    );
  }

  void _openFieldWorkers() {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      NsPageRoute<void>(builder: (_) => const FieldWorkerManagementScreen()),
    );
  }

  void _openWardZones() {
    HapticFeedback.selectionClick();
    Navigator.of(
      context,
    ).push(NsPageRoute<void>(builder: (_) => const WardZoneManagementScreen()));
  }

  void _openCategories() {
    HapticFeedback.selectionClick();
    Navigator.of(
      context,
    ).push(NsPageRoute<void>(builder: (_) => const CategoryManagementScreen()));
  }

  void _openOfficialInfo() {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      NsPageRoute<void>(builder: (_) => const OfficialInfoEditorScreen()),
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

  /// Deletes a citizen account and every report it owns. The worker holds the
  /// Firebase Admin credentials, so the console only asks for an email or uid.
  Future<void> _deleteCitizenAccount(SuperAdminHomeViewModel vm) async {
    HapticFeedback.selectionClick();
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final controller = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.deleteCitizenAccount),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.deleteCitizenAccountWarning,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                hintText: strings.deleteCitizenAccountHint,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(strings.deleteCitizenConfirm),
          ),
        ],
      ),
    );

    final target = controller.text.trim();
    controller.dispose();
    if (confirmed != true || !mounted) return;
    if (target.isEmpty) {
      messenger.showSnackBar(
        SnackBar(content: Text(strings.deleteCitizenAccountHint)),
      );
      return;
    }

    final isEmail = target.contains('@');
    try {
      await vm.deleteCitizenAccount(
        email: isEmail ? target : null,
        uid: isEmail ? null : target,
      );
      messenger.showSnackBar(
        SnackBar(content: Text(strings.deleteCitizenDone)),
      );
      await vm.loadOverview();
    } on AdminOfficerException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      messenger.showSnackBar(
        SnackBar(content: Text(strings.deleteCitizenFailed)),
      );
    }
  }

  /// Opens the list of feed posts so the admin can pick one to delete.
  void _openFeedPosts() {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      NsPageRoute<void>(builder: (_) => const FeedPostDeleteScreen()),
    );
  }

  /// Opens the report moderation tool: duplicate merge and spam flags.
  void _openModeration() {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      NsPageRoute<void>(builder: (_) => const ReportModerationScreen()),
    );
  }

  Future<void> _signOut(SuperAdminHomeViewModel vm) async {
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

  Future<void> _showAccountSheet(SuperAdminHomeViewModel vm) async {
    HapticFeedback.selectionClick();
    final tokens = NsColors.of(context);
    final strings = context.l10n;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: tokens.surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 4, 22, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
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
                      Icons.admin_panel_settings_rounded,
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
                          strings.superAdminConsole,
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
                          widget.staffIdentifier,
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
                  NsChip(label: strings.superAdminBadge, compact: true),
                ],
              ),
              const SizedBox(height: 18),
              NsIosGroup(
                children: [
                  NsIosRow(
                    icon: Icons.manage_accounts_rounded,
                    title: strings.wardOfficerManagement,
                    chevron: true,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _openOfficers();
                    },
                  ),
                  NsIosRow(
                    icon: Icons.engineering_rounded,
                    title: 'Field worker accounts',
                    chevron: true,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _openFieldWorkers();
                    },
                  ),
                  NsIosRow(
                    icon: Icons.tune_rounded,
                    title: strings.settings,
                    chevron: true,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _openSettings();
                    },
                  ),
                  if (_devMode)
                    NsIosRow(
                      icon: Icons.switch_account_rounded,
                      title: 'Switch Account',
                      chevron: true,
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        showDevSwitchSheet(context);
                      },
                    ),
                  NsIosRow(
                    icon: Icons.logout_rounded,
                    title: strings.signOutOfStaff,
                    danger: true,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _signOut(vm);
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final vm = context.watch<SuperAdminHomeViewModel>();

    final recentLogs = vm.recentLogs;

    return Scaffold(
      body: NsBackground(
        staff: true,
        ambientGlow: true,
        child: SafeArea(
          bottom: false,
          child: NsEntrance(
            child: RefreshIndicator(
              onRefresh: vm.loadOverview,
              color: Theme.of(context).colorScheme.primary,
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 430),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildTopBar(context, vm),
                        const SizedBox(height: 18),
                        _ConsoleHeader(
                          identifier: widget.staffIdentifier,
                          onOpenOfficers: _openOfficers,
                        ),
                        const SizedBox(height: 26),
                        NsIosSectionTitle(strings.staffWardSnapshot),
                        NsIosStatGroup(
                          stats: [
                            NsIosStat(
                              value: vm.loading ? '—' : '${vm.officers.length}',
                              label: strings.officersLabel,
                            ),
                            NsIosStat(
                              value: vm.loading ? '—' : '${vm.activeCount}',
                              label: strings.activeLabel,
                            ),
                            NsIosStat(
                              value: vm.loading ? '—' : '${vm.suspendedCount}',
                              label: strings.suspendedLabel,
                            ),
                          ],
                        ),
                        const SizedBox(height: 26),
                        NsIosSectionTitle('People'),
                        NsIosGroup(
                          children: [
                            NsIosRow(
                              icon: Icons.person_add_alt_1_rounded,
                              title: strings.createWardOfficer,
                              subtitle: strings.wardOfficerManagementDesc,
                              chevron: true,
                              onTap: _openOfficers,
                            ),
                            NsIosRow(
                              key: const Key('open-field-workers'),
                              icon: Icons.engineering_rounded,
                              title: 'Field worker accounts',
                              subtitle:
                                  'Create worker accounts and worker IDs for assignments',
                              chevron: true,
                              onTap: _openFieldWorkers,
                            ),
                            NsIosRow(
                              icon: Icons.receipt_long_rounded,
                              title: strings.openAuditTrail,
                              subtitle: strings.auditInfo,
                              chevron: true,
                              onTap: () => _openOfficers(tab: 1),
                            ),
                          ],
                        ),
                        const SizedBox(height: 26),
                        NsIosSectionTitle('Content'),
                        NsIosGroup(
                          children: [
                            NsIosRow(
                              key: const Key('open-report-moderation'),
                              icon: Icons.gavel_rounded,
                              title: 'Report moderation',
                              subtitle:
                                  'Flag with a 7-day hold, merge duplicate groups and review disputes',
                              chevron: true,
                              onTap: _openModeration,
                            ),
                            NsIosRow(
                              key: const Key('delete-feed-post'),
                              icon: Icons.delete_sweep_rounded,
                              title: strings.deleteFeedPost,
                              subtitle: strings.deleteFeedPostDesc,
                              danger: true,
                              chevron: true,
                              onTap: _openFeedPosts,
                            ),
                            NsIosRow(
                              icon: Icons.person_remove_alt_1_rounded,
                              title: strings.deleteCitizenAccount,
                              subtitle: strings.deleteCitizenAccountDesc,
                              danger: true,
                              chevron: true,
                              onTap: () => _deleteCitizenAccount(vm),
                            ),
                          ],
                        ),
                        const SizedBox(height: 26),
                        NsIosSectionTitle('System'),
                        NsIosGroup(
                          children: [
                            NsIosRow(
                              icon: Icons.map_outlined,
                              title: strings.wardZoneManagement,
                              subtitle: strings.wardZoneManagementDesc,
                              chevron: true,
                              onTap: _openWardZones,
                            ),
                            NsIosRow(
                              icon: Icons.category_outlined,
                              title: strings.categoryManagement,
                              subtitle: strings.categoryManagementDesc,
                              chevron: true,
                              onTap: _openCategories,
                            ),
                            NsIosRow(
                              icon: Icons.location_city_rounded,
                              title: strings.officialInfoEditor,
                              subtitle: strings.officialInfoEditorDesc,
                              chevron: true,
                              onTap: _openOfficialInfo,
                            ),
                            NsIosRow(
                              icon: Icons.tune_rounded,
                              title: strings.settings,
                              chevron: true,
                              onTap: _openSettings,
                            ),
                          ],
                        ),
                        const SizedBox(height: 26),
                        Row(
                          children: [
                            Expanded(
                              child: NsIosSectionTitle(strings.recentActivity),
                            ),
                            if (vm.logs.isNotEmpty)
                              NsChip(
                                label: strings.auditEntryCount(vm.logs.length),
                                compact: true,
                                tone: NsChipTone.muted,
                              ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        NsIosGroup(
                          children: recentLogs.isEmpty
                              ? [
                                  Padding(
                                    padding: const EdgeInsets.all(16),
                                    child: _EmptyAudit(loading: vm.loading),
                                  ),
                                ]
                              : [
                                  for (final entry in recentLogs)
                                    _AuditRow(entry: entry),
                                ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(BuildContext context, SuperAdminHomeViewModel vm) {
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
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _showAccountSheet(vm),
            customBorder: const CircleBorder(),
            child: Container(
              width: 40,
              height: 40,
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
                Icons.admin_panel_settings_rounded,
                size: 20,
                color: tokens.accentText,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ConsoleHeader extends StatelessWidget {
  const _ConsoleHeader({
    required this.identifier,
    required this.onOpenOfficers,
  });

  final String identifier;
  final VoidCallback onOpenOfficers;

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
      child: Stack(
        children: [
          Positioned(
            right: -22,
            bottom: -26,
            child: IgnorePointer(
              child: Opacity(
                opacity: 0.16,
                child: const NsMascot(
                  size: 132,
                  mood: NsMascotMood.curious,
                  look: Offset(-0.5, 0.2),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NsIosPill(
                  icon: Icons.shield_rounded,
                  label: strings.superAdminBadge,
                ),
                const SizedBox(height: 12),
                NsIosLargeTitle(
                  title: strings.superAdminConsole,
                  subtitle: strings.superAdminSubtitle,
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.surfaceSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.alternate_email_rounded,
                        size: 15,
                        color: tokens.muted,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          identifier,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: tokens.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                NsIosTintedButton(
                  label: strings.wardOfficerManagement,
                  icon: Icons.manage_accounts_rounded,
                  onPressed: onOpenOfficers,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AuditRow extends StatelessWidget {
  const _AuditRow({required this.entry});

  final OfficerAuditLog entry;

  @override
  Widget build(BuildContext context) {
    return NsIosRow(
      icon: Icons.history_rounded,
      title: '${entry.actionType.label} · ${entry.targetOfficerName}',
      subtitle: entry.newValue,
    );
  }
}

class _EmptyAudit extends StatelessWidget {
  const _EmptyAudit({required this.loading});

  final bool loading;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Row(
      children: [
        Icon(
          loading ? Icons.hourglass_empty_rounded : Icons.history_rounded,
          size: 18,
          color: tokens.muted,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            context.l10n.noAuditEntriesTitle,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: tokens.muted,
            ),
          ),
        ),
      ],
    );
  }
}
