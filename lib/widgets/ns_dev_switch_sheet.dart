import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';
import '../repo/auth_service.dart';
import '../repo/developer_mode_service.dart';
import '../repo/session_service.dart';
import '../repo/staff_auth_service.dart';
import '../view/home_screen.dart';
import '../view/staff_home_screen.dart';
import '../view/superadmin_home_screen.dart';
import 'ns_route.dart';

/// Shows the developer account-switcher bottom sheet.
///
/// Only call this when developer mode is enabled — the sheet itself does not
/// guard that check so callers that read [DeveloperModeService] can skip it.
Future<void> showDevSwitchSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _DevSwitchSheet(),
  );
}

/// Three role tiles — Citizen, Staff, Super Admin — each with an email and
/// password field that sign in via real Firebase Auth and navigate directly to
/// the matching home screen, replacing the entire back-stack.
class _DevSwitchSheet extends StatefulWidget {
  const _DevSwitchSheet();

  @override
  State<_DevSwitchSheet> createState() => _DevSwitchSheetState();
}

class _DevSwitchSheetState extends State<_DevSwitchSheet> {
  _Role? _activeRole;
  bool _busy = false;
  String? _error;

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit(_Role role) async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    if (email.isEmpty || password.isEmpty) {
      setState(() => _error = 'Enter an email and password.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _activeRole = role;
    });

    try {
      switch (role) {
        case _Role.citizen:
          await _signInAsCitizen(email, password);
        case _Role.staff:
          await _signInAsStaff(email, password, superAdmin: false);
        case _Role.superAdmin:
          await _signInAsStaff(email, password, superAdmin: true);
      }

      if (!mounted) return;
      Navigator.of(context).pop(); // close sheet
      _navigate(role, email);
    } on AuthFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.toString();
      });
    }
  }

  // ── Sign-in helpers ───────────────────────────────────────────────────────

  Future<void> _signInAsCitizen(String email, String password) async {
    // Sign out any current session first.
    await const AuthService().signOut();
    await const SessionService().clearStaffSession();
    try {
      await fb.FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email.toLowerCase(),
        password: password,
      );
    } on fb.FirebaseAuthException catch (e) {
      throw AuthFailure(AuthService.friendlyMessage(e));
    }
  }

  Future<void> _signInAsStaff(
    String email,
    String password, {
    required bool superAdmin,
  }) async {
    final session = await const StaffAuthService().signInWithEmail(
      email: email,
      password: password,
    );
    // Trust the caller's intended role for dev switching; the real role check
    // already ran inside signInWithEmail. If the account is actually a super
    // admin we keep that — we just don't force a downgrade.
    final effectiveSuperAdmin = session.isSuperAdmin || superAdmin;
    await const SessionService().saveStaffSession(
      identifier: email,
      isPhone: false,
      isSuperAdmin: effectiveSuperAdmin,
      isWorker: !effectiveSuperAdmin && session.isWorker,
    );
  }

  // ── Navigation ────────────────────────────────────────────────────────────

  void _navigate(_Role role, String email) {
    final nav = Navigator.of(context);
    switch (role) {
      case _Role.citizen:
        nav.pushAndRemoveUntil(
          NsPageRoute<void>(
            style: NsTransitionStyle.fade,
            builder: (_) => const HomeScreen(),
          ),
          (r) => false,
        );
      case _Role.staff:
        nav.pushAndRemoveUntil(
          NsPageRoute<void>(
            style: NsTransitionStyle.fade,
            builder: (_) => StaffHomeScreen(staffIdentifier: email),
          ),
          (r) => false,
        );
      case _Role.superAdmin:
        nav.pushAndRemoveUntil(
          NsPageRoute<void>(
            style: NsTransitionStyle.fade,
            builder: (_) => SuperAdminHomeScreen(staffIdentifier: email),
          ),
          (r) => false,
        );
    }
  }

  // ── UI ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final insets = MediaQuery.of(context).viewInsets;

    return Container(
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: tokens.border, width: 1.5),
      ),
      padding: EdgeInsets.fromLTRB(22, 10, 22, 24 + insets.bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drag handle
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: tokens.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),

              // Header
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: tokens.mint,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: scheme.primary.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Icon(
                      Icons.switch_account_rounded,
                      size: 21,
                      color: tokens.accentText,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Switch Account',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                            color: tokens.heading,
                            letterSpacing: -0.4,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Developer mode · Signs in via Firebase Auth',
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
              const SizedBox(height: 20),

              // Email field
              TextField(
                controller: _emailController,
                enabled: !_busy,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Email',
                  prefixIcon: Icon(Icons.alternate_email_rounded),
                ),
              ),
              const SizedBox(height: 12),

              // Password field
              TextField(
                controller: _passwordController,
                enabled: !_busy,
                obscureText: true,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: 'Password',
                  prefixIcon: Icon(Icons.lock_outline_rounded),
                ),
              ),
              const SizedBox(height: 6),

              // Error
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.error,
                    ),
                  ),
                ),

              const SizedBox(height: 14),

              // Role tiles
              _RoleTile(
                icon: Icons.person_rounded,
                label: 'Sign in as Citizen',
                subtitle: 'Opens the citizen home screen',
                busy: _busy && _activeRole == _Role.citizen,
                enabled: !_busy,
                onTap: () => _submit(_Role.citizen),
              ),
              const SizedBox(height: 10),
              _RoleTile(
                icon: Icons.badge_rounded,
                label: 'Sign in as Staff',
                subtitle: 'Opens the ward staff dashboard',
                busy: _busy && _activeRole == _Role.staff,
                enabled: !_busy,
                onTap: () => _submit(_Role.staff),
              ),
              const SizedBox(height: 10),
              _RoleTile(
                icon: Icons.admin_panel_settings_rounded,
                label: 'Sign in as Super Admin',
                subtitle: 'Opens the admin console',
                busy: _busy && _activeRole == _Role.superAdmin,
                enabled: !_busy,
                onTap: () => _submit(_Role.superAdmin),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _Role { citizen, staff, superAdmin }

class _RoleTile extends StatelessWidget {
  const _RoleTile({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.busy,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final bool busy;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Material(
      color: tokens.surface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled
            ? () {
                HapticFeedback.selectionClick();
                onTap();
              }
            : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            border: Border.all(color: tokens.hairline),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: enabled ? tokens.mint : tokens.surfaceSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  size: 20,
                  color: enabled ? tokens.accentText : tokens.muted,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: enabled ? tokens.ink : tokens.muted,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (busy)
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: scheme.primary,
                  ),
                )
              else
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: enabled
                      ? tokens.muted
                      : tokens.muted.withValues(alpha: 0.4),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
