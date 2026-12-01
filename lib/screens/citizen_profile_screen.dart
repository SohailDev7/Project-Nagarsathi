import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../l10n/app_strings.dart';
import '../models/citizen_avatar.dart';
import '../models/citizen_location.dart';
import '../models/civic_report.dart';
import '../models/user_profile.dart';
import '../services/auth_service.dart';
import '../services/profile_service.dart';
import '../services/report_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_bottom_nav.dart';
import '../widgets/ns_card.dart';
import '../widgets/ns_mascot.dart';
import '../widgets/ns_outline_button.dart';
import '../widgets/ns_primary_button.dart';
import '../widgets/ns_route.dart';
import '../widgets/ns_user_avatar.dart';
import '../widgets/ns_ward_picker.dart';
import '../widgets/report_withdraw_sheet.dart';
import 'edit_profile_screen.dart';
import 'edit_report_screen.dart';
import 'feed_screen.dart';
import 'map_screen.dart';
import 'offline_reports_screen.dart';

/// The citizen's own profile: a header card with their photo, handle and civic
/// stats, one "Edit profile" action that covers photo, name, ward and
/// notification channels, then the civic activity feed.
///
/// The bottom navigation stays visible, so leaving is a tab tap rather than a
/// back arrow.
class CitizenProfileScreen extends StatefulWidget {
  const CitizenProfileScreen({
    super.key,
    this.authService = const AuthService(),
    this.initialName,
    this.onOpenAccountMenu,
    this.onOpenFeed,
    this.onProfileChanged,
  });

  final AuthService authService;

  /// Value already loaded by the home screen, shown before Firestore replies.
  final String? initialName;

  /// Opens the account actions sheet (settings, sign out, delete profile).
  final VoidCallback? onOpenAccountMenu;

  /// Opens the community feed after this screen pops.
  final VoidCallback? onOpenFeed;

  /// Called with the new display name after a successful edit.
  final ValueChanged<String>? onProfileChanged;

  @override
  State<CitizenProfileScreen> createState() => _CitizenProfileScreenState();
}

class _CitizenProfileScreenState extends State<CitizenProfileScreen> {
  bool _loading = true;
  String? _name;
  String? _username;
  String? _phone;
  DateTime? _joinedAt;
  DateTime? _usernameChangedAt;
  CitizenLocation? _location;
  CitizenAvatarColor _avatarColor = CitizenAvatarColor.fallback;
  UserProfile? _profile;
  List<SubmittedReport> _reports = const [];
  int _reportCount = 0;
  int _pendingCount = 0;
  bool _reportsLoading = true;
  String? _busyReportId;

  @override
  void initState() {
    super.initState();
    _name = widget.initialName;
    _load();
  }

  Future<void> _load() async {
    var name = widget.initialName;
    String? username;
    String? phone;
    DateTime? joinedAt;
    DateTime? usernameChangedAt;
    CitizenLocation? location;
    var avatarColor = CitizenAvatarColor.fallback;

    if (AuthService.isConfigured) {
      try {
        final user = FirebaseAuth.instance.currentUser;
        final userName = user?.displayName?.trim();
        if (name == null || name.isEmpty) name = userName;

        final profile = await widget.authService.loadCitizenProfile();
        if (profile != null) {
          final docName = (profile['name'] as String?)?.trim();
          if (docName != null && docName.isNotEmpty) name = docName;
          username = (profile['username'] as String?)?.trim();
          phone = (profile['phone'] as String?)?.trim();
          joinedAt = _readTimestamp(profile['createdAt']);
          usernameChangedAt = _readTimestamp(profile['usernameChangedAt']);
          location = CitizenLocation.tryFromMap(profile['location']);
          avatarColor = CitizenAvatarColor.fromKey(profile['avatarColor']);
        }
      } catch (_) {
        // Keep whatever the home screen already knew.
      }
    }

    if (!mounted) return;
    setState(() {
      _name = name;
      _username = username;
      _phone = phone;
      _joinedAt = joinedAt;
      _usernameChangedAt = usernameChangedAt;
      _location = location;
      _avatarColor = avatarColor;
      _loading = false;
    });

    // The citizen's own reports come from Firestore, so they are loaded after
    // the identity card is already on screen.
    unawaited(_loadReports());

    // Photo, home ward and notification channels live on the shared profile.
    // Loaded after the first paint so the screen never waits behind a spinner.
    UserProfile? profile;
    try {
      profile = await ProfileService.instance.loadProfile(fallbackName: name);
    } catch (_) {
      profile = ProfileService.instance.notifier.value;
    }
    if (!mounted || profile == null) return;

    final liveName = profile.displayName.trim();
    setState(() {
      _profile = profile;
      if (liveName.isNotEmpty) _name = liveName;
    });
  }

  Future<void> _loadReports() async {
    final service = ReportService.instance;
    final reports = await service.myReports();
    final count = await service.countMyReports();
    if (!mounted) return;
    setState(() {
      _reports = reports;
      _reportCount = count > reports.length ? count : reports.length;
      _reportsLoading = false;
    });

    // The on-device queue is read from disk, so it lands after the feed.
    final pending = await service.pendingCount();
    if (!mounted) return;
    setState(() => _pendingCount = pending);
  }

  /// Opens the edit form for a report the ward has not accepted yet.
  Future<void> _editReport(SubmittedReport report) async {
    HapticFeedback.selectionClick();
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => EditReportScreen(report: report)),
    );
    if (saved == true && mounted) {
      _showReportMessage(context.l10n.reportEditSaved);
      await _loadReports();
    }
  }

  /// Withdraws (deletes) a report after the citizen confirms.
  Future<void> _withdrawReport(SubmittedReport report) async {
    HapticFeedback.selectionClick();
    final confirmed = await showReportWithdrawSheet(context, report);
    if (confirmed != true || !mounted) return;

    setState(() => _busyReportId = report.id);
    try {
      await ReportService.instance.withdrawReport(report.id);
      if (!mounted) return;
      _showReportMessage(context.l10n.reportWithdrawn);
      await _loadReports();
    } on ReportLockedException {
      if (!mounted) return;
      _showReportMessage(context.l10n.reportLockedHint);
      await _loadReports();
    } catch (_) {
      if (mounted) _showReportMessage(context.l10n.reportWithdrawFailed);
    } finally {
      if (mounted) setState(() => _busyReportId = null);
    }
  }

  void _showReportMessage(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  static DateTime? _readTimestamp(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  String get _displayName {
    final name = _name?.trim();
    return (name == null || name.isEmpty) ? 'NagarSathi citizen' : name;
  }

  String get _handle {
    final username = _username?.trim();
    if (username == null || username.isEmpty) return '@citizen';
    return '@$username';
  }

  String get _initials {
    final parts = _displayName
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'NS';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }

  Future<void> _openEditProfile() async {
    HapticFeedback.selectionClick();
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => EditProfileScreen(
          authService: widget.authService,
          initialName: _name ?? '',
          initialUsername: _username ?? '',
          initialPhone: _phone ?? '',
          usernameChangedAt: _usernameChangedAt,
          initialAvatarColor: _avatarColor,
          initialLocation: _location,
          initialChannels:
              _profile?.notificationChannels ?? const {NotificationChannel.push},
        ),
      ),
    );
    if (saved != true || !mounted) return;

    await _load();
    if (!mounted) return;
    widget.onProfileChanged?.call(_displayName);
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(context.l10n.profileSaved)));
  }

  /// Lets the citizen correct their ward straight from the profile, instead of
  /// having to go back to the home screen first.
  Future<void> _changeWard() async {
    HapticFeedback.selectionClick();
    final picked = await showWardPicker(
      context,
      initialMunicipality:
          _location?.municipality ?? _profile?.homeMunicipality,
    );
    if (picked == null || !mounted) return;

    final saved = await widget.authService.saveLocation(picked);
    await ProfileService.instance.updatePreferences(
      homeWard: picked.ward,
      homeMunicipality: picked.municipality,
      notificationChannels:
          _profile?.notificationChannels ?? const {NotificationChannel.push},
    );
    if (!mounted) return;
    setState(() {
      _location = picked;
      _profile = ProfileService.instance.notifier.value ?? _profile;
    });

    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            !AuthService.isConfigured || saved
                ? context.l10n.wardSavedProfile
                : context.l10n.wardSyncFailed,
          ),
        ),
      );
  }

  /// Opens the native share sheet with a public link anyone can open.
  Future<void> _shareProfile() async {
    HapticFeedback.selectionClick();

    final username = _username?.trim() ?? '';
    final link = username.isEmpty ? '' : AuthService.profileLink(username);
    final ward = _location == null
        ? ''
        : ' · ${_location!.municipality} Ward ${_location!.ward}';
    final message = username.isEmpty
        ? '$_displayName · NagarSathi'
        : '$_displayName (@$username) on NagarSathi$ward\n$link';

    try {
      await SharePlus.instance.share(
        ShareParams(text: message, subject: 'NagarSathi profile'),
      );
    } catch (_) {
      // No share sheet (or a test harness): copying still works.
      await Clipboard.setData(ClipboardData(text: message));
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(context.l10n.profileLinkCopied)));
    }
  }

  Future<void> _openFeed() async {
    HapticFeedback.selectionClick();
    if (widget.onOpenFeed != null) {
      final openFeed = widget.onOpenFeed!;
      Navigator.of(context).pop();
      openFeed();
      return;
    }
    await Navigator.of(
      context,
    ).pushReplacement(NsPageRoute<void>(builder: (_) => const FeedScreen()));
  }

  Future<void> _openMap() async {
    HapticFeedback.selectionClick();
    await Navigator.of(context).push(
      NsPageRoute<void>(
        builder: (_) => MapScreen(onOpenFeed: _openFeed),
      ),
    );
  }

  /// Shows what is still unsent on this phone, then refreshes the count.
  Future<void> _openOfflineReports() async {
    HapticFeedback.selectionClick();
    await Navigator.of(
      context,
    ).push(NsPageRoute<void>(builder: (_) => const OfflineReportsScreen()));
    if (!mounted) return;
    unawaited(_loadReports());
  }

  void _onNavSelected(int index) {
    switch (index) {
      case 0:
        Navigator.of(context).popUntil((route) => route.isFirst);
      case 1:
        _openFeed();
      case 2:
        _openMap();
      case 3:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;

    return Scaffold(
      bottomNavigationBar: NsBottomNav(
        activeIndex: 3,
        onSelect: _onNavSelected,
      ),
      body: NsBackground(
        ambientGlow: true,
        child: SafeArea(
          bottom: false,
          child: ValueListenableBuilder<UserProfile?>(
            valueListenable: ProfileService.instance.notifier,
            builder: (context, live, _) {
              return SingleChildScrollView(
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 430),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _ProfileBar(
                          title: _handle,
                          onMenu: widget.onOpenAccountMenu,
                        ),
                        const SizedBox(height: 18),
                        _buildIdentityCard(live, strings),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: NsPrimaryButton(
                                key: const Key('profile-edit'),
                                label: strings.editProfile,
                                icon: Icons.edit_rounded,
                                height: 46,
                                onPressed: _openEditProfile,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: NsOutlineButton(
                                key: const Key('profile-share'),
                                label: strings.shareProfile,
                                icon: Icons.ios_share_rounded,
                                height: 46,
                                onPressed: _shareProfile,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        _buildPreferencesCard(live),
                        const SizedBox(height: 24),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                strings.profileActivity,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -0.4,
                                  color: NsColors.of(context).heading,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.grid_view_rounded,
                              size: 19,
                              color: NsColors.of(context).muted,
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (_pendingCount > 0) ...[
                          _PendingReportsTile(
                            count: _pendingCount,
                            onTap: _openOfflineReports,
                          ),
                          const SizedBox(height: 10),
                        ],
                        if (_reports.isEmpty)
                          _ActivityEmptyState(
                            loading: _reportsLoading || _loading,
                          )
                        else
                          for (final report in _reports) ...[
                            _ReportActivityCard(
                              report: report,
                              busy: _busyReportId == report.id,
                              onEdit: () => _editReport(report),
                              onWithdraw: () => _withdrawReport(report),
                            ),
                            const SizedBox(height: 10),
                          ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildIdentityCard(UserProfile? live, AppStrings strings) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final name = live?.displayName.trim().isNotEmpty == true
        ? live!.displayName.trim()
        : _displayName;
    final ward = _location?.ward ?? live?.homeWard;
    final municipality =
        _location?.municipality ??
        live?.homeMunicipality ??
        'Kathmandu Metropolitan City';
    final wardLabel = ward == null
        ? strings.setYourLocation
        : '$municipality · Ward $ward';

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [tokens.surfaceSoft, tokens.surface],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: tokens.border, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.05),
            offset: const Offset(0, 8),
            blurRadius: 20,
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            top: -46,
            right: -34,
            width: 140,
            height: 140,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: tokens.mint.withValues(alpha: isDark ? 0.55 : 0.8),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    _AvatarButton(
                      profile: live,
                      color: _avatarColor,
                      initials: _initials,
                      onTap: _openEditProfile,
                    ),
                    const SizedBox(width: 15),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 19,
                              height: 1.15,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.5,
                              color: tokens.heading,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _handle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: tokens.muted,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Material(
                            color: Colors.transparent,
                            child: InkWell(
                              key: const Key('profile-ward'),
                              onTap: _changeWard,
                              borderRadius: BorderRadius.circular(999),
                              child: Container(
                                padding: const EdgeInsets.fromLTRB(8, 5, 9, 5),
                                decoration: BoxDecoration(
                                  color: tokens.mint,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: tokens.accentText.withValues(
                                      alpha: 0.25,
                                    ),
                                    width: 1.1,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.place_rounded,
                                      size: 13,
                                      color: tokens.accentText,
                                    ),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        wardLabel,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w800,
                                          color: tokens.heading,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(
                                      Icons.edit_location_alt_outlined,
                                      size: 12,
                                      color: tokens.muted,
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
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
                  decoration: BoxDecoration(
                    color: tokens.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: tokens.border.withValues(alpha: 0.8),
                      width: 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      _StatTile(
                        value: '$_reportCount',
                        label: strings.profileReports,
                      ),
                      _StatDivider(),
                      _StatTile(
                        value: ward == null ? '—' : '$ward',
                        label: strings.profileWard,
                      ),
                      _StatDivider(),
                      _StatTile(
                        value: _joinedAt == null ? '—' : '${_joinedAt!.year}',
                        label: strings.profileSince,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreferencesCard(UserProfile? live) {
    final tokens = NsColors.of(context);
    final ward = _location?.ward ?? live?.homeWard;
    final municipality =
        _location?.municipality ??
        live?.homeMunicipality ??
        'Kathmandu Metropolitan City';
    final channels = live?.notificationChannels ?? const <NotificationChannel>{};

    return NsCard(
      key: const Key('profile-preferences'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Your preferences',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.3,
                    color: tokens.heading,
                  ),
                ),
              ),
              TextButton(
                key: const Key('profile-preferences-edit'),
                onPressed: _openEditProfile,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  'Manage',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    color: tokens.accentText,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _PreferenceTile(
            icon: Icons.location_on_rounded,
            title: 'Home ward',
            value: ward == null
                ? 'Not set yet'
                : '$municipality · Ward $ward',
            onTap: _changeWard,
          ),
          Divider(height: 1, color: tokens.hairline),
          _PreferenceTile(
            icon: Icons.notifications_active_rounded,
            title: 'Notifications',
            value: channels.isEmpty
                ? 'None selected'
                : channels.map((channel) => channel.label).join(' · '),
            onTap: _openEditProfile,
          ),
        ],
      ),
    );
  }
}

class _AvatarButton extends StatelessWidget {
  const _AvatarButton({
    required this.profile,
    required this.color,
    required this.initials,
    required this.onTap,
  });

  final UserProfile? profile;
  final CitizenAvatarColor color;
  final String initials;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return SizedBox(
      width: 92,
      height: 92,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              customBorder: const CircleBorder(),
              child: NsUserAvatar(
                profile: profile,
                color: color,
                initials: initials,
                size: 88,
              ),
            ),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: const Key('profile-avatar-edit'),
                onTap: onTap,
                customBorder: const CircleBorder(),
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: tokens.surface,
                    shape: BoxShape.circle,
                    border: Border.all(color: tokens.border, width: 1.3),
                  ),
                  child: Icon(
                    Icons.photo_camera_rounded,
                    size: 14,
                    color: tokens.accentText,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 30,
      color: NsColors.of(context).hairline,
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.4,
              color: tokens.heading,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: tokens.muted,
            ),
          ),
        ],
      ),
    );
  }
}

class _PreferenceTile extends StatelessWidget {
  const _PreferenceTile({
    required this.icon,
    required this.title,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: tokens.mint,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 16, color: tokens.accentText),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: tokens.heading,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: tokens.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileBar extends StatelessWidget {
  const _ProfileBar({required this.title, this.onMenu});

  final String title;
  final VoidCallback? onMenu;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return SizedBox(
      height: 40,
      child: Row(
        children: [
          const SizedBox(width: 40),
          Expanded(
            child: Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.3,
                color: tokens.heading,
              ),
            ),
          ),
          if (onMenu == null)
            const SizedBox(width: 40)
          else
            _CircleButton(
              key: const Key('profile-menu'),
              icon: Icons.more_horiz_rounded,
              onTap: onMenu!,
            ),
        ],
      ),
    );
  }
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({super.key, required this.icon, required this.onTap});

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
          decoration: BoxDecoration(
            color: tokens.surface,
            shape: BoxShape.circle,
            border: Border.all(color: tokens.border, width: 1.4),
          ),
          child: Icon(icon, size: 20, color: tokens.heading),
        ),
      ),
    );
  }
}

/// Leads from the activity feed to the reports still waiting on this phone.
class _PendingReportsTile extends StatelessWidget {
  const _PendingReportsTile({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;

    return GestureDetector(
      key: const Key('profile-offline-reports'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        decoration: BoxDecoration(
          color: tokens.mint,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: tokens.border, width: 1.2),
        ),
        child: Row(
          children: [
            Icon(Icons.cloud_off_rounded, size: 20, color: tokens.accentText),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.offlineReportsTitle,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w900,
                      color: tokens.heading,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    strings.offlineReportsWaiting(count),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.muted,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 20, color: tokens.muted),
          ],
        ),
      ),
    );
  }
}

/// One report the citizen filed: photo, category, live status and where it
/// is. While the ward has not accepted it the card also offers Edit and
/// Withdraw; afterwards it is read-only.
class _ReportActivityCard extends StatelessWidget {
  const _ReportActivityCard({
    required this.report,
    required this.busy,
    required this.onEdit,
    required this.onWithdraw,
  });

  final SubmittedReport report;
  final bool busy;
  final VoidCallback onEdit;
  final VoidCallback onWithdraw;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final photo = report.thumbnailUrl ?? report.photoUrl;
    final place = report.locationLabel ?? report.coordinates;
    final created = report.createdAt.toLocal();
    final (statusLabel, statusTone) = _statusStyle(strings);
    final reason = report.cancellationReason?.trim();

    return Container(
      key: Key('profile-report-${report.id}'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.border, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.05),
            offset: const Offset(0, 5),
            blurRadius: 14,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 66,
                  height: 66,
                  child: photo == null || photo.isEmpty
                      ? Container(
                          color: tokens.surfaceSoft,
                          child: Icon(
                            report.category.icon,
                            size: 24,
                            color: tokens.heading,
                          ),
                        )
                      : Image.network(
                          photo,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(
                            color: tokens.surfaceSoft,
                            child: Icon(
                              report.category.icon,
                              size: 24,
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
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            report.category.label(strings),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w900,
                              color: tokens.heading,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        NsChip(
                          label: statusLabel,
                          tone: statusTone,
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      report.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        color: tokens.ink,
                      ),
                    ),
                    if (place.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.place_outlined,
                            size: 11,
                            color: tokens.accentText,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              place,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: tokens.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 3),
                    Text(
                      '${created.day}/${created.month}/${created.year}',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.muted,
                      ),
                    ),
                    if (report.wasEdited && report.updatedAt != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        strings.reportEditedNote(_formatDate(report.updatedAt!)),
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: tokens.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (report.canEditOrWithdraw) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: NsOutlineButton(
                    key: Key('report-edit-${report.id}'),
                    label: strings.reportEdit,
                    icon: Icons.edit_outlined,
                    height: 40,
                    onPressed: busy ? null : onEdit,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: NsOutlineButton(
                    key: Key('report-withdraw-${report.id}'),
                    label: strings.reportWithdraw,
                    icon: Icons.delete_outline_rounded,
                    height: 40,
                    tone: NsOutlineTone.danger,
                    onPressed: busy ? null : onWithdraw,
                  ),
                ),
              ],
            ),
          ] else if (report.isCancelled) ...[
            if (reason != null && reason.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '\u201c$reason\u201d',
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.35,
                  fontStyle: FontStyle.italic,
                  fontWeight: FontWeight.w600,
                  color: tokens.muted,
                ),
              ),
            ],
          ] else if (!report.isPending) ...[
            const SizedBox(height: 8),
            Text(
              strings.reportLockedHint,
              style: TextStyle(
                fontSize: 11,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _formatDate(DateTime date) {
    final local = date.toLocal();
    return '${local.day}/${local.month}/${local.year}';
  }

  (String, NsChipTone) _statusStyle(AppStrings strings) {
    return switch (report.status) {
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
        NsChipTone.sun,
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
}

class _ActivityEmptyState extends StatelessWidget {
  const _ActivityEmptyState({required this.loading});

  final bool loading;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.border, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.05),
            offset: const Offset(0, 6),
            blurRadius: 16,
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              color: tokens.mint,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: loading
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    )
                  : const NsMascot(
                      size: 50,
                      mood: NsMascotMood.curious,
                      look: Offset(0, 0.2),
                    ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.profileActivityEmptyTitle,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: tokens.heading,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  strings.profileActivityEmptyBody,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                    color: tokens.muted,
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
