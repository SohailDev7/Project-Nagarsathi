import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/wards_catalog.dart';
import '../l10n/app_strings.dart';
import '../models/citizen_avatar.dart';
import '../models/citizen_location.dart';
import '../models/civic_report.dart';
import '../models/issue_category.dart';
import '../models/user_profile.dart';
import '../services/auth_service.dart';
import '../services/location_service.dart';
import '../services/profile_service.dart';
import '../services/report_service.dart';
import '../services/session_service.dart';
import '../services/update_service.dart';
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
import 'settings_screen.dart';

/// Citizen home. A community reporting feed with the four primary
/// destinations in a bottom bar; only Home is available for now.
class HomeScreen extends StatefulWidget {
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
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _updateService = UpdateService();

  String? _name;
  String? _email;
  String? _version;
  CitizenLocation? _location;
  CitizenAvatarColor _avatarColor = CitizenAvatarColor.fallback;
  bool _avatarLoaded = false;
  bool _locating = false;
  bool _locationAsked = false;
  bool _checkingForUpdate = false;

  /// Set once the profile dialog has answered the remember-me question, so the
  /// standalone remember-me popup is not shown a second time.
  bool _rememberAnsweredInProfile = false;
  bool _rememberFromProfile = false;

  @override
  void initState() {
    super.initState();
    // Send anything filed while offline as soon as the app is back.
    unawaited(ReportService.instance.flushPending());
    _name = widget.initialName;
    _email = widget.initialEmail;
    _loadProfile();
    ProfileService.instance.loadProfile(fallbackName: widget.initialName);
    _loadVersion();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _maybeCompleteProfile();
      if (!mounted) return;

      // Citizens who did not see the profile dialog are asked about remembering
      // right away; waiting behind the ward prompt made the notification feel
      // like it arrived late.
      if (widget.showRememberMePrompt && !_rememberAnsweredInProfile) {
        await _maybePromptRememberMe();
        if (!mounted) return;
      }

      // Ask for the ward only once the profile is done, so the system location
      // prompt never appears behind a dialog.
      await _restoreLocation();
      if (!mounted || !widget.showRememberMePrompt) return;
      if (_rememberAnsweredInProfile && _rememberFromProfile) {
        await _offerAppLock();
      }
    });
  }

  /// Asks brand-new citizens (and anyone who signed in before the profile
  /// step existed) for the name, unique username and optional phone that the
  /// shortened sign-up no longer collects.
  Future<void> _maybeCompleteProfile() async {
    if (!AuthService.isConfigured) return;

    User? user;
    try {
      user = FirebaseAuth.instance.currentUser;
    } catch (_) {
      return;
    }
    if (user == null) return;

    final Map<String, dynamic>? profile;
    try {
      profile = await const AuthService().loadCitizenProfile();
    } catch (_) {
      // Network or rules failure: do not block the citizen behind a form we
      // cannot save.
      return;
    }
    if (!mounted) return;

    final name = (profile?['name'] as String?)?.trim() ?? '';
    final username = (profile?['username'] as String?)?.trim() ?? '';
    if (name.isNotEmpty && username.isNotEmpty) return;

    final result = await showProfileSetupDialog(
      context: context,
      profile: profile,
      onSignOut: _signOut,
    );
    if (!mounted || result == null || result.name.isEmpty) return;

    // First-time citizens choose "Remember me" inside this same dialog, so
    // persist it here and keep the separate popup from appearing.
    _rememberAnsweredInProfile = true;
    _rememberFromProfile = result.rememberMe;
    await const SessionService().saveRememberMe(result.rememberMe);
    if (!result.rememberMe) {
      await const SessionService().saveAppLock(false);
    }

    if (!mounted) return;
    setState(() => _name = result.name);
  }

  /// Offers to protect the remembered session with the device lock once the
  /// profile dialog (or the remember-me popup) has enabled remembering.
  Future<void> _offerAppLock() async {
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;
    await showAppLockOffer(context: context);
  }

  Future<void> _maybePromptRememberMe() async {
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    final remembered = await showRememberMeNotification(
      context: context,
      isStaff: false,
    );
    if (!mounted || remembered != true) return;

    // Remember me is now on. Offer the device-lock layer while the choice is
    // still fresh, but never insist: a user can enable it later in Settings.
    await _offerAppLock();
  }

  @override
  void dispose() {
    _updateService.dispose();
    super.dispose();
  }

  Future<void> _loadProfile({bool force = false}) async {
    if (!AuthService.isConfigured && widget.initialName == null) return;
    try {
      String? cachedName;
      String? cachedEmail;
      try {
        final prefs = await SharedPreferences.getInstance();
        cachedName = prefs.getString('cached_display_name');
        cachedEmail = prefs.getString('cached_email');
      } catch (_) {}

      final user = FirebaseAuth.instance.currentUser;
      var name =
          widget.initialName ??
          _name ??
          cachedName ??
          user?.displayName?.trim();
      var email =
          widget.initialEmail ?? _email ?? cachedEmail ?? user?.email?.trim();

      if (user != null) {
        if (name == null || name.isEmpty) {
          try {
            await user.reload();
            name = FirebaseAuth.instance.currentUser?.displayName?.trim();
          } catch (_) {}
        }

        if (name == null || name.isEmpty || email == null || email.isEmpty) {
          try {
            final doc = await FirebaseFirestore.instance
                .collection('users')
                .doc(user.uid)
                .get();
            final data = doc.data();
            final docName = data?['name'] as String?;
            if (docName != null && docName.trim().isNotEmpty) {
              name = docName.trim();
            }
            final docEmail = data?['email'] as String?;
            if (docEmail != null && docEmail.trim().isNotEmpty) {
              email = docEmail.trim();
            }
          } catch (_) {}
        }
      }

      if (user != null && (!_avatarLoaded || force)) {
        try {
          final doc = await FirebaseFirestore.instance
              .collection('users')
              .doc(user.uid)
              .get();
          final stored = CitizenAvatarColor.fromKey(doc.data()?['avatarColor']);
          if (mounted) {
            setState(() {
              _avatarColor = stored;
              _avatarLoaded = true;
            });
          }
        } catch (_) {
          // Keep the default colour when the profile cannot be read.
        }
      }

      if (!mounted) return;
      if (name != null && name.isNotEmpty) {
        setState(() {
          _name = name;
          if (email != null && email.isNotEmpty) _email = email;
        });
      }
    } catch (_) {
      // The header simply falls back to the friendly greeting.
    }
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() {
        _version = info.buildNumber.isEmpty
            ? info.version
            : '${info.version} (${info.buildNumber})';
      });
    } catch (_) {
      // Version display is cosmetic; ignore failures (e.g. in tests).
    }
  }

  Future<void> _restoreLocation() async {
    final saved = await const AuthService().loadLocation();
    if (!mounted) return;
    if (saved != null) {
      setState(() => _location = saved);
      return;
    }

    // Offline demo mode has no profile to store the ward on (and widget tests
    // have no location plugins), so leave the pill as "Set your location".
    if (!AuthService.isConfigured) return;

    // Ask once per install: after a decline or a failed read the citizen starts
    // detection from the location pill instead of being prompted every launch.
    if (_locationAsked) return;
    if (await const SessionService().loadLocationPrompted()) return;
    if (!mounted) return;
    _locationAsked = true;
    await const SessionService().saveLocationPrompted();
    if (!mounted) return;
    await _detectLocation();
  }

  Future<void> _detectLocation() async {
    if (_locating) return;
    setState(() => _locating = true);

    CitizenLocation? detected;
    try {
      detected = await widget.locationService.detect().timeout(
        const Duration(seconds: 30),
      );
    } on TimeoutException {
      if (!mounted) return;
      setState(() => _locating = false);
      _showMessage(context.l10n.locationTimeout);
      return;
    } on LocationFailure catch (error) {
      if (!mounted) return;
      setState(() => _locating = false);
      _showMessage(error.message);
      // Never leave the citizen stuck: let them pick the ward by hand.
      await _offerWardPicker();
      return;
    } catch (_) {
      // No platform plugin (widget tests) or an unexpected platform error.
      if (mounted) setState(() => _locating = false);
      return;
    }

    if (!mounted) return;
    setState(() => _locating = false);

    // The citizen dismissed the system permission prompt.
    if (detected == null) return;
    final location = detected;

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ConfirmWardDialog(location: location),
    );
    if (!mounted) return;
    if (confirmed != true) {
      _showMessage(context.l10n.wardNotConfirmed);
      await _offerWardPicker(
        initialMunicipality: location.municipality,
        fix: (latitude: location.latitude, longitude: location.longitude),
      );
      return;
    }

    await _applyLocation(location);
  }

  /// Saves a confirmed or hand-picked ward and reports the outcome.
  Future<void> _applyLocation(CitizenLocation location) async {
    setState(() => _location = location);
    final saved = await const AuthService().saveLocation(location);
    if (!mounted) return;

    final strings = context.l10n;
    if (!AuthService.isConfigured) {
      _showMessage(strings.wardSavedSession);
    } else if (saved) {
      _showMessage(strings.wardSavedProfile);
    } else {
      _showMessage(strings.wardSyncFailed);
    }
  }

  /// Manual fallback for reverse geocoders that omit the ward name, which is
  /// common on Nepali addresses. The citizen picks their ward and it is saved
  /// exactly like a detected one.
  Future<void> _offerWardPicker({
    String? initialMunicipality,
    ({double latitude, double longitude})? fix,
  }) async {
    final lastFix = fix ?? await widget.locationService.lastKnownFix();
    if (!mounted) return;
    final picked = await showWardPicker(
      context,
      initialMunicipality: initialMunicipality ?? _location?.municipality,
      fix: lastFix,
    );
    if (picked == null || !mounted) return;
    await _applyLocation(picked);
  }

  void _showMessage(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _checkForUpdates() async {
    if (_checkingForUpdate) return;
    setState(() => _checkingForUpdate = true);

    try {
      final update = await _updateService.checkForUpdate(force: true);
      if (!mounted) return;

      if (update == null) {
        _showMessage(context.l10n.upToDate);
        return;
      }

      await showUpdateDialog(
        context: context,
        update: update,
        service: _updateService,
      );
    } on UpdateException catch (error) {
      if (mounted) {
        _showMessage(context.l10n.updateCheckFailed(error.message));
      }
    } catch (error) {
      if (mounted) {
        _showMessage(context.l10n.updateCheckFailed('$error'));
      }
    } finally {
      if (mounted) setState(() => _checkingForUpdate = false);
    }
  }

  String get _firstName {
    final name = _name?.trim();
    if (name == null || name.isEmpty) return context.l10n.neighbour;
    return name.split(RegExp(r'\s+')).first;
  }

  String get _initials {
    final name = _name?.trim();
    if (name == null || name.isEmpty || name == 'NagarSathi citizen') {
      return 'NS';
    }
    final parts = name.split(RegExp(r'\s+'));
    if (parts.length == 1) return parts.first.characters.first.toUpperCase();
    return (parts.first.characters.first + parts.last.characters.first)
        .toUpperCase();
  }

  void _onNavSelected(int index) {
    switch (index) {
      case 0:
        break;
      case 1:
        _openFeed();
      case 2:
        _openMap();
      case 3:
        _openProfile();
      default:
        _comingSoon();
    }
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

  Future<void> _openFeed() async {
    HapticFeedback.selectionClick();
    await Navigator.of(context).push(
      NsPageRoute<void>(
        builder: (_) => FeedScreen(
          onOpenMap: _openMap,
          onOpenProfile: _openProfile,
        ),
      ),
    );
  }

  Future<void> _openMap() async {
    HapticFeedback.selectionClick();
    await Navigator.of(context).push(
      NsPageRoute<void>(
        builder: (_) => MapScreen(
          onOpenFeed: _openFeed,
          onOpenProfile: _openProfile,
        ),
      ),
    );
  }

  Future<void> _openProfile() async {
    HapticFeedback.selectionClick();
    await Navigator.of(context).push(
      NsPageRoute<void>(
        builder: (_) => CitizenProfileScreen(
          initialName: _name,
          onOpenAccountMenu: _showAccountSheet,
          onOpenFeed: _openFeed,
          onProfileChanged: (name) {
            if (mounted) setState(() => _name = name);
          },
        ),
      ),
    );
    if (!mounted) return;
    await _loadProfile(force: true);
  }

  Future<void> _showAccountSheet() async {
    HapticFeedback.selectionClick();
    await _loadProfile();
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
    final displayName = (liveName != null && liveName.isNotEmpty)
        ? liveName
        : (_name != null && _name!.trim().isNotEmpty)
        ? _name!.trim()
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
        initials: _initials,
        avatarColor: _avatarColor,
        profile: liveProfile,
        version: _version,
        onSignOut: () {
          Navigator.of(sheetContext).pop();
          _signOut();
        },
        checkingForUpdate: _checkingForUpdate,
        onCheckForUpdates: () {
          Navigator.of(sheetContext).pop();
          _checkForUpdates();
        },
        onOpenSettings: () {
          Navigator.of(sheetContext).pop();
          Navigator.of(context).push(
            NsPageRoute<void>(
              builder: (_) => SettingsScreen(authService: widget.authService),
            ),
          );
        },
      ),
    );
  }

  Future<void> _signOut() async {
    await widget.authService.signOut();
    await const SessionService().saveRememberMe(false);
    await const SessionService().saveAppLock(false);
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
    return ValueListenableBuilder<UserProfile?>(
      valueListenable: ProfileService.instance.notifier,
      builder: (context, profile, _) {
        final savedHomeWard = profile?.homeWard ?? _location?.ward;
        final wardLabel = savedHomeWard != null
            ? (WardsCatalog.byNumber(savedHomeWard)?.shortLabel ??
                  'Ward $savedHomeWard')
            : null;
        final locationLabel =
            _location?.label ?? wardLabel ?? strings.setYourLocation;

        return Scaffold(
          bottomNavigationBar: NsBottomNav(
            activeIndex: 0,
            onSelect: _onNavSelected,
          ),
          body: NsBackground(
            ambientGlow: true,
            child: SafeArea(
              bottom: false,
              child: NsEntrance(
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
                          _buildTopBar(profile),
                          const SizedBox(height: 26),
                          _buildGreeting(profile),
                          const SizedBox(height: 14),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: _LocationPill(
                              label: locationLabel,
                              locating: _locating,
                              onTap: _locating ? null : _detectLocation,
                            ),
                          ),
                          const SizedBox(height: 20),
                          _ReportHero(onTap: () => _openReportWizard()),
                          const SizedBox(height: 26),
                          _SectionTitle(strings.reportInOneTap),
                          const SizedBox(height: 12),
                          _CategoryRow(
                            onSelect: (category) =>
                                _openReportWizard(category: category),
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
                          _ReportList(
                            homeWard: savedHomeWard,
                            profile: profile,
                            onTapReport: _openReportDetail,
                          ),
                          const SizedBox(height: 18),
                          Center(
                            child: Text(
                              _version == null
                                  ? strings.appTagline
                                  : strings.versionText(_version!),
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
        );
      },
    );
  }

  /// Opens the guided report wizard, optionally with a category already picked
  /// from the home feed. The ward comes from the confirmed location or profile,
  /// so the report is routed without asking again.
  Future<void> _openReportWizard({ReportCategory? category}) async {
    HapticFeedback.selectionClick();
    final profile = ProfileService.instance.notifier.value;
    await Navigator.of(context).push<bool>(
      NsPageRoute<bool>(
        builder: (_) => ReportIssueScreen(
          initialCategory: category == null
              ? null
              : IssueCategory.fromReportCategory(category),
          ward: _location?.ward ?? profile?.homeWard,
          municipality: _location?.municipality,
          latitude: _location?.latitude,
          longitude: _location?.longitude,
        ),
      ),
    );
  }

  void _openReportDetail(_CommunityReport report) {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _ReportDetailSheet(report: report),
    );
  }

  Widget _buildTopBar([UserProfile? profile]) {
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
          initials: _initials,
          color: _avatarColor,
          profile: profile,
          onTap: _showAccountSheet,
        ),
      ],
    );
  }

  Widget _buildGreeting([UserProfile? profile]) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final liveName = profile?.displayName.trim();
    final firstName = (liveName != null && liveName.isNotEmpty)
        ? liveName.split(RegExp(r'\s+')).first
        : _firstName;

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
    // in both light and dark modes with zero white glare.
    const actionFill = Color(0xFF163B2B);
    final actionInk = isDark ? tokens.accentBright : const Color(0xFFA5F542);

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF6AD90E), AppColors.primary, Color(0xFF4BB800)],
        ),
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
                    color: AppColors.mint,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.campaign_rounded,
                        size: 13,
                        color: AppColors.forest,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        strings.communityReporting,
                        style: const TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w900,
                          color: AppColors.forest,
                          letterSpacing: 1.0,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 13),
                Text(
                  strings.somethingBrokenNearby,
                  style: const TextStyle(
                    fontSize: 22.5,
                    height: 1.12,
                    fontWeight: FontWeight.w900,
                    color: AppColors.forest,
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
                    color: AppColors.forest.withValues(alpha: 0.9),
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
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              minimumSize: Size.zero,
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

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.onSelect});

  final ValueChanged<ReportCategory> onSelect;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final categories = [
      (ReportCategory.pothole, strings.categoryRoads, AppColors.sun),
      (
        ReportCategory.waste,
        strings.categoryGarbage,
        AppColors.primary,
      ),
      (
        ReportCategory.streetlight,
        strings.categoryLights,
        AppColors.sky,
      ),
      (
        ReportCategory.water,
        strings.categoryWaterHero,
        AppColors.sky,
      ),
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
              tint.withValues(alpha: isDark ? 0.12 : 0.28),
              tokens.surface,
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: tint.withValues(alpha: isDark ? 0.42 : 0.6),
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
                  color: tint.withValues(alpha: isDark ? 0.30 : 0.24),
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

class _CommunityReport {
  const _CommunityReport({
    required this.id,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.status,
    required this.tone,
    required this.wardNumber,
    this.isCurrentUserAuthor = false,
  });

  final String id;
  final IconData icon;
  final String title;
  final String subtitle;
  final String status;
  final NsChipTone tone;
  final int wardNumber;
  final bool isCurrentUserAuthor;
}

class _ReportList extends StatelessWidget {
  const _ReportList({
    required this.homeWard,
    required this.profile,
    required this.onTapReport,
  });

  final int? homeWard;
  final UserProfile? profile;
  final ValueChanged<_CommunityReport> onTapReport;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final activeWard = homeWard;
    final wardInfo = WardsCatalog.byNumber(activeWard);
    final wardLandmark = wardInfo?.landmarks.split(',').first.trim();

    final allReports = <_CommunityReport>[
      _CommunityReport(
        id: 'rep_ward_${activeWard ?? 10}_1',
        icon: Icons.delete_outline_rounded,
        title: strings.reportOverflowBin,
        subtitle: activeWard == null
            ? strings.reportOverflowBinMeta
            : 'Ward $activeWard (${wardLandmark ?? 'Main Chowk'}) · 2h ago',
        status: strings.statusInProgress,
        tone: NsChipTone.sky,
        wardNumber: activeWard ?? 10,
        isCurrentUserAuthor: true,
      ),
      _CommunityReport(
        id: 'rep_ward_${activeWard ?? 11}_2',
        icon: Icons.construction_rounded,
        title: strings.reportPotholeTitle,
        subtitle: activeWard == null
            ? strings.reportPotholeMeta
            : 'Ward $activeWard · Yesterday',
        status: strings.statusReported,
        tone: NsChipTone.sun,
        wardNumber: activeWard ?? 11,
      ),
      _CommunityReport(
        id: 'rep_ward_${activeWard ?? 12}_3',
        icon: Icons.lightbulb_outline_rounded,
        title: strings.reportStreetlightTitle,
        subtitle: activeWard == null
            ? strings.reportStreetlightMeta
            : 'Ward $activeWard · 2 days ago',
        status: strings.statusResolved,
        tone: NsChipTone.green,
        wardNumber: activeWard ?? 12,
      ),
    ];

    final filtered = activeWard == null
        ? allReports
        : allReports.where((r) => r.wardNumber == activeWard).toList();

    return Column(
      children: [
        for (var index = 0; index < filtered.length; index++) ...[
          if (index > 0) const SizedBox(height: 10),
          _ReportRow(
            icon: filtered[index].icon,
            title: filtered[index].title,
            subtitle:
                filtered[index].isCurrentUserAuthor &&
                    profile != null &&
                    profile!.displayName.trim().isNotEmpty
                ? '${profile!.displayName.trim()} · ${filtered[index].subtitle}'
                : filtered[index].subtitle,
            status: filtered[index].status,
            tone: filtered[index].tone,
            onTap: () => onTapReport(filtered[index]),
          ),
        ],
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
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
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
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: tokens.surfaceSoft,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, size: 19.5, color: tokens.heading),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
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
                      subtitle,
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
              NsChip(label: status, tone: tone, compact: true),
            ],
          ),
        ),
      ),
    );
  }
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

class _ReportDetailSheet extends StatefulWidget {
  const _ReportDetailSheet({required this.report});

  final _CommunityReport report;

  @override
  State<_ReportDetailSheet> createState() => _ReportDetailSheetState();
}

class _ReportDetailSheetState extends State<_ReportDetailSheet> {
  final _commentController = TextEditingController();
  final List<({String text, bool isCurrentUser, String authorName})> _comments =
      [
        (
          text: 'Thanks for reporting this to the ward office!',
          isCurrentUser: true,
          authorName: '',
        ),
        (
          text: 'Ward crew has been notified and will inspect today.',
          isCurrentUser: false,
          authorName: 'Ward Office',
        ),
      ];

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  void _addComment() {
    final text = _commentController.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _comments.insert(0, (text: text, isCurrentUser: true, authorName: ''));
      _commentController.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final viewInsets = MediaQuery.of(context).viewInsets;

    return ValueListenableBuilder<UserProfile?>(
      valueListenable: ProfileService.instance.notifier,
      builder: (context, profile, _) {
        final myName = (profile?.displayName.trim().isNotEmpty == true)
            ? profile!.displayName.trim()
            : 'NagarSathi citizen';

        return Padding(
          padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + viewInsets.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  widget.report.isCurrentUserAuthor
                      ? NsUserAvatar(profile: profile, size: 42)
                      : CircleAvatar(
                          radius: 21,
                          backgroundColor: tokens.mint,
                          child: Icon(
                            widget.report.icon,
                            color: tokens.accentText,
                          ),
                        ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.report.title,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: tokens.heading,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.report.isCurrentUserAuthor
                              ? '$myName · ${widget.report.subtitle}'
                              : widget.report.subtitle,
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
              const SizedBox(height: 16),
              Text(
                'Public comments',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: tokens.heading,
                ),
              ),
              const SizedBox(height: 10),
              for (final comment in _comments) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    comment.isCurrentUser
                        ? NsUserAvatar(profile: profile, size: 32)
                        : CircleAvatar(
                            radius: 16,
                            backgroundColor: tokens.mint,
                            child: Icon(
                              Icons.apartment_rounded,
                              size: 16,
                              color: tokens.accentText,
                            ),
                          ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            comment.isCurrentUser ? myName : comment.authorName,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: tokens.heading,
                            ),
                          ),
                          Text(
                            comment.text,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: tokens.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _commentController,
                      decoration: const InputDecoration(
                        hintText: 'Write a public comment…',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _addComment(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    onPressed: _addComment,
                    icon: const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
