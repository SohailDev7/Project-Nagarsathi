import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../constants/wards_catalog.dart';
import '../viewmodel/home_view_model.dart';
import '../constants/app_strings.dart';
import '../model/citizen_avatar.dart';
import '../model/citizen_location.dart';
import '../model/civic_report.dart';
import '../model/issue_category.dart';
import '../model/user_profile.dart';
import '../repo/auth_service.dart';
import '../repo/location_service.dart';
import '../repo/notification_store.dart';
import '../repo/profile_service.dart';
import '../repo/push_service.dart';
import '../constants/app_theme.dart';
import '../widgets/ns_app_lock_prompt.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_bottom_nav.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_entrance.dart';
import '../widgets/ns_mascot.dart';
import '../widgets/ns_outline_button.dart';
import '../widgets/ns_profile_setup_dialog.dart';
import '../widgets/ns_primary_button.dart';
import '../widgets/ns_remember_me_notification.dart';
import '../widgets/ns_route.dart';
import '../widgets/ns_user_avatar.dart';
import '../widgets/ns_ward_picker.dart';
import '../widgets/update_dialog.dart';
import 'citizen_profile_screen.dart';
import 'feed_screen.dart';
import 'login_screen.dart';
import 'map_screen.dart';
import 'my_reports_screen.dart';
import 'notifications_screen.dart';
import 'report_issue_screen.dart';
import 'report_timeline_screen.dart';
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

  void _selectTab(int index) {
    if (index < 0 || index > 3 || index == _tabIndex) return;
    HapticFeedback.selectionClick();
    setState(() {
      _tabIndex = index;
      _visitedTabs.add(index);
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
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
    super.dispose();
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

  /// Opens the citizen's full report history from the home top bar.
  void _openMyReports() {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      NsPageRoute<void>(builder: (_) => const MyReportsScreen()),
    );
  }

  /// Opens the status timeline of the signed-in citizen's own report.
  void _openReportTimeline(SubmittedReport report) {
    final rawTitle = report.description.trim();
    final title = rawTitle.isEmpty
        ? report.category.label(context.l10n)
        : rawTitle;
    final ward = report.ward;

    Navigator.of(context).push(
      NsPageRoute<void>(
        builder: (_) => ReportTimelineScreen(
          reportId: report.id,
          initialTitle: title,
          initialWard: ward == null ? null : 'Ward $ward',
        ),
      ),
    );
  }

  /// The signed-in uid, or null when Firebase is unavailable (as in tests).
  String? _currentUid() {
    try {
      if (!AuthService.isConfigured) return null;
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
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
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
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
        onOpenSettings: () {
          Navigator.of(sheetContext).pop();
          Navigator.of(context).push(
            NsPageRoute<void>(
              builder: (_) => SettingsScreen(
                authService: context.read<HomeViewModel>().authService,
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _signOut() async {
    await context.read<HomeViewModel>().signOut();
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
        // Real community reports for the saved ward; nothing here is mocked.
        final wardReports = vm.reportsForWard(savedHomeWard);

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
                        color: AppColors.primary,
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
                                  const SizedBox(height: 10),
                                  _buildGreeting(vm, profile),
                                  const SizedBox(height: 14),
                                  _WardRow(
                                    caption: strings.yourWard,
                                    label: locationLabel,
                                    locating: vm.locating,
                                    onTap: vm.locating
                                        ? null
                                        : () => _detectLocation(vm),
                                  ),
                                  const SizedBox(height: 18),
                                  _PrimaryAction(
                                    label: strings.reportNow,
                                    onTap: () => _openReportWizard(vm),
                                  ),
                                  const SizedBox(height: 30),
                                  _SectionTitle(strings.reportInOneTap),
                                  const SizedBox(height: 10),
                                  _CategoryRow(
                                    onSelect: (category) => _openReportWizard(
                                      vm,
                                      category: category,
                                    ),
                                  ),
                                  const SizedBox(height: 30),
                                  _SectionTitle(
                                    savedHomeWard == null
                                        ? strings.aroundYou
                                        : '${strings.aroundYou} · Ward $savedHomeWard',
                                    action: strings.seeAll,
                                    onAction: _openFeed,
                                  ),
                                  const SizedBox(height: 10),
                                  _WardReports(
                                    reports: wardReports.take(4).toList(),
                                    loading: vm.reportsLoading,
                                    onTapReport: (_) => _openFeed(),
                                    onTapTimeline: _openReportTimeline,
                                    viewerUid: _currentUid(),
                                    onReport: () => _openReportWizard(vm),
                                  ),
                                  const SizedBox(height: 24),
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
        _ReportsButton(onTap: _openMyReports),
        const SizedBox(width: 10),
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
                  height: 1.08,
                  fontWeight: FontWeight.w700,
                  color: tokens.heading,
                  letterSpacing: -1.2,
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

/// Square icon button in the home top bar that opens My Reports.
class _ReportsButton extends StatelessWidget {
  const _ReportsButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Semantics(
      button: true,
      label: context.l10n.myReports,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const Key('home-my-reports'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(11),
          child: Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tokens.surface,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: tokens.hairline, width: 0.8),
            ),
            child: Icon(
              Icons.description_outlined,
              size: 19,
              color: tokens.heading,
            ),
          ),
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
          label: unread > 0
              ? 'Notifications, $unread unread'
              : 'Notifications',
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              customBorder: const CircleBorder(),
              child: Container(
                width: 38,
                height: 38,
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
                      Icons.notifications_none_rounded,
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
              locating ? Icons.my_location_rounded : Icons.location_on_rounded,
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
            Icon(Icons.chevron_right_rounded, size: 20, color: tokens.muted),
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

    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: fill,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 50,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.add_rounded, size: 20, color: ink),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: ink,
                    letterSpacing: -0.2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.label, {this.action, this.onAction});

  final String label;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: tokens.heading,
              letterSpacing: -0.5,
            ),
          ),
        ),
        if (action != null)
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              action!,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: tokens.accentText,
              ),
            ),
          ),
      ],
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.onSelect});

  final ValueChanged<ReportCategory> onSelect;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final categories = [
      (ReportCategory.pothole, strings.categoryRoads, AppColors.sun),
      (ReportCategory.waste, strings.categoryGarbage, AppColors.primary),
      (ReportCategory.streetlight, strings.categoryLights, AppColors.sky),
      (ReportCategory.water, strings.categoryWaterHero, AppColors.sky),
    ];

    return Row(
      children: [
        for (var index = 0; index < categories.length; index++) ...[
          if (index > 0) const SizedBox(width: 9),
          Expanded(
            child: _CategoryTile(
              icon: categories[index].$1.icon,
              label: categories[index].$2,
              tint: categories[index].$3,
              onTap: () => onSelect(categories[index].$1),
            ),
          ),
        ],
      ],
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.icon,
    required this.label,
    required this.tint,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color tint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Material(
      color: tokens.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: tokens.hairline, width: 1),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: isDark ? 0.18 : 0.32),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  icon,
                  size: 19,
                  color: isDark ? tokens.heading : tokens.accentText,
                ),
              ),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.ink,
                    letterSpacing: -0.1,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WardReports extends StatelessWidget {
  const _WardReports({
    required this.reports,
    required this.loading,
    required this.onTapReport,
    required this.onTapTimeline,
    required this.viewerUid,
    required this.onReport,
  });

  final List<SubmittedReport> reports;
  final bool loading;
  final ValueChanged<SubmittedReport> onTapReport;
  final ValueChanged<SubmittedReport> onTapTimeline;
  final String? viewerUid;
  final VoidCallback onReport;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;

    if (loading) {
      return const _GroupCard(
        children: [_SkeletonRow(), _SkeletonRow(), _SkeletonRow()],
      );
    }

    if (reports.isEmpty) {
      return _EmptyHint(text: strings.noReportsYet);
    }

    return _GroupCard(
      children: [
        for (final report in reports)
          _WardReportCard(
            report: report,
            onTap: () => onTapReport(report),
            onOpenTimeline:
                viewerUid != null && viewerUid == report.reporterId
                    ? () => onTapTimeline(report)
                    : null,
          ),
      ],
    );
  }
}

/// One rounded surface that groups rows with hairline dividers, iOS style.
class _GroupCard extends StatelessWidget {
  const _GroupCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: tokens.hairline, width: 1),
      ),
      child: Column(
        children: [
          for (var index = 0; index < children.length; index++) ...[
            if (index > 0)
              Divider(
                height: 1,
                thickness: 1,
                indent: 62,
                endIndent: 0,
                color: tokens.hairline,
              ),
            children[index],
          ],
        ],
      ),
    );
  }
}

class _WardReportCard extends StatelessWidget {
  const _WardReportCard({
    required this.report,
    required this.onTap,
    this.onOpenTimeline,
  });

  final SubmittedReport report;
  final VoidCallback onTap;
  final VoidCallback? onOpenTimeline;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final (statusLabel, statusTone) = _statusStyle(report.status, strings);
    final thumbnail = report.thumbnailUrl;
    final place = report.locationLabel?.trim();
    final author = report.authorName?.trim() ?? '';
    final meta = [
      _relativeTime(report.createdAt, strings),
      if (place != null && place.isNotEmpty)
        place
      else if (report.ward != null)
        'Ward ${report.ward}',
      if (author.isNotEmpty) author,
    ].join(' · ');

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: SizedBox(
                width: 44,
                height: 44,
                child: thumbnail == null || thumbnail.isEmpty
                    ? _IconTile(icon: report.category.icon)
                    : Image.network(
                        thumbnail,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            _IconTile(icon: report.category.icon),
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    report.description.trim().isEmpty
                        ? report.category.label(strings)
                        : report.description.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: tokens.ink,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: tokens.muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            NsChip(label: statusLabel, tone: statusTone, compact: true),
            if (onOpenTimeline != null)
              IconButton(
                key: const Key('open-status-timeline'),
                tooltip: strings.viewStatusTimeline,
                onPressed: onOpenTimeline,
                icon: Icon(
                  Icons.timeline_rounded,
                  size: 19,
                  color: tokens.accentText,
                ),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(
                  minWidth: 32,
                  minHeight: 32,
                ),
              )
            else
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: tokens.muted,
              ),
          ],
        ),
      ),
    );
  }
}

class _IconTile extends StatelessWidget {
  const _IconTile({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.mint,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Icon(icon, size: 21, color: tokens.accentText),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          text,
          style: TextStyle(
            fontSize: 13.5,
            height: 1.45,
            fontWeight: FontWeight.w500,
            color: tokens.muted,
          ),
        ),
      ],
    );
  }
}

class _SkeletonRow extends StatelessWidget {
  const _SkeletonRow();

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: tokens.surfaceSoft,
              borderRadius: BorderRadius.circular(11),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  height: 11,
                  width: 150,
                  decoration: BoxDecoration(
                    color: tokens.surfaceSoft,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: 7),
                Container(
                  height: 9,
                  width: 100,
                  decoration: BoxDecoration(
                    color: tokens.surfaceSoft,
                    borderRadius: BorderRadius.circular(4),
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

(String, NsChipTone) _statusStyle(String status, AppStrings strings) {
  return switch (status) {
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
      NsChipTone.sky,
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

String _relativeTime(DateTime createdAt, AppStrings strings) {
  final diff = DateTime.now().difference(createdAt.toLocal());
  if (diff.inMinutes < 1) return strings.feedJustNow;
  if (diff.inMinutes < 60) return strings.feedMinutesAgo(diff.inMinutes);
  if (diff.inHours < 24) return strings.feedHoursAgo(diff.inHours);
  if (diff.inDays < 7) return strings.feedDaysAgo(diff.inDays);
  final local = createdAt.toLocal();
  return '${local.day}/${local.month}/${local.year}';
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
                          fontWeight: FontWeight.w900,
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
            NsOutlineButton(
              label: checkingForUpdate
                  ? '${strings.checkForUpdates}…'
                  : strings.checkForUpdates,
              icon: Icons.system_update_rounded,
              onPressed: checkingForUpdate ? null : onCheckForUpdates,
            ),
            const SizedBox(height: 12),
            NsOutlineButton(
              key: const Key('open-settings'),
              label: strings.settings,
              icon: Icons.tune_rounded,
              onPressed: onOpenSettings,
            ),
            const SizedBox(height: 12),
            NsOutlineButton(
              label: strings.signOut,
              icon: Icons.logout_rounded,
              tone: NsOutlineTone.danger,
              onPressed: onSignOut,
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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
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
                  Icons.location_on_rounded,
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
                fontWeight: FontWeight.w900,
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
              icon: Icons.check_rounded,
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
