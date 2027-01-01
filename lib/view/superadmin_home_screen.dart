import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../constants/app_strings.dart';
import '../constants/app_theme.dart';
import '../repo/account_switcher_service.dart';
import '../repo/admin_officer_service.dart';
import '../widgets/ns_app_lock_prompt.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_entrance.dart';
import '../widgets/ns_ios_widgets.dart';
import '../widgets/ns_remember_me_notification.dart';
import '../widgets/ns_route.dart';
import 'category_management_screen.dart';
import 'department_qa_screen.dart';
import 'feed_post_delete_screen.dart';
import 'official_info_editor_screen.dart';
import 'report_moderation_screen.dart';
import 'settings_screen.dart';
import 'staff_login_screen.dart';
import 'ward_officer_management_screen.dart';
import 'ward_zone_management_screen.dart';
import '../viewmodel/super_admin_home_view_model.dart';

/// Super admin console.
///
/// A simple menu of tools grouped into People, Content, System and Danger zone.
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

/// Asks for the citizen email or uid. Owns its text controller so the
/// controller lives until the dialog is fully closed.
class _DeleteCitizenDialog extends StatefulWidget {
  const _DeleteCitizenDialog({
    required this.title,
    required this.warning,
    required this.hint,
    required this.cancelLabel,
    required this.confirmLabel,
  });

  final String title;
  final String warning;
  final String hint;
  final String cancelLabel;
  final String confirmLabel;

  @override
  State<_DeleteCitizenDialog> createState() => _DeleteCitizenDialogState();
}

class _DeleteCitizenDialogState extends State<_DeleteCitizenDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTextChanged);
  }

  void _onTextChanged() => setState(() {});

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final target = _controller.text.trim();
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.warning,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.45,
              fontWeight: FontWeight.w600,
              color: tokens.muted,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(hintText: widget.hint),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.cancelLabel),
        ),
        FilledButton(
          onPressed: target.isEmpty
              ? null
              : () => Navigator.of(context).pop(target),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

class _BusyDialog extends StatelessWidget {
  const _BusyDialog({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      content: Row(
        children: [
          const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 14),
          Expanded(child: Text(message)),
        ],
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
  @override
  void initState() {
    super.initState();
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

  void _openDepartmentQa() {
    HapticFeedback.selectionClick();
    Navigator.of(
      context,
    ).push(NsPageRoute<void>(builder: (_) => const DepartmentQaScreen()));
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
    Navigator.of(
      context,
    ).push(NsPageRoute<void>(builder: (_) => const OfficialInfoEditorScreen()));
  }

  Future<void> _openSettings() async {
    await Navigator.of(context)
        .push(NsPageRoute<void>(builder: (_) => const SettingsScreen()));
  }

  /// Deletes a citizen account and every report it owns. The worker holds the
  /// Firebase Admin credentials, so the console only asks for an email or uid.
  Future<void> _deleteCitizenAccount(SuperAdminHomeViewModel vm) async {
    HapticFeedback.selectionClick();
    final strings = context.l10n;

    final target = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DeleteCitizenDialog(
        title: strings.deleteCitizenAccount,
        warning: strings.deleteCitizenAccountWarning,
        hint: strings.deleteCitizenAccountHint,
        cancelLabel: strings.cancel,
        confirmLabel: strings.deleteCitizenConfirm,
      ),
    );

    if (target == null || target.isEmpty || !mounted) return;

    final navigator = Navigator.of(context, rootNavigator: true);
    final isEmail = target.contains('@');
    var success = false;
    var message = strings.deleteCitizenFailed;

    // ignore: unawaited_futures
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _BusyDialog(message: 'Deleting citizen account…'),
    );
    try {
      await vm.deleteCitizenAccount(
        email: isEmail ? target : null,
        uid: isEmail ? null : target,
      );
      success = true;
      message = strings.deleteCitizenDone;
    } on AdminOfficerException catch (error) {
      message = error.message;
    } catch (_) {
      message = strings.deleteCitizenFailed;
    }
    if (!mounted) return;
    navigator.pop();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text(success ? 'Citizen deleted' : 'Delete failed'),
        content: Text(message),
        actions: [
          FilledButton(
            key: const Key('delete-citizen-result-ok'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (success) await vm.loadOverview();
  }

  /// Opens the list of feed posts so the admin can pick one to delete.
  void _openFeedPosts() {
    HapticFeedback.selectionClick();
    Navigator.of(context)
        .push(NsPageRoute<void>(builder: (_) => const FeedPostDeleteScreen()));
  }

  /// Opens the report moderation tool: duplicate merge and spam flags.
  void _openModeration() {
    HapticFeedback.selectionClick();
    Navigator.of(
      context,
    ).push(NsPageRoute<void>(builder: (_) => const ReportModerationScreen()));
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
                    width: 46,
                    height: 46,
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
                      size: 22,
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
                ],
              ),
              const SizedBox(height: 18),
              NsIosGroup(
                children: [
                  NsIosRow(
                    icon: Icons.tune_rounded,
                    title: strings.settings,
                    chevron: true,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _openSettings();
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

    return Scaffold(
      body: NsBackground(
        staff: true,
        ambientGlow: true,
        child: SafeArea(
          bottom: false,
          child: NsEntrance(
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
                      const SizedBox(height: 26),
                      NsIosSectionTitle('People'),
                      NsIosGroup(
                        children: [
                          NsIosRow(
                            icon: Icons.manage_accounts_rounded,
                            title: strings.wardOfficerManagement,
                            chevron: true,
                            onTap: _openOfficers,
                          ),
                          NsIosRow(
                            icon: Icons.receipt_long_rounded,
                            title: strings.openAuditTrail,
                            chevron: true,
                            onTap: () => _openOfficers(tab: 1),
                          ),
                          NsIosRow(
                            key: const Key('open-department-qa'),
                            icon: Icons.fact_check_rounded,
                            title: 'Department QA metrics',
                            subtitle:
                                'Re-opened reports and dispute response times',
                            chevron: true,
                            onTap: _openDepartmentQa,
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
                            chevron: true,
                            onTap: _openModeration,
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
                            chevron: true,
                            onTap: _openWardZones,
                          ),
                          NsIosRow(
                            icon: Icons.category_outlined,
                            title: strings.categoryManagement,
                            chevron: true,
                            onTap: _openCategories,
                          ),
                          NsIosRow(
                            icon: Icons.location_city_rounded,
                            title: strings.officialInfoEditor,
                            chevron: true,
                            onTap: _openOfficialInfo,
                          ),
                        ],
                      ),
                      const SizedBox(height: 26),
                      NsIosSectionTitle('Danger zone'),
                      NsIosGroup(
                        children: [
                          NsIosRow(
                            key: const Key('delete-feed-post'),
                            icon: Icons.delete_sweep_rounded,
                            title: strings.deleteFeedPost,
                            danger: true,
                            chevron: true,
                            onTap: _openFeedPosts,
                          ),
                          NsIosRow(
                            icon: Icons.person_remove_alt_1_rounded,
                            title: strings.deleteCitizenAccount,
                            danger: true,
                            chevron: true,
                            onTap: () => _deleteCitizenAccount(vm),
                          ),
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
    );
  }

  Widget _buildTopBar(BuildContext context, SuperAdminHomeViewModel vm) {
    final tokens = NsColors.of(context);

    return Row(
      children: [
        Expanded(
          child: Text(
            context.l10n.superAdminConsole,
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
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => _showAccountSheet(vm),
              customBorder: const CircleBorder(),
              child: Container(
                width: 44,
                height: 44,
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
        ),
      ],
    );
  }
}
