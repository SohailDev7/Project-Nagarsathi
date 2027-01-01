import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:picons/picons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../constants/wards_catalog.dart';
import '../repo/emergency_alert_coordinator.dart';
import '../viewmodel/home_view_model.dart';
import '../constants/app_strings.dart';
import '../model/citizen_avatar.dart';
import '../model/citizen_location.dart';
import '../model/civic_report.dart';
import '../model/issue_category.dart';
import '../model/municipality.dart';
import '../model/user_profile.dart';
import '../repo/auth_service.dart';
import '../repo/location_service.dart';
import '../repo/notification_store.dart';
import '../repo/profile_service.dart';
import '../repo/push_service.dart';
import '../repo/report_notification_service.dart';
import '../constants/app_theme.dart';
import '../widgets/ns_app_lock_prompt.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_bottom_nav.dart';
import '../widgets/ns_chip.dart';
import '../widgets/feed_shared.dart';
import '../widgets/ns_entrance.dart';
import '../widgets/ns_mascot.dart';
import '../widgets/ns_ios_widgets.dart';
import '../widgets/ns_profile_setup_dialog.dart';
import '../widgets/ns_primary_button.dart';
import '../widgets/ns_ranjana_text.dart';
import '../widgets/ns_remember_me_notification.dart';
import '../widgets/ns_route.dart';
import '../widgets/ns_user_avatar.dart';
import '../widgets/ns_ward_picker.dart';
import '../repo/developer_mode_service.dart';
import '../widgets/ns_dev_switch_sheet.dart';
import '../repo/account_switcher_service.dart';
import '../widgets/update_dialog.dart';
import 'citizen_profile_screen.dart';
import 'feed_screen.dart';
import 'login_screen.dart';
import 'map_screen.dart';
import 'my_reports_screen.dart';
import 'notifications_screen.dart';
import 'around_ward_screen.dart';
import 'municipality_info_screen.dart';
import 'report_issue_screen.dart';
import 'ward_info_screen.dart';
import 'settings_screen.dart';

/// Citizen home. A community reporting feed with the four primary
/// destinations in a bottom bar; only Home is available for now.
class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    this.locationService = const LocationService(),
    this.authService = const AuthService(),
    this.initialName,
    this.initialEmail,
    this.showRememberMePrompt = false,
  });

  /// Overridable for tests so the confirmation flow can run without the
  /// location plugin.
  final LocationService locationService;
  final AuthService authService;
  final String? initialName;
  final String? initialEmail;
  final bool showRememberMePrompt;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<HomeViewModel>(
      create: (_) => HomeViewModel(
        locationService: locationService,
        authService: authService,
        initialName: initialName,
        initialEmail: initialEmail,
      )..start(),
      child: _HomeView(showRememberMePrompt: showRememberMePrompt),
    );
  }
}

class _HomeView extends StatefulWidget {
  const _HomeView({required this.showRememberMePrompt});

  final bool showRememberMePrompt;

  @override
  State<_HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends State<_HomeView> with WidgetsBindingObserver {
  /// The tab currently on screen. The shell keeps every visited tab alive, so
  /// going Home → Profile → Home reuses the loaded data instead of rebuilding
  /// and re-fetching the screen.
  int _tabIndex = 0;
  final Set<int> _visitedTabs = <int>{0};
  StreamSubscription<User?>? _authSubscription;

  void _selectTab(int index) {
    if (index < 0 || index > 3 || index == _tabIndex) return;
    HapticFeedback.selectionClick();
    setState(() {
      _tabIndex = index;
      _visitedTabs.add(index);
    });
  }

  /// Developer mode flag, cached for the account sheet.
  bool _devMode = DeveloperModeService.cachedEnabled;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refreshDevMode());
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // US-27 Phase 5: a report notification tap waits until the signed-in
      // citizen home and navigator are ready, then opens the report timeline.
      _startNotificationGate();
      final vm = context.read<HomeViewModel>();
      unawaited(
        PushService.instance.initialize(
          onOpenReports: _openFeed,
          onOpenUpdate: _openNotifications,
        ),
      );
      await _maybeCompleteProfile(vm);
      if (!mounted) return;

      // Citizens who did not see the profile dialog are asked about remembering
      // right away; waiting behind the ward prompt made the notification feel
      // like it arrived late.
      if (widget.showRememberMePrompt && !vm.rememberAnsweredInProfile) {
        await _maybePromptRememberMe(vm);
        if (!mounted) return;
      }

      // Ask for the ward only once the profile is done, so the system location
      // prompt never appears behind a dialog.
      await _restoreLocation(vm);
      if (!mounted || !widget.showRememberMePrompt) return;
      if (vm.rememberAnsweredInProfile && vm.rememberFromProfile) {
        await _offerAppLock();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // The background isolate can add a message while the app is away.
    unawaited(NotificationStore.instance.reload());
    unawaited(PushService.instance.registerToken());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authSubscription?.cancel();
    _authSubscription = null;
    ReportNotificationCoordinator.instance.markNotReady();
    super.dispose();
  }

  /// US-27 review: the citizen home exists only after Firebase startup, the
  /// email-verification gate and navigation are ready. It still waits for a
  /// resolved signed-in Firebase user before it allows a pending tap to open.
  void _startNotificationGate() {
    final coordinator = ReportNotificationCoordinator.instance;
    if (!AuthService.isConfigured) {
      coordinator.markNotReady();
      return;
    }
    try {
      if (FirebaseAuth.instance.currentUser != null) coordinator.markReady();
      _authSubscription = FirebaseAuth.instance.authStateChanges().listen(
        (user) {
          if (!mounted) return;
          if (user == null) {
            coordinator.markNotReady();
          } else {
            coordinator.markReady();
          }
        },
        onError: (Object _) {
          if (mounted) coordinator.markNotReady();
        },
      );
    } catch (_) {
      coordinator.markNotReady();
    }
  }

  Future<void> _openNotifications() async {
    HapticFeedback.selectionClick();
    await openNotifications(context, onOpenReports: _openFeed);
  }

  /// Asks brand-new citizens (and anyone who signed in before the profile
  /// step existed) for the name, unique username and optional phone that the
  /// shortened sign-up no longer collects.
  Future<void> _maybeCompleteProfile(HomeViewModel vm) async {
    final request = await vm.loadProfileSetupRequest();
    if (!mounted || request == null) return;

    final result = await showProfileSetupDialog(
      context: context,
      profile: request.profile,
      onSignOut: _signOut,
    );
    if (!mounted || result == null || result.name.isEmpty) return;

    // First-time citizens choose "Remember me" inside this same dialog, so
    // persist it here and keep the separate popup from appearing.
    await vm.applyProfileSetup(result.name, result.rememberMe);
  }

  /// Offers to protect the remembered session with the device lock once the
  /// profile dialog (or the remember-me popup) has enabled remembering.
  Future<void> _offerAppLock() async {
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;
    await showAppLockOffer(context: context);
  }

  Future<void> _maybePromptRememberMe(HomeViewModel vm) async {
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    final remembered = await showRememberMeNotification(
      context: context,
      isStaff: false,
    );
    if (!mounted || remembered != true) return;

    // Remember me is now on. Offer the device-lock layer while the choice is
    // still fresh, but never insist: a user can enable it later in Settings.
    vm.markRememberedFromPrompt();
    await _offerAppLock();
  }

  Future<void> _restoreLocation(HomeViewModel vm) async {
    final saved = await vm.restoreSavedLocation();
    if (!mounted || saved != null) return;

    // Offline demo mode has no profile to store the ward on (and widget tests
    // have no location plugins), so leave the pill as "Set your location".
    if (!vm.locationPromptEligible) return;

    // Ask once per install: after a decline or a failed read the citizen starts
    // detection from the location pill instead of being prompted every launch.
    if (await vm.wasLocationPrompted()) return;
    if (!mounted) return;
    await vm.markLocationPrompted();
    if (!mounted) return;
    await _detectLocation(vm);
  }

  Future<void> _detectLocation(HomeViewModel vm) async {
    if (vm.locating) return;

    final result = await vm.detectLocation();
    if (!mounted) return;

    switch (result) {
      case LocationDetected(:final location):
        final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => _ConfirmWardDialog(location: location),
        );
        if (!mounted) return;
        if (confirmed != true) {
          _showMessage(context.l10n.wardNotConfirmed);
          await _offerWardPicker(
            vm,
            initialMunicipality: location.municipality,
            fix: (latitude: location.latitude, longitude: location.longitude),
          );
          return;
        }
        await _applyLocation(vm, location);
      case LocationDetectTimedOut():
        _showMessage(context.l10n.locationTimeout);
      case LocationDetectFailed(:final message):
        _showMessage(message);
        // Never leave the citizen stuck: let them pick the ward by hand.
        await _offerWardPicker(vm);
      case LocationDetectDenied():
      case LocationDetectUnavailable():
        // No platform plugin (widget tests) or an unexpected platform error.
        break;
    }
  }

  /// Saves a confirmed or hand-picked ward and reports the outcome.
  Future<void> _applyLocation(
    HomeViewModel vm,
    CitizenLocation location,
  ) async {
    final status = await vm.applyLocation(location);
    if (!mounted) return;

    final strings = context.l10n;
    _showMessage(switch (status) {
      LocationSaveStatus.sessionOnly => strings.wardSavedSession,
      LocationSaveStatus.saved => strings.wardSavedProfile,
      LocationSaveStatus.syncFailed => strings.wardSyncFailed,
    });
  }

  /// Manual fallback for reverse geocoders that omit the ward name, which is
  /// common on Nepali addresses. The citizen picks their ward and it is saved
  /// exactly like a detected one.
  Future<void> _offerWardPicker(
    HomeViewModel vm, {
    String? initialMunicipality,
    ({double latitude, double longitude})? fix,
  }) async {
    final lastFix = fix ?? await vm.lastKnownFix();
    if (!mounted) return;
    final picked = await showWardPicker(
      context,
      initialMunicipality: initialMunicipality ?? vm.location?.municipality,
      fix: lastFix,
    );
    if (picked == null || !mounted) return;
    await _applyLocation(vm, picked);
  }

  void _showMessage(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _checkForUpdates(HomeViewModel vm) async {
    if (vm.checkingForUpdate) return;

    final result = await vm.checkForUpdates();
    if (!mounted) return;

    switch (result) {
      case UpdateUpToDate():
        _showMessage(context.l10n.upToDate);
      case UpdateAvailable(:final update):
        await showUpdateDialog(
          context: context,
          update: update,
          service: vm.updateService,
        );
      case UpdateCheckFailed(:final message):
        _showMessage(context.l10n.updateCheckFailed(message));
    }
  }

  void _onNavSelected(HomeViewModel vm, int index) {
    if (index < 0 || index > 3) {
      _comingSoon();
      return;
    }
    _selectTab(index);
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

  void _openFeed() => _selectTab(1);

  /// Opens the list of every report filed in the citizen's ward.
  void _openAroundWard(int? ward) {
    HapticFeedback.selectionClick();
    Navigator.of(context)
        .push(NsPageRoute<void>(builder: (_) => AroundWardScreen(ward: ward)));
  }

  /// Opens the official information screen for the citizen's ward.
  void _openWardInfo(Municipality municipality, int? savedWard) {
    HapticFeedback.selectionClick();
    final ward = savedWard != null && municipality.hasWard(savedWard)
        ? savedWard
        : 1;
    Navigator.of(context).push(
      NsPageRoute<void>(
        builder: (_) => WardInfoScreen(
          municipality: municipality,
          wardNumber: ward,
        ),
      ),
    );
  }

  /// Opens the official information screen for the citizen's municipality.
  void _openMunicipalityInfo(Municipality municipality) {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      NsPageRoute<void>(
        builder: (_) => MunicipalityInfoScreen(municipality: municipality),
      ),
    );
  }

  /// Opens the citizen's full report history from the home top bar.
  void _openMyReports() {
    HapticFeedback.selectionClick();
    Navigator.of(context)
        .push(NsPageRoute<void>(builder: (_) => const MyReportsScreen()));
  }

  Future<void> _showAccountSheet(HomeViewModel vm) async {
    HapticFeedback.selectionClick();
    await vm.loadProfile();
    if (!mounted) return;

    User? user;
    try {
      if (AuthService.isConfigured) {
        user = FirebaseAuth.instance.currentUser;
      }
    } catch (_) {
      // Firebase Auth is not available in local/widget tests.
    }
    final liveProfile = ProfileService.instance.notifier.value;
    final liveName = liveProfile?.displayName.trim();
    final vmName = vm.name?.trim();
    final displayName = (liveName != null && liveName.isNotEmpty)
        ? liveName
        : (vmName != null && vmName.isNotEmpty)
        ? vmName
        : (user?.displayName?.trim().isNotEmpty == true
              ? user!.displayName!.trim()
              : 'NagarSathi citizen');

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => _AccountSheet(
        name: displayName,
        email: context.l10n.citizenAccount,
        initials: vm.initials,
        avatarColor: vm.avatarColor,
        profile: liveProfile,
        version: vm.version,
        onSignOut: () {
          Navigator.of(sheetContext).pop();
          _signOut();
        },
        checkingForUpdate: vm.checkingForUpdate,
        onCheckForUpdates: () {
          Navigator.of(sheetContext).pop();
          _checkForUpdates(vm);
        },
        onOpenSettings: () async {
          Navigator.of(sheetContext).pop();
          await Navigator.of(context).push(
            NsPageRoute<void>(
              builder: (_) => SettingsScreen(
                authService: context.read<HomeViewModel>().authService,
              ),
            ),
          );
          await _refreshDevMode();
        },
        onSwitchAccount: _devMode
            ? () {
                Navigator.of(sheetContext).pop();
                showDevSwitchSheet(context);
              }
            : null,
      ),
    );
  }

  Future<void> _refreshDevMode() async {
    await const DeveloperModeService().refresh();
    if (!mounted) return;
    final enabled = DeveloperModeService.cachedEnabled;
    if (enabled != _devMode) setState(() => _devMode = enabled);
  }

  Future<void> _signOut() async {
    final vm = context.read<HomeViewModel>();
    await EmergencyAlertCoordinator.instance.clearPending();
    await AccountSwitcherService.instance.clearAll();
    await vm.signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      NsPageRoute<void>(
        style: NsTransitionStyle.fade,
        builder: (_) => const LoginScreen(),
      ),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final vm = context.watch<HomeViewModel>();

    return ValueListenableBuilder<UserProfile?>(
      valueListenable: ProfileService.instance.notifier,
      builder: (context, profile, _) {
        final savedHomeWard = profile?.homeWard ?? vm.location?.ward;
        final wardLabel = savedHomeWard != null
            ? (WardsCatalog.byNumber(savedHomeWard)?.shortLabel ??
                  'Ward $savedHomeWard')
            : null;
        final locationLabel =
            vm.location?.label ?? wardLabel ?? strings.setYourLocation;
        final tokens = NsColors.of(context);
        final latest = vm.latestMyReport;
        final (latestLabel, latestColor) = latest == null
            ? (vm.myReportsLoading ? '…' : strings.myReportsEmpty, tokens.muted)
            : feedStatusStyle(latest.status, strings, tokens);

        return PopScope(
          // Back returns to Home from another tab instead of leaving the app,
          // which is what the pushed tab routes used to do.
          canPop: _tabIndex == 0,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _selectTab(0);
          },
          child: Scaffold(
            bottomNavigationBar: NsBottomNav(
              activeIndex: _tabIndex,
              onSelect: (index) => _onNavSelected(vm, index),
            ),
            // The tabs stay mounted once visited: scroll position, loaded data
            // and the in-flight map keep their state when switching back.
            body: IndexedStack(
              index: _tabIndex,
              sizing: StackFit.expand,
              children: [
                NsBackground(
                  ambientGlow: false,
                  child: SafeArea(
                    bottom: false,
                    child: NsEntrance(
                      child: RefreshIndicator(
                        color: Theme.of(context).colorScheme.primary,
                        onRefresh: vm.refresh,
                        child: SingleChildScrollView(
                          physics: const BouncingScrollPhysics(
                            parent: AlwaysScrollableScrollPhysics(),
                          ),
                          padding: const EdgeInsets.fromLTRB(20, 10, 20, 36),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 430),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _buildTopBar(vm, profile),
                                  const SizedBox(height: 12),
                                  _buildGreeting(vm, profile),
                                  const SizedBox(height: 8),
                                  _WardRow(
                                    caption: strings.yourWard,
                                    label: locationLabel,
                                    locating: vm.locating,
                                    onTap: vm.locating
                                        ? null
                                        : () => _detectLocation(vm),
                                  ),
                                  const SizedBox(height: 16),
                                  _GlanceRow(
                                    wardValue: wardLabel ?? locationLabel,
                                    wardNote: vm.location?.municipality ?? '',
                                    onWard: () =>
                                        _openAroundWard(savedHomeWard),
                                    reportsCount: vm.myReports.length,
                                    reportsNote: latestLabel,
                                    reportsNoteColor: latestColor,
                                    reportsLoading: vm.myReportsLoading,
                                    onReports: _openMyReports,
                                  ),
                                  const SizedBox(height: 20),
                                  _PrimaryAction(
                                    label: strings.reportNow,
                                    onTap: () => _openReportWizard(vm),
                                  ),
                                  const SizedBox(height: 32),
                                  _SectionTitle(strings.yourWardMunicipality),
                                  const SizedBox(height: 12),
                                  _OfficialInfoRow(
                                    onWard: () => _openWardInfo(
                                      Municipality.fromValue(
                                        profile?.homeMunicipality ??
                                            vm.location?.municipality,
                                      ),
                                      savedHomeWard,
                                    ),
                                    onMunicipality: () =>
                                        _openMunicipalityInfo(
                                          Municipality.fromValue(
                                            profile?.homeMunicipality ??
                                                vm.location?.municipality,
                                          ),
                                        ),
                                  ),
                                  const SizedBox(height: 32),
                                  Center(
                                    child: Text(
                                      vm.version == null
                                          ? strings.appTagline
                                          : strings.versionText(vm.version!),
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: NsColors.of(context).muted,
                                      ),
                                    ),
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
                if (_visitedTabs.contains(1))
                  FeedScreen(
                    showBottomNav: false,
                    onOpenMap: () => _selectTab(2),
                    onOpenProfile: () => _selectTab(3),
                  )
                else
                  const SizedBox.shrink(),
                if (_visitedTabs.contains(2))
                  MapScreen(
                    showBottomNav: false,
                    onOpenFeed: () => _selectTab(1),
                    onOpenProfile: () => _selectTab(3),
                  )
                else
                  const SizedBox.shrink(),
                if (_visitedTabs.contains(3))
                  CitizenProfileScreen(
                    showBottomNav: false,
                    initialName: vm.name,
                    onOpenAccountMenu: () => _showAccountSheet(vm),
                    onOpenFeed: () => _selectTab(1),
                    onProfileChanged: (name) {
                      vm.updateName(name);
                    },
                  )
                else
                  const SizedBox.shrink(),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Opens the guided report wizard, optionally with a category already picked
  /// from the home feed. The ward comes from the confirmed location or profile,
  /// so the report is routed without asking again.
  Future<void> _openReportWizard(
    HomeViewModel vm, {
    ReportCategory? category,
  }) async {
    HapticFeedback.selectionClick();
    final profile = ProfileService.instance.notifier.value;
    final location = vm.location;
    final submitted = await Navigator.of(context).push<bool>(
      NsPageRoute<bool>(
        builder: (_) => ReportIssueScreen(
          initialCategory: category == null
              ? null
              : IssueCategory.fromReportCategory(category),
          ward: location?.ward ?? profile?.homeWard,
          municipality: location?.municipality,
          latitude: location?.latitude,
          longitude: location?.longitude,
        ),
      ),
    );
    if (submitted == true && mounted) await vm.loadReports();
  }

  Widget _buildTopBar(HomeViewModel vm, [UserProfile? profile]) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        _BellButton(onTap: _openNotifications),
        const SizedBox(width: 10),
        _AvatarButton(
          key: const Key('home-avatar'),
          initials: vm.initials,
          color: vm.avatarColor,
          profile: profile,
          onTap: () => _showAccountSheet(vm),
        ),
      ],
    );
  }

  Widget _buildGreeting(HomeViewModel vm, [UserProfile? profile]) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final liveName = profile?.displayName.trim();
    final firstName = (liveName != null && liveName.isNotEmpty)
        ? liveName.split(RegExp(r'\s+')).first
        : vm.firstNameOr(strings.neighbour);

    final hour = DateTime.now().hour;
    final caption = hour < 12
        ? strings.goodMorning
        : hour < 17
        ? strings.goodAfternoon
        : strings.goodEvening;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.greeting(firstName),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 34,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  color: tokens.heading,
                  letterSpacing: -1.0,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                caption,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: tokens.muted,
                  letterSpacing: -0.1,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        const Padding(
          padding: EdgeInsets.only(bottom: 2),
          child: NsMascot(
            size: 36,
            mood: NsMascotMood.happy,
            look: Offset(0, 0.3),
          ),
        ),
      ],
    );
  }
}

/// A flat surface that dips a little while it is pressed, the way an iOS
/// control does. Every tappable card on home uses it, so the whole screen has
/// the same feel.
class _Pressable extends StatefulWidget {
  const _Pressable({
    required this.onTap,
    required this.child,
    this.color,
    this.radius = 22,
    this.bordered = true,
    this.label,
  });

  final VoidCallback onTap;
  final Widget child;
  final Color? color;
  final double radius;
  final bool bordered;
  final String? label;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final radius = BorderRadius.circular(widget.radius);
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    return Semantics(
      button: true,
      label: widget.label,
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1,
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 140),
        curve: Curves.easeOut,
        child: Material(
          color: widget.color ?? tokens.surface,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            onHighlightChanged: _setPressed,
            borderRadius: radius,
            child: Container(
              decoration: widget.bordered
                  ? BoxDecoration(
                      borderRadius: radius,
                      border: Border.all(color: tokens.hairline, width: 1),
                    )
                  : null,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// The pair of cards under the greeting: the citizen's ward, then their own
/// reports. Both cards keep the same height so the row reads as one unit.
class _GlanceRow extends StatelessWidget {
  const _GlanceRow({
    required this.wardValue,
    required this.wardNote,
    required this.onWard,
    required this.reportsCount,
    required this.reportsNote,
    required this.reportsNoteColor,
    required this.reportsLoading,
    required this.onReports,
  });

  final String wardValue;
  final String wardNote;
  final VoidCallback onWard;
  final int reportsCount;
  final String reportsNote;
  final Color reportsNoteColor;
  final bool reportsLoading;
  final VoidCallback onReports;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _GlanceCard(
              icon: PiconsFill.mapTrifold,
              caption: strings.wardReports,
              value: wardValue,
              note: wardNote,
              onTap: onWard,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _GlanceCard(
              key: const Key('home-my-reports'),
              icon: PiconsFill.fileText,
              caption: strings.myReports,
              value: reportsLoading ? '…' : '$reportsCount',
              note: reportsNote,
              noteColor: reportsNoteColor,
              onTap: onReports,
            ),
          ),
        ],
      ),
    );
  }
}

class _GlanceCard extends StatelessWidget {
  const _GlanceCard({
    super.key,
    required this.icon,
    required this.caption,
    required this.value,
    required this.note,
    required this.onTap,
    this.noteColor,
  });

  final IconData icon;
  final String caption;
  final String value;
  final String note;
  final VoidCallback onTap;
  final Color? noteColor;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return _Pressable(
      onTap: onTap,
      label: '$caption, $value',
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: tokens.mint.withValues(alpha: isDark ? 0.22 : 0.5),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 18, color: tokens.accentText),
            ),
            const SizedBox(height: 12),
            Text(
              caption,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                height: 1.2,
                fontWeight: FontWeight.w400,
                color: tokens.muted,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 17,
                height: 1.3,
                fontWeight: FontWeight.w600,
                color: tokens.heading,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                if (noteColor != null) ...[
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: noteColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                ],
                Expanded(
                  child: Text(
                    note,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.3,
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
    );
  }
}

class _BellButton extends StatelessWidget {
  const _BellButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return ListenableBuilder(
      listenable: NotificationStore.instance,
      builder: (context, _) {
        final unread = NotificationStore.instance.unreadCount;

        return Semantics(
          button: true,
          label: unread > 0 ? 'Notifications, $unread unread' : 'Notifications',
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              customBorder: const CircleBorder(),
              child: Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tokens.surface,
                  shape: BoxShape.circle,
                  border: Border.all(color: tokens.hairline, width: 0.8),
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(
                      PiconsFill.bell,
                      size: 19,
                      color: tokens.heading,
                    ),
                    if (unread > 0)
                      Positioned(
                        right: -8,
                        top: -6,
                        child: Container(
                          constraints: const BoxConstraints(minWidth: 15),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.error,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Text(
                            unread > 9 ? '9+' : '$unread',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 9.5,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _WardRow extends StatelessWidget {
  const _WardRow({
    required this.caption,
    required this.label,
    required this.locating,
    required this.onTap,
  });

  final String caption;
  final String label;
  final bool locating;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Icon(
              locating ? PiconsFill.crosshair : PiconsFill.mapPin,
              size: 15,
              color: tokens.accentText,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    caption,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: tokens.muted,
                      letterSpacing: 0.1,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    locating ? context.l10n.findingYourWard : label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.ink,
                      letterSpacing: -0.2,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(PiconsFill.caretRight, size: 20, color: tokens.muted),
          ],
        ),
      ),
    );
  }
}

class _PrimaryAction extends StatelessWidget {
  const _PrimaryAction({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fill = isDark ? AppColors.primary : const Color(0xFF163B2B);
    final ink = isDark ? const Color(0xFF0B1A12) : Colors.white;

    return _Pressable(
      onTap: onTap,
      color: fill,
      radius: 14,
      bordered: false,
      label: label,
      child: SizedBox(
        height: 52,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(PiconsFill.plus, size: 20, color: ink),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: ink,
                letterSpacing: -0.3,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Text(
        label,
        style: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: NsColors.of(context).heading,
          letterSpacing: -0.6,
        ),
      ),
    );
  }
}

class _OfficialInfoRow extends StatelessWidget {
  const _OfficialInfoRow({required this.onWard, required this.onMunicipality});

  final VoidCallback onWard;
  final VoidCallback onMunicipality;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.hairline, width: 1),
      ),
      child: Column(
        children: [
          _OfficialInfoButton(
            ranjana: NsRanjanaText.yourWard,
            label: strings.yourWardInfo,
            icon: PiconsFill.buildings,
            iconColor: tokens.skyText,
            iconSurface: tokens.skySurface,
            onTap: onWard,
          ),
          Divider(
            height: 1,
            thickness: 0.6,
            indent: 66,
            color: tokens.hairline,
          ),
          _OfficialInfoButton(
            ranjana: NsRanjanaText.yourMunicipality,
            label: strings.yourMunicipalityInfo,
            icon: PiconsFill.bank,
            iconColor: tokens.amberText,
            iconSurface: tokens.amberSurface,
            onTap: onMunicipality,
          ),
        ],
      ),
    );
  }
}

class _OfficialInfoButton extends StatelessWidget {
  const _OfficialInfoButton({
    required this.ranjana,
    required this.label,
    required this.icon,
    required this.iconColor,
    required this.iconSurface,
    required this.onTap,
  });

  final String ranjana;
  final String label;
  final IconData icon;
  final Color iconColor;
  final Color iconSurface;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Semantics(
          button: true,
          label: label,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: iconSurface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, size: 20, color: iconColor),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      NsRanjanaText(
                        ranjana,
                        size: 20,
                        color: tokens.heading,
                      ),
                      const SizedBox(height: 1),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: tokens.ink,
                          letterSpacing: -0.1,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  PiconsFill.caretRight,
                  size: 20,
                  color: tokens.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AvatarButton extends StatelessWidget {
  const _AvatarButton({
    super.key,
    required this.initials,
    required this.color,
    required this.onTap,
    this.profile,
  });

  final String initials;
  final CitizenAvatarColor color;
  final VoidCallback onTap;
  final UserProfile? profile;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: NsUserAvatar(
          initials: initials,
          color: color,
          profile: profile,
          size: 40,
        ),
      ),
    );
  }
}

class _AccountSheet extends StatelessWidget {
  const _AccountSheet({
    required this.name,
    required this.email,
    required this.initials,
    required this.avatarColor,
    required this.onSignOut,
    required this.onCheckForUpdates,
    required this.onOpenSettings,
    required this.checkingForUpdate,
    this.profile,
    this.version,
    this.onSwitchAccount,
  });

  final String name;
  final String email;
  final String initials;
  final CitizenAvatarColor avatarColor;
  final UserProfile? profile;
  final String? version;
  final VoidCallback onSignOut;
  final VoidCallback onCheckForUpdates;
  final VoidCallback onOpenSettings;
  final bool checkingForUpdate;
  final VoidCallback? onSwitchAccount;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 4, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                NsUserAvatar(
                  profile: profile,
                  color: avatarColor,
                  size: 50,
                  fallbackInitials: initials,
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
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
                        email,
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
                NsChip(label: strings.citizenBadge, compact: true),
              ],
            ),
            const SizedBox(height: 18),
            NsIosGroup(
              children: [
                NsIosRow(
                  icon: PiconsFill.arrowClockwise,
                  title: checkingForUpdate
                      ? '${strings.checkForUpdates}…'
                      : strings.checkForUpdates,
                  chevron: !checkingForUpdate,
                  onTap: checkingForUpdate ? null : onCheckForUpdates,
                ),
                NsIosRow(
                  key: const Key('open-settings'),
                  icon: PiconsFill.gearSix,
                  title: strings.settings,
                  chevron: true,
                  onTap: onOpenSettings,
                ),
                NsIosRow(
                  icon: PiconsFill.signOut,
                  title: strings.signOut,
                  danger: true,
                  onTap: onSignOut,
                ),
              ],
            ),
            if (version != null) ...[
              const SizedBox(height: 12),
              Center(
                child: Text(
                  strings.versionText(version!),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.muted,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Asks the citizen to confirm the ward detected from their location.
///
/// Tapping "Yes, that's me" returns `true`; "Not quite" returns `false`.
class _ConfirmWardDialog extends StatelessWidget {
  const _ConfirmWardDialog({required this.location});

  final CitizenLocation location;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;

    return Dialog(
      backgroundColor: tokens.surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: tokens.mint,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.4),
                    width: 1.5,
                  ),
                ),
                child: Icon(
                  PiconsFill.mapPin,
                  size: 28,
                  color: tokens.accentText,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              strings.areYouFrom,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: tokens.muted,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              location.label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 24,
                height: 1.1,
                fontWeight: FontWeight.w700,
                color: tokens.heading,
                letterSpacing: -0.7,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              location.municipality,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: tokens.muted,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              strings.phoneLocationNotice,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
            const SizedBox(height: 20),
            NsPrimaryButton(
              label: strings.yesThatsMe,
              icon: PiconsFill.check,
              onPressed: () => Navigator.of(context).pop(true),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(strings.notQuite),
            ),
          ],
        ),
      ),
    );
  }
}
