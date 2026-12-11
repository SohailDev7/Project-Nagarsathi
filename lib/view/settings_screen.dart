import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../viewmodel/settings_view_model.dart';
import '../constants/app_locale.dart';
import '../constants/app_strings.dart';
import '../constants/language_controller.dart';
import '../model/data_export_request.dart';
import '../repo/auth_service.dart';
import '../repo/biometric_service.dart';
import '../repo/data_export_service.dart';
import '../repo/session_service.dart';
import '../repo/staff_auth_service.dart';
import '../constants/app_theme.dart';
import '../constants/theme_controller.dart';
import '../widgets/ns_primary_button.dart';
import '../widgets/ns_settings_list.dart';
import 'delete_profile_screen.dart';

/// Preferences for account, language, appearance, App Lock, and privacy data
/// export, laid out as an Apple-style grouped list.
///
/// The lock section is deliberately separate from the sign-in flow: a citizen
/// or staff member can enable or remove the device check without signing out,
/// as long as Remember me is on for this device.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    this.controller,
    this.languageController,
    this.sessionService = const SessionService(),
    this.biometricService,
    this.dataExportService,
    this.authService = const AuthService(),
  });

  /// Injectable for tests; defaults to the app-wide controller.
  final ThemeController? controller;
  final LanguageController? languageController;

  final SessionService sessionService;
  final BiometricService? biometricService;
  final DataExportService? dataExportService;

  /// Passed to [DeleteProfileScreen] so the citizen deletes their own profile.
  final AuthService authService;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<SettingsViewModel>(
      create: (_) => SettingsViewModel(
        controller: controller,
        languageController: languageController,
        sessionService: sessionService,
        biometricService: biometricService,
        dataExportService: dataExportService,
        authService: authService,
      )..start(),
      child: const _SettingsView(),
    );
  }
}

class _SettingsView extends StatefulWidget {
  const _SettingsView();

  @override
  State<_SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<_SettingsView>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Refresh device security and export expiry state when returning to the app.
    if (state == AppLifecycleState.resumed) {
      context.read<SettingsViewModel>().onResumed();
    }
  }

  Future<void> _openChangePassword() async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => const _ChangePasswordSheet(),
    );
    if (changed != true || !mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(context.l10n.staffPasswordChanged)));
  }

  Future<void> _openDeleteProfile(SettingsViewModel vm) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DeleteProfileScreen(authService: vm.authService),
      ),
    );
  }

  Future<void> _setAppLock(SettingsViewModel vm, bool next) async {
    final message = await vm.setAppLock(next);
    if (!mounted || message == null) return;
    _showSecurityMessage(message);
  }

  void _showSecurityMessage(String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 4)),
      );
  }

  Future<void> _requestDataExport(SettingsViewModel vm) async {
    if (vm.exportBusy) return;
    final strings = AppStrings.forLocale(vm.resolvedLanguageController.value);
    final result = await vm.requestDataExport(
      vm.resolvedLanguageController.value.code,
    );
    if (!mounted) return;
    switch (result) {
      case ExportRequested(:final email):
        _showSecurityMessage(strings.dataExportSuccessMessage(email));
      case ExportRequestFailed(:final message):
        _showSecurityMessage(message ?? strings.errUnknown);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<SettingsViewModel>();
    return ValueListenableBuilder<AppLocale>(
      valueListenable: vm.localeListenable,
      builder: (context, currentLocale, _) {
        final strings = AppStrings.forLocale(currentLocale);
        return ValueListenableBuilder<ThemeMode>(
          valueListenable: vm.themeListenable,
          builder: (context, mode, _) {
            final tokens = NsColors.of(context);
            final isStaff = vm.staffSession != null;

            return Scaffold(
              backgroundColor: tokens.background,
              appBar: AppBar(
                backgroundColor: tokens.background,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                scrolledUnderElevation: 0,
                toolbarHeight: 44,
              ),
              body: SafeArea(
                top: false,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 36),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 22),
                      child: Text(
                        strings.settingsTitle,
                        style: TextStyle(
                          fontSize: 31,
                          height: 1.1,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.9,
                          color: tokens.heading,
                        ),
                      ),
                    ),

                    // ── Language ───────────────────────────────────────────
                    NsSettingsGroup(
                      title: strings.languageTitle,
                      footer: strings.languageSubtitle,
                      children: [
                        NsSettingsRow(
                          key: const Key('language-mode-en'),
                          icon: Icons.language_rounded,
                          title: 'English',
                          subtitle: strings.languageEnglishDesc,
                          trailing: currentLocale.isEnglish
                              ? _selectedMark()
                              : null,
                          onTap: () =>
                              vm.resolvedLanguageController.setLocale(AppLocale.en),
                        ),
                        NsSettingsRow(
                          key: const Key('language-mode-ne'),
                          icon: Icons.translate_rounded,
                          title: 'नेपाली',
                          subtitle: strings.languageNepaliDesc,
                          trailing: currentLocale.isNepali
                              ? _selectedMark()
                              : null,
                          onTap: () =>
                              vm.resolvedLanguageController.setLocale(AppLocale.ne),
                        ),
                      ],
                    ),
                    const SizedBox(height: 26),

                    // ── Appearance ─────────────────────────────────────────
                    NsSettingsGroup(
                      title: strings.themeTitle,
                      footer: strings.themeSubtitle,
                      children: [
                        _ThemeRow(
                          mode: ThemeMode.system,
                          icon: Icons.brightness_auto_rounded,
                          title: strings.themeSystem,
                          subtitle: strings.themeSystemDesc,
                          selected: mode == ThemeMode.system,
                          onTap: () =>
                              vm.themeController.setMode(ThemeMode.system),
                        ),
                        _ThemeRow(
                          mode: ThemeMode.light,
                          icon: Icons.light_mode_rounded,
                          title: strings.themeLight,
                          subtitle: strings.themeLightDesc,
                          selected: mode == ThemeMode.light,
                          onTap: () => vm.themeController.setMode(ThemeMode.light),
                        ),
                        _ThemeRow(
                          mode: ThemeMode.dark,
                          icon: Icons.dark_mode_rounded,
                          title: strings.themeDark,
                          subtitle: strings.themeDarkDesc,
                          selected: mode == ThemeMode.dark,
                          onTap: () => vm.themeController.setMode(ThemeMode.dark),
                        ),
                      ],
                    ),
                    const SizedBox(height: 26),

                    // ── Reports ────────────────────────────────────────────
                    NsSettingsGroup(
                      title: 'Reports',
                      footer:
                          'Adds an AI photo helper to the report screen. It '
                          'suggests a category, a severity and a short '
                          'description.',
                      children: [
                        NsSettingsRow(
                          icon: Icons.auto_awesome_rounded,
                          title: 'Smart Capture',
                          subtitle: vm.smartCaptureEnabled
                              ? 'On · Shown in the report screen'
                              : 'Off',
                          trailing: vm.smartCaptureLoading
                              ? _busyMark(tokens)
                              : CupertinoSwitch(
                                  key: const Key('settings-smart-capture'),
                                  value: vm.smartCaptureEnabled,
                                  onChanged: vm.setSmartCapture,
                                  activeTrackColor: Theme.of(
                                    context,
                                  ).colorScheme.primary,
                                ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 26),

                    // ── Security ───────────────────────────────────────────
                    NsSettingsGroup(
                      title: 'Security',
                      footer:
                          'Your face, fingerprint, and PIN are checked by your '
                          'phone. NagarSathi only receives a yes or no.',
                      children: [
                        _AppLockRow(
                          availability: vm.availability,
                          enabled: vm.appLockEnabled,
                          rememberMe: vm.rememberMe,
                          loading: vm.securityLoading,
                          busy: vm.securityBusy,
                          onToggle: (next) => _setAppLock(vm, next),
                        ),
                        if (!vm.securityLoading &&
                            (vm.availability?.isSupported ?? false))
                          if (vm.availability?.methodSummary != null)
                            NsSettingsNote(
                              icon: Icons.task_alt_rounded,
                              color: tokens.accentText,
                              text:
                                  'Available: '
                                  '${vm.availability!.methodSummary}',
                            ),
                        if (!vm.securityLoading &&
                            !(vm.availability?.isSupported ?? false))
                          NsSettingsNote(
                            icon: Icons.error_outline_rounded,
                            text:
                                'No fingerprint, face scan, or screen lock PIN '
                                'found. Add one in your phone settings to use '
                                'app lock.',
                          ),
                        if (!vm.securityLoading &&
                            (vm.availability?.isSupported ?? false) &&
                            !vm.rememberMe &&
                            !vm.appLockEnabled)
                          NsSettingsNote(
                            icon: Icons.lock_clock_rounded,
                            text:
                                'Turning this on needs Remember me. Sign in '
                                'again and choose Remember me, then come back '
                                'here.',
                          ),
                        if (vm.securityError != null)
                          NsSettingsNote(
                            icon: Icons.error_outline_rounded,
                            color: Theme.of(context).colorScheme.error,
                            text: vm.securityError!,
                          ),
                      ],
                    ),
                    const SizedBox(height: 26),

                    // ── Privacy ────────────────────────────────────────────
                    NsSettingsGroup(
                      title: strings.privacyTitle,
                      footer: strings.dataExportFootnote,
                      children: [
                        _PrivacyHeader(
                          strings: strings,
                          latestExport: vm.latestExport,
                          registeredEmail: vm.registeredEmail,
                        ),
                        if (!vm.exportLoading && vm.latestExport != null)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                            child: _ExportSummaryBox(
                              strings: strings,
                              export: vm.latestExport!,
                              isExpired: vm.latestExport!.isExpiredAt(),
                            ),
                          ),
                        if (vm.exportError != null)
                          NsSettingsNote(
                            icon: Icons.error_outline_rounded,
                            color: Theme.of(context).colorScheme.error,
                            text: vm.exportError!,
                          ),
                        _DownloadRow(
                          strings: strings,
                          busy: vm.exportBusy,
                          onTap: () => _requestDataExport(vm),
                        ),
                      ],
                    ),
                    const SizedBox(height: 26),

                    // ── Account (last, so deletion sits at the very bottom) ─
                    NsSettingsGroup(
                      title: 'Account',
                      children: [
                        if (isStaff)
                          NsSettingsRow(
                            key: const Key('settings-change-password'),
                            icon: Icons.lock_reset_rounded,
                            title: strings.staffChangePassword,
                            subtitle: strings.staffPasswordLengthHint,
                            showChevron: true,
                            onTap: _openChangePassword,
                          )
                        else
                          NsSettingsRow(
                            key: const Key('settings-delete-profile'),
                            icon: Icons.person_remove_outlined,
                            iconBackground: tokens.surfaceSoft,
                            iconColor: Theme.of(context).colorScheme.error,
                            title: 'Delete my profile',
                            subtitle:
                                'Removes your reports, comments and saved '
                                'details.',
                            danger: true,
                            showChevron: true,
                            onTap: () => _openDeleteProfile(vm),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _selectedMark() {
    final scheme = Theme.of(context).colorScheme;
    return Icon(Icons.check_rounded, size: 20, color: scheme.primary);
  }

  Widget _busyMark(NsColors tokens) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Icon(Icons.hourglass_top_rounded, size: 18, color: tokens.muted),
    );
  }
}

class _ThemeRow extends StatelessWidget {
  const _ThemeRow({
    required this.mode,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final ThemeMode mode;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Semantics(
      button: true,
      selected: selected,
      label: title,
      child: NsSettingsRow(
        key: Key('theme-mode-${mode.name}'),
        icon: icon,
        title: title,
        subtitle: subtitle,
        onTap: onTap,
        trailing: selected
            ? Icon(
                Icons.check_circle_rounded,
                size: 20,
                color: scheme.primary,
              )
            : null,
      ),
    );
  }
}

/// Row for the App Lock switch, with the ON/OFF badge and its live subtitle.
class _AppLockRow extends StatelessWidget {
  const _AppLockRow({
    required this.availability,
    required this.enabled,
    required this.rememberMe,
    required this.loading,
    required this.busy,
    required this.onToggle,
  });

  final BiometricAvailability? availability;
  final bool enabled;
  final bool rememberMe;
  final bool loading;
  final bool busy;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final supported = availability?.isSupported ?? false;
    final canToggle = !loading && !busy && supported;

    return NsSettingsRow(
      icon: _glyph(),
      title: 'App lock',
      subtitle: _subtitle(),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!loading && supported)
            NsSettingsBadge(label: enabled ? 'ON' : 'OFF', active: enabled),
          const SizedBox(width: 8),
          if (loading || busy)
            Icon(Icons.hourglass_top_rounded, size: 18, color: tokens.muted)
          else
            Switch.adaptive(
              value: enabled,
              onChanged: canToggle && (enabled || rememberMe)
                  ? onToggle
                  : null,
              activeThumbColor: scheme.onPrimary,
              activeTrackColor: scheme.primary,
            ),
        ],
      ),
    );
  }

  String _subtitle() {
    if (loading) return 'Checking what this phone supports…';
    final availability = this.availability;
    if (availability == null || !availability.isSupported) {
      return 'Fingerprint, face scan, or screen lock PIN';
    }
    if (enabled) {
      return 'Ask for ${availability.methodSummary.toLowerCase()} when '
          'NagarSathi reopens.';
    }
    if (!rememberMe) {
      return 'Off • Needs Remember me on this device.';
    }
    return 'Off • Add a device check to a remembered session.';
  }

  IconData _glyph() {
    final availability = this.availability;
    if (availability == null || !availability.isSupported) {
      return Icons.lock_outline_rounded;
    }
    if (availability.hasFace) return Icons.face_rounded;
    if (availability.hasFingerprint) return Icons.fingerprint_rounded;
    if (availability.hasIris) return Icons.remove_red_eye_rounded;
    return Icons.pin_rounded;
  }
}

/// Title row of the privacy group: what the archive holds and its state.
class _PrivacyHeader extends StatelessWidget {
  const _PrivacyHeader({
    required this.strings,
    required this.latestExport,
    required this.registeredEmail,
  });

  final AppStrings strings;
  final DataExportRequest? latestExport;
  final String? registeredEmail;

  @override
  Widget build(BuildContext context) {
    final export = latestExport;
    final isExpired = export != null && export.isExpiredAt();
    final email = registeredEmail;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NsSettingsRow(
          icon: Icons.archive_rounded,
          title: strings.dataExportCardTitle,
          subtitle: strings.dataExportCardDesc,
          trailing: export == null
              ? null
              : NsSettingsBadge(
                  label: isExpired
                      ? strings.dataExportExpiredBadge
                      : export.status == DataExportStatus.sent
                      ? strings.dataExportEmailSentBadge
                      : strings.dataExportRequestedBadge,
                  active: !isExpired,
                ),
        ),
        NsSettingsNote(
          icon: Icons.data_object_rounded,
          color: NsColors.of(context).accentText,
          text: strings.dataExportFormatsLine,
        ),
        NsSettingsNote(
          icon: Icons.mark_email_read_rounded,
          color: NsColors.of(context).accentText,
          text: email != null && email.isNotEmpty
              ? '${strings.dataExportDeliveryLine} ($email)'
              : strings.dataExportDeliveryLine,
        ),
        NsSettingsNote(
          icon: Icons.timer_outlined,
          text: strings.dataExportExpiryLine,
        ),
      ],
    );
  }
}

/// Tinted action row that asks the backend for a fresh archive.
class _DownloadRow extends StatelessWidget {
  const _DownloadRow({
    required this.strings,
    required this.busy,
    required this.onTap,
  });

  final AppStrings strings;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return NsSettingsRow(
      key: const Key('download-my-data-button'),
      icon: Icons.download_rounded,
      title: strings.downloadMyData,
      accent: busy ? false : true,
      onTap: busy ? null : onTap,
      trailing: busy
          ? SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: scheme.primary,
              ),
            )
          : Icon(
              Icons.arrow_circle_down_rounded,
              size: 22,
              color: scheme.primary,
            ),
    );
  }
}

/// Receipt box shown after an export exists: address, expiry and counts.
class _ExportSummaryBox extends StatelessWidget {
  const _ExportSummaryBox({
    required this.strings,
    required this.export,
    required this.isExpired,
  });

  final AppStrings strings;
  final DataExportRequest export;
  final bool isExpired;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final remaining = export.remainingAt();
    final hours = remaining.inHours;
    final minutes = remaining.inMinutes.remainder(60);

    return Container(
      key: const Key('data-export-summary-box'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.surfaceSoft,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            strings.dataExportSentTo(export.email),
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: tokens.ink,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            isExpired
                ? strings.dataExportExpiredNotice
                : strings.dataExportExpiresIn(hours, minutes),
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: isExpired
                  ? Theme.of(context).colorScheme.error
                  : tokens.accentText,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            strings.dataExportCounts(export.reportCount, export.commentCount),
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

/// Lets a signed-in staff member or super admin replace their password without
/// signing out. Both fields stay obscured; the same length rule as the forced
/// first-login change applies.
class _ChangePasswordSheet extends StatefulWidget {
  const _ChangePasswordSheet();

  @override
  State<_ChangePasswordSheet> createState() => _ChangePasswordSheetState();
}

class _ChangePasswordSheetState extends State<_ChangePasswordSheet> {
  final _newController = TextEditingController();
  final _confirmController = TextEditingController();
  final _staffAuth = const StaffAuthService();

  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _newController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final strings = context.l10n;
    final next = _newController.text;

    if (next.trim().length < 6) {
      setState(() => _error = strings.staffPasswordLengthError);
      return;
    }
    if (next != _confirmController.text) {
      setState(() => _error = strings.staffPasswordMismatch);
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      await _staffAuth.updateStaffPassword(next);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on AuthFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not change the password. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final viewInsets = MediaQuery.of(context).viewInsets;

    return Padding(
      padding: EdgeInsets.fromLTRB(24, 8, 24, 24 + viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            strings.staffChangePassword,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: tokens.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            strings.staffPasswordLengthHint,
            style: TextStyle(fontSize: 13, color: tokens.muted),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('change-password-new'),
            controller: _newController,
            obscureText: true,
            enabled: !_busy,
            decoration: InputDecoration(labelText: strings.staffNewPassword),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('change-password-confirm'),
            controller: _confirmController,
            obscureText: true,
            enabled: !_busy,
            decoration: InputDecoration(labelText: strings.confirmPassword),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: const TextStyle(fontSize: 12, color: AppColors.error),
            ),
          ],
          const SizedBox(height: 20),
          NsPrimaryButton(
            label: strings.staffChangePassword,
            isLoading: _busy,
            onPressed: _submit,
            icon: Icons.lock_reset_rounded,
          ),
        ],
      ),
    );
  }
}
