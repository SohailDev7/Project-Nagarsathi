import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/wards_catalog.dart';
import '../features/home/view_models/home_view_model.dart';
import '../l10n/app_strings.dart';
import '../models/citizen_avatar.dart';
import '../models/citizen_location.dart';
import '../models/civic_report.dart';
import '../models/issue_category.dart';
import '../models/user_profile.dart';
import '../services/auth_service.dart';
import '../services/location_service.dart';
import '../services/profile_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ns_app_lock_prompt.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_bottom_nav.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_entrance.dart';
import '../widgets/ns_logo.dart';
import '../widgets/ns_mascot.dart';
import '../widgets/ns_outline_button.dart';
import '../widgets/ns_pressable.dart';
import '../widgets/ns_profile_setup_dialog.dart';
import '../widgets/ns_primary_button.dart';
import '../widgets/ns_remember_me_notification.dart';
import '../widgets/ns_rotating_line.dart';
import '../widgets/ns_route.dart';
import '../widgets/ns_user_avatar.dart';
import '../widgets/ns_ward_picker.dart';
import '../widgets/update_dialog.dart';
import 'citizen_profile_screen.dart';
import 'feed_screen.dart';
import 'login_screen.dart';
import 'map_screen.dart';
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

class _HomeViewState extends State<_HomeView> {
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
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final vm = context.read<HomeViewModel>();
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
                  ambientGlow: true,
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
                          padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 430),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _buildTopBar(vm, profile),
                                  const SizedBox(height: 26),
                                  _buildGreeting(vm, profile),
                                  const SizedBox(height: 14),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: _LocationPill(
                                      label: locationLabel,
                                      locating: vm.locating,
                                      onTap: vm.locating
                                          ? null
                                          : () => _detectLocation(vm),
                                    ),
                                  ),
                                  const SizedBox(height: 20),
                                  _ReportHero(
                                    onTap: () => _openReportWizard(vm),
                                  ),
                                  const SizedBox(height: 26),
                                  _SectionTitle(strings.reportInOneTap),
                                  const SizedBox(height: 12),
                                  _CategoryRow(
                                    onSelect: (category) => _openReportWizard(
                                      vm,
                                      category: category,
                                    ),
                                  ),
                                  const SizedBox(height: 26),
                                  _SectionTitle(
                                    savedHomeWard == null
                                        ? strings.aroundYou
                                        : '${strings.aroundYou} · Ward $savedHomeWard',
                                    action: strings.seeAll,
                                    onAction: _openFeed,
                                  ),
                                  const SizedBox(height: 12),
                                  _WardReports(
                                    reports: wardReports.take(4).toList(),
                                    loading: vm.reportsLoading,
                                    hasWard: savedHomeWard != null,
                                    onTapReport: (_) => _openFeed(),
                                    onTapTimeline: _openReportTimeline,
                                    viewerUid: _currentUid(),
                                    onReport: () => _openReportWizard(vm),
                                  ),
                                  const SizedBox(height: 18),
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
    await Navigator.of(context).push<bool>(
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
  }

  Widget _buildTopBar(HomeViewModel vm, [UserProfile? profile]) {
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
              fontWeight: FontWeight.w900,
              color: tokens.heading,
              letterSpacing: -0.5,
            ),
          ),
        ),
        const SizedBox(width: 8),
        _RoundIconButton(
          icon: Icons.notifications_none_rounded,
          onTap: _comingSoon,
        ),
        const SizedBox(width: 8),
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

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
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
                  fontSize: 26,
                  height: 1.1,
                  fontWeight: FontWeight.w900,
                  color: tokens.heading,
                  letterSpacing: -0.9,
                ),
              ),
              const SizedBox(height: 5),
              NsRotatingLine(
                lines: strings.homeTips,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: tokens.muted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: Theme.of(context).brightness == Brightness.dark
                ? tokens.mint
                : const Color(0xFF1E7B4B),
            shape: BoxShape.circle,
            border: Border.all(
              color: Theme.of(context).brightness == Brightness.dark
                  ? AppColors.primary.withValues(alpha: 0.35)
                  : AppColors.primaryLight.withValues(alpha: 0.55),
              width: 1.5,
            ),
          ),
          child: const NsMascot(
            size: 52,
            mood: NsMascotMood.excited,
            look: Offset(0, 0.4),
          ),
        ),
      ],
    );
  }
}

class _LocationPill extends StatelessWidget {
  const _LocationPill({
    required this.label,
    required this.locating,
    required this.onTap,
  });

  final String label;
  final bool locating;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.fromLTRB(7, 6, 10, 6),
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: tokens.border.withValues(alpha: 0.85),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.05),
                offset: const Offset(0, 4),
                blurRadius: 12,
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: tokens.mint,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  locating
                      ? Icons.my_location_rounded
                      : Icons.location_on_rounded,
                  size: 13.5,
                  color: tokens.accentText,
                ),
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  locating ? context.l10n.findingYourWard : label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: tokens.heading,
                  ),
                ),
              ),
              const SizedBox(width: 3),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 17,
                color: tokens.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReportHero extends StatelessWidget {
  const _ReportHero({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Deep forest action plate pops crisply over the vibrant lime hero card
    // in light mode; dark mode swaps to a low-glare moss plate with soft ink.
    final actionFill = isDark ? tokens.background : const Color(0xFF163B2B);
    final actionInk = isDark ? tokens.accentBright : const Color(0xFFA5F542);
    final heroGradient = isDark
        ? const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF223F26), Color(0xFF2C4C2E), Color(0xFF1B3620)],
          )
        : const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF6AD90E), AppColors.primary, Color(0xFF4BB800)],
          );
    final heroHeading = isDark ? tokens.heading : AppColors.forest;
    final heroBody = isDark
        ? tokens.ink.withValues(alpha: 0.9)
        : AppColors.forest.withValues(alpha: 0.9);
    final badgeFill = isDark ? tokens.surface : AppColors.mint;
    final badgeInk = isDark ? tokens.accentText : AppColors.forest;

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: heroGradient,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(
          color: isDark
              ? AppColors.primaryLight.withValues(alpha: 0.35)
              : AppColors.primaryDark.withValues(alpha: 0.35),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: isDark
                ? Colors.black.withValues(alpha: 0.42)
                : AppColors.primary.withValues(alpha: 0.28),
            offset: const Offset(0, 10),
            blurRadius: 22,
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            top: -36,
            right: -36,
            width: 140,
            height: 140,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      Colors.white.withValues(alpha: 0.24),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: badgeFill,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.campaign_rounded, size: 13, color: badgeInk),
                      const SizedBox(width: 5),
                      Text(
                        strings.communityReporting,
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w900,
                          color: badgeInk,
                          letterSpacing: 1.0,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 13),
                Text(
                  strings.somethingBrokenNearby,
                  style: TextStyle(
                    fontSize: 22.5,
                    height: 1.12,
                    fontWeight: FontWeight.w900,
                    color: heroHeading,
                    letterSpacing: -0.7,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  strings.reportHeroPrompt,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    fontWeight: FontWeight.w700,
                    color: heroBody,
                  ),
                ),
                const SizedBox(height: 16),
                NsPressable(
                  onTap: onTap,
                  color: actionFill,
                  borderColor: isDark
                      ? tokens.border
                      : Colors.white.withValues(alpha: 0.6),
                  shadowColor: isDark
                      ? Colors.black.withValues(alpha: 0.45)
                      : AppColors.forest.withValues(alpha: 0.16),
                  radius: 15,
                  depth: 0,
                  child: SizedBox(
                    height: 46,
                    child: Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.add_a_photo_rounded,
                            size: 17,
                            color: actionInk,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            strings.reportNow,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w900,
                              color: actionInk,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            Icons.arrow_forward_rounded,
                            size: 17,
                            color: actionInk,
                          ),
                        ],
                      ),
                    ),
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
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 13),
          decoration: BoxDecoration(
            color: Color.alphaBlend(
              tint.withValues(alpha: isDark ? 0.09 : 0.28),
              tokens.surface,
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: tint.withValues(alpha: isDark ? 0.32 : 0.6),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.045),
                offset: const Offset(0, 5),
                blurRadius: 12,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.24),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  size: 19.5,
                  color: isDark ? tokens.heading : AppColors.forest,
                ),
              ),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                    color: tokens.ink,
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
              fontSize: 17,
              fontWeight: FontWeight.w900,
              color: tokens.heading,
              letterSpacing: -0.4,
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
                fontSize: 12,
                fontWeight: FontWeight.w900,
                color: tokens.accentText,
              ),
            ),
          ),
      ],
    );
  }
}

class _WardReports extends StatelessWidget {
  const _WardReports({
    required this.reports,
    required this.loading,
    required this.hasWard,
    required this.onTapReport,
    required this.onTapTimeline,
    required this.viewerUid,
    required this.onReport,
  });

  final List<SubmittedReport> reports;
  final bool loading;
  final bool hasWard;
  final ValueChanged<SubmittedReport> onTapReport;
  final ValueChanged<SubmittedReport> onTapTimeline;
  final String? viewerUid;
  final VoidCallback onReport;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);

    if (loading) {
      return Column(
        children: [
          for (var index = 0; index < 3; index++) ...[
            if (index > 0) const SizedBox(height: 10),
            Container(
              height: 68,
              decoration: BoxDecoration(
                color: tokens.surfaceSoft,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: tokens.border.withValues(alpha: 0.7)),
              ),
            ),
          ],
        ],
      );
    }

    if (reports.isEmpty) {
      return Container(
        padding: const EdgeInsets.fromLTRB(18, 22, 18, 14),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: tokens.border.withValues(alpha: 0.85),
            width: 1.2,
          ),
        ),
        child: Column(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: tokens.surfaceSoft,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(Icons.inbox_rounded, size: 22, color: tokens.muted),
            ),
            const SizedBox(height: 10),
            Text(
              strings.noReportsYet,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.4,
                fontWeight: FontWeight.w700,
                color: tokens.muted,
              ),
            ),
            if (hasWard) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: onReport,
                icon: const Icon(Icons.add_a_photo_rounded, size: 16),
                label: Text(strings.reportNow),
              ),
            ],
          ],
        ),
      );
    }

    return Column(
      children: [
        for (var index = 0; index < reports.length; index++) ...[
          if (index > 0) const SizedBox(height: 10),
          _WardReportCard(
            report: reports[index],
            onTap: () => onTapReport(reports[index]),
            onOpenTimeline:
                viewerUid != null && viewerUid == reports[index].reporterId
                ? () => onTapTimeline(reports[index])
                : null,
          ),
        ],
      ],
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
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

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: tokens.border.withValues(alpha: 0.85),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.045),
                offset: const Offset(0, 5),
                blurRadius: 14,
              ),
            ],
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: SizedBox(
                  width: 46,
                  height: 46,
                  child: thumbnail == null || thumbnail.isEmpty
                      ? Container(
                          color: tokens.surfaceSoft,
                          child: Icon(
                            report.category.icon,
                            size: 21,
                            color: tokens.heading,
                          ),
                        )
                      : Image.network(
                          thumbnail,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(
                            color: tokens.surfaceSoft,
                            child: Icon(
                              report.category.icon,
                              size: 21,
                              color: tokens.heading,
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 11),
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
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: tokens.ink,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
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
                ),
            ],
          ),
        ),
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

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({required this.icon, required this.onTap});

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
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: tokens.surface,
            shape: BoxShape.circle,
            border: Border.all(color: tokens.border, width: 1.5),
          ),
          child: Icon(icon, size: 19, color: tokens.heading),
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
