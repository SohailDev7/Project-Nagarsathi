import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';
import '../model/municipality.dart';
import '../model/saved_account.dart';
import '../repo/account_switcher_service.dart';
import '../repo/profile_service.dart';
import '../repo/staff_auth_service.dart';
import '../view/home_screen.dart';
import '../view/login_screen.dart';
import '../view/municipality_home_screen.dart';
import '../view/staff_home_screen.dart';
import '../view/superadmin_home_screen.dart';
import 'app_lock_gate.dart';
import 'ns_email_verification_gate.dart';
import 'ns_route.dart';

/// Shows the YouTube-style account switcher: a bottom sheet with every saved
/// account on this device, a tick on the active one, and an
/// "Add another account" row.
Future<void> showAccountSwitcherSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _AccountSwitcherSheet(),
  );
}

class _AccountSwitcherSheet extends StatefulWidget {
  const _AccountSwitcherSheet();

  @override
  State<_AccountSwitcherSheet> createState() => _AccountSwitcherSheetState();
}

class _AccountSwitcherSheetState extends State<_AccountSwitcherSheet> {
  List<SavedAccount> _accounts = const [];
  SavedAccount? _current;
  String? _busyUid;
  String? _error;
  bool _loading = true;
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    AccountSwitcherService.instance.addingAccount = false;
    _load();
  }

  Future<void> _load({bool sync = true}) async {
    final service = AccountSwitcherService.instance;
    if (sync) await service.syncCurrentSession();
    final accounts = await service.loadAccounts();
    final current = await service.currentAccount();
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _current = current;
      _loading = false;
    });
  }

  Future<void> _switchTo(SavedAccount account) async {
    if (_busyUid != null) return;
    if (_current?.uid == account.uid) {
      Navigator.of(context).pop();
      return;
    }
    if (!account.isSaved) {
      await _signInFor(account);
      return;
    }
    setState(() {
      _busyUid = account.uid;
      _error = null;
    });
    try {
      final updated = await AccountSwitcherService.instance.switchTo(account);
      if (!mounted) return;
      final nav = Navigator.of(context, rootNavigator: true);
      Navigator.of(context).pop();
      _openHome(nav, updated);
    } on AccountSwitchException catch (error) {
      if (!mounted) return;
      if (error.needsSignIn) {
        await _signInFor(account);
        return;
      }
      setState(() {
        _busyUid = null;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busyUid = null;
        _error = 'Could not switch account. Please try again.';
      });
    }
  }

  /// Opens the sign-in screen for an account that has no saved session yet.
  /// After a successful sign-in the app lands on that account's home screen.
  Future<void> _signInFor(SavedAccount account) async {
    if (!mounted) return;
    final service = AccountSwitcherService.instance;
    service.addingAccount = true;
    final nav = Navigator.of(context, rootNavigator: true);
    Navigator.of(context).pop();
    await nav.push(
      NsPageRoute<void>(
        builder: (_) => LoginScreen(initialEmail: account.email),
      ),
    );
  }

  void _openHome(NavigatorState nav, SavedAccount account) {
    ProfileService.instance.notifier.value = null;
    final Widget destination = switch (account.role) {
      AccountRole.citizen => NsEmailVerificationGate(
        onSignOut: () => nav.pushAndRemoveUntil(
          NsPageRoute<void>(
            style: NsTransitionStyle.fade,
            builder: (_) => const LoginScreen(),
          ),
          (route) => false,
        ),
        child: const AppLockGate(child: HomeScreen()),
      ),
      AccountRole.staff => AppLockGate(
        isStaff: true,
        child: StaffHomeScreen(staffIdentifier: account.email),
      ),
      AccountRole.municipality => AppLockGate(
        isStaff: true,
        child: MunicipalityHomeScreen(
          staffIdentifier: account.email,
          municipality:
              StaffAuthService.municipalityForEmail(account.email) ??
              Municipality.kmc,
        ),
      ),
      AccountRole.superAdmin => AppLockGate(
        isStaff: true,
        child: SuperAdminHomeScreen(staffIdentifier: account.email),
      ),
    };
    nav.pushAndRemoveUntil(
      NsPageRoute<void>(
        style: NsTransitionStyle.fade,
        builder: (_) => destination,
      ),
      (route) => false,
    );
  }

  Future<void> _addAnother() async {
    if (_busyUid != null) return;
    final service = AccountSwitcherService.instance;
    final accounts = await service.loadAccounts();
    final citizens = accounts
        .where((account) => account.role == AccountRole.citizen)
        .length;
    final staff = accounts
        .where((account) => account.role == AccountRole.staff)
        .length;
    final admins = accounts
        .where((account) => account.role == AccountRole.superAdmin)
        .length;
    final municipalities = accounts
        .where((account) => account.role == AccountRole.municipality)
        .length;
    final full =
        citizens >= AccountSwitcherService.citizenLimit &&
        staff >= AccountSwitcherService.staffLimit &&
        municipalities >= AccountSwitcherService.municipalityLimit &&
        admins >= AccountSwitcherService.superAdminLimit;
    if (full) {
      if (!mounted) return;
      setState(() {
        _error =
            'You can keep up to 2 citizen, 1 staff, 2 municipality and '
            '1 super admin account. Remove one first.';
      });
      return;
    }
    if (!mounted) return;
    service.addingAccount = true;
    final nav = Navigator.of(context, rootNavigator: true);
    Navigator.of(context).pop();
    await nav.push(NsPageRoute<void>(builder: (_) => const LoginScreen()));
  }

  Future<void> _remove(SavedAccount account) async {
    if (_busyUid != null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove account?'),
        content: Text(
          'Remove ${account.email} from this device? '
          'You can add it again by signing in.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await AccountSwitcherService.instance.removeAccount(account.uid);
    await _load(sync: false);
  }

  Widget _avatar(SavedAccount account, NsColors tokens) {
    final isStaff =
        account.role == AccountRole.staff ||
        account.role == AccountRole.municipality ||
        account.role == AccountRole.superAdmin;
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isStaff ? tokens.surfaceSoft : tokens.mint,
      ),
      child: Text(
        account.initials,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: isStaff ? tokens.heading : tokens.accentText,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final insets = MediaQuery.of(context).viewInsets;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? tokens.surface : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: Border.all(color: tokens.hairline, width: 1),
      ),
      padding: EdgeInsets.fromLTRB(16, 10, 16, 18 + insets.bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 5,
                  decoration: BoxDecoration(
                    color: tokens.hairline,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Switch account',
                      style: TextStyle(
                        fontSize: 20,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        color: tokens.heading,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  if (_accounts.isNotEmpty)
                    TextButton(
                      key: const Key('account-switcher-edit'),
                      onPressed: () => setState(() => _editing = !_editing),
                      child: Text(
                        _editing ? 'Done' : 'Edit',
                        style: const TextStyle(
                          fontFamily: 'Geist',
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Choose an account to continue.',
                style: TextStyle(
                  fontSize: 13.5,
                  color: tokens.muted,
                  fontWeight: FontWeight.w400,
                ),
              ),
              const SizedBox(height: 14),
              if (_loading)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: tokens.accentText,
                      ),
                    ),
                  ),
                )
              else
                Container(
                  decoration: BoxDecoration(
                    color: isDark ? tokens.background : tokens.background,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: tokens.hairline, width: 1),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (var i = 0; i < _accounts.length; i++) ...[
                        if (i > 0)
                          Divider(
                            height: 1,
                            thickness: 1,
                            color: tokens.hairline,
                            indent: 16,
                          ),
                        _accountRow(_accounts[i], tokens),
                      ],
                      if (_accounts.isNotEmpty)
                        Divider(
                          height: 1,
                          thickness: 1,
                          color: tokens.hairline,
                          indent: 16,
                        ),
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          key: const Key('account-switcher-add'),
                          onTap: _busyUid == null ? _addAnother : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 14,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: tokens.surfaceSoft,
                                  ),
                                  child: Icon(
                                    Icons.person_add_alt_1_rounded,
                                    size: 20,
                                    color: tokens.heading,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    'Add another account',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.heading,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.errorBorder.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: tokens.errorBorder.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      fontWeight: FontWeight.w500,
                      color: tokens.errorBorder,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                'Up to 2 citizen, 1 staff and 1 super admin account on this device.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: tokens.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _accountRow(SavedAccount account, NsColors tokens) {
    final isCurrent = _current?.uid == account.uid;
    final busy = _busyUid == account.uid;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key('saved-account-${account.uid}'),
        onTap: _busyUid != null
            ? null
            : () {
                if (_editing) {
                  _remove(account);
                } else {
                  _switchTo(account);
                }
              },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              _avatar(account, tokens),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      account.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: tokens.heading,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${account.roleLabel} · ${account.email}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w400,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (busy)
                SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: tokens.accentText,
                  ),
                )
              else if (_editing)
                Icon(
                  Icons.remove_circle_rounded,
                  size: 24,
                  color: tokens.errorBorder,
                )
              else if (isCurrent)
                Icon(Icons.check_rounded, size: 22, color: tokens.accentText)
              else if (!account.isSaved)
                Icon(Icons.login_rounded, size: 18, color: tokens.muted),
            ],
          ),
        ),
      ),
    );
  }
}
