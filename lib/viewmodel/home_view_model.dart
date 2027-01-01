import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../model/app_update.dart';
import '../model/citizen_avatar.dart';
import '../model/citizen_location.dart';
import '../model/civic_report.dart';
import '../repo/auth_service.dart';
import '../repo/location_service.dart';
import '../repo/profile_service.dart';
import '../repo/report_service.dart';
import '../repo/session_service.dart';
import '../repo/update_service.dart';

/// Outcome of a location detection attempt.
sealed class LocationDetectStatus {
  const LocationDetectStatus();
}

class LocationDetected extends LocationDetectStatus {
  const LocationDetected(this.location);
  final CitizenLocation location;
}

/// The citizen dismissed the system permission prompt.
class LocationDetectDenied extends LocationDetectStatus {
  const LocationDetectDenied();
}

class LocationDetectTimedOut extends LocationDetectStatus {
  const LocationDetectTimedOut();
}

class LocationDetectFailed extends LocationDetectStatus {
  const LocationDetectFailed(this.message);
  final String message;
}

/// No platform plugin (widget tests) or another unexpected platform error.
class LocationDetectUnavailable extends LocationDetectStatus {
  const LocationDetectUnavailable();
}

/// How a chosen ward was persisted.
enum LocationSaveStatus { sessionOnly, saved, syncFailed }

/// Outcome of a manual update check.
sealed class UpdateCheckResult {
  const UpdateCheckResult();
}

class UpdateUpToDate extends UpdateCheckResult {
  const UpdateUpToDate();
}

class UpdateAvailable extends UpdateCheckResult {
  const UpdateAvailable(this.update);
  final AppUpdate update;
}

class UpdateCheckFailed extends UpdateCheckResult {
  const UpdateCheckFailed(this.message);
  final String message;
}

/// A profile that still needs the name/username setup step.
class ProfileSetupRequest {
  const ProfileSetupRequest(this.profile);
  final Map<String, dynamic>? profile;
}

/// Owns the citizen home state: identity, ward, version and update status.
/// Dialogs, navigation and snackbars stay in the view.
class HomeViewModel extends ChangeNotifier {
  HomeViewModel({
    this.locationService = const LocationService(),
    this.authService = const AuthService(),
    this.initialName,
    this.initialEmail,
  });

  final LocationService locationService;
  final AuthService authService;
  final String? initialName;
  final String? initialEmail;

  final UpdateService updateService = UpdateService();

  String? _name;
  String? _email;
  String? _version;
  CitizenLocation? _location;
  CitizenAvatarColor _avatarColor = CitizenAvatarColor.fallback;
  bool _avatarLoaded = false;
  bool _locating = false;
  bool _locationAsked = false;
  bool _checkingForUpdate = false;
  bool _rememberAnsweredInProfile = false;
  bool _rememberFromProfile = false;
  bool _reportsLoading = true;
  List<SubmittedReport> _reports = const [];
  List<SubmittedReport> _myReports = const [];
  bool _myReportsLoading = true;
  bool _disposed = false;

  String? get name => _name;
  String? get email => _email;
  String? get version => _version;
  CitizenLocation? get location => _location;
  CitizenAvatarColor get avatarColor => _avatarColor;
  bool get locating => _locating;
  bool get checkingForUpdate => _checkingForUpdate;
  bool get rememberAnsweredInProfile => _rememberAnsweredInProfile;
  bool get rememberFromProfile => _rememberFromProfile;
  bool get reportsLoading => _reportsLoading;

  /// The signed-in citizen's own reports, newest first. Empty while the first
  /// read runs or when the citizen has filed nothing yet.
  List<SubmittedReport> get myReports => _myReports;
  bool get myReportsLoading => _myReportsLoading;

  /// The newest report the citizen filed, or null when there is none.
  SubmittedReport? get latestMyReport =>
      _myReports.isEmpty ? null : _myReports.first;

  /// The real community reports shown on the home page. Empty while the first
  /// page is loading or when the ward has no reports yet.
  List<SubmittedReport> reportsForWard(int? ward) {
    if (ward == null) return _reports;
    return [
      for (final report in _reports)
        if (report.ward == ward) report,
    ];
  }

  /// Whether the ward prompt may run (an account exists to store it on).
  bool get locationPromptEligible => AuthService.isConfigured;

  /// Kicks off background work that does not need a dialog.
  void start() {
    // Send anything filed while offline as soon as the app is back.
    unawaitedReportFlush();
    loadProfile();
    loadVersion();
    loadReports();
    loadMyReports();
  }

  /// Pull-to-refresh: force the profile read and reload both report lists.
  Future<void> refresh() async {
    await Future.wait([
      loadProfile(force: true),
      loadReports(),
      loadMyReports(),
    ]);
  }

  /// Loads the citizen's own reports behind the home "My reports" card.
  /// Best effort: a refused or offline read keeps the previous list.
  Future<void> loadMyReports() async {
    try {
      final reports = await ReportService.instance.myReports(limit: 5);
      if (_disposed) return;
      _myReports = reports;
    } catch (_) {
      // Keep the previous list; the card falls back to "no reports yet".
    }
    if (_disposed) return;
    _myReportsLoading = false;
    _notify();
  }

  /// Loads the community reports behind the "Around you" list. Firestore's
  /// offline cache answers instantly when it has a recent copy.
  Future<void> loadReports() async {
    _reportsLoading = true;
    _notify();
    try {
      final reports = await ReportService.instance.allReports(limit: 12);
      if (_disposed) return;
      _reports = reports;
    } catch (_) {
      // Keep the previous list; an empty page is shown as "no reports yet".
    }
    if (_disposed) return;
    _reportsLoading = false;
    _notify();
  }

  void unawaitedReportFlush() {
    // Fire and forget: pending offline reports are not awaited by the view.
    ReportService.instance.flushPending();
  }

  Future<void> loadProfile({bool force = false}) async {
    if (!AuthService.isConfigured && initialName == null) return;
    try {
      String? cachedName;
      String? cachedEmail;
      String? cachedAvatarColor;
      int? fetchedAt;
      SharedPreferences? prefs;
      try {
        prefs = await SharedPreferences.getInstance();
        cachedName = prefs.getString('cached_display_name');
        cachedEmail = prefs.getString('cached_email');
        final cachedProfileUid = prefs.getString('cached_profile_uid');
        final liveUser = FirebaseAuth.instance.currentUser;
        if (liveUser != null) {
          final sameUser = cachedProfileUid != null
              ? cachedProfileUid == liveUser.uid
              : cachedEmail == null ||
                    cachedEmail.trim().toLowerCase() ==
                        (liveUser.email ?? '').trim().toLowerCase();
          if (!sameUser) {
            cachedName = null;
            cachedEmail = null;
          }
        }
      } catch (_) {}

      final user = FirebaseAuth.instance.currentUser;

      // Reuse the profile read for a few minutes. Without this, every tab
      // revisit ran the same Firestore `get()` again.
      if (user != null) {
        cachedAvatarColor = prefs?.getString('cached_avatar_color_${user.uid}');
        fetchedAt = prefs?.getInt('cached_home_profile_at_${user.uid}');
        if (!_avatarLoaded && cachedAvatarColor != null) {
          _avatarColor = CitizenAvatarColor.fromKey(cachedAvatarColor);
          _avatarLoaded = true;
        }
      }
      final cacheAge = fetchedAt == null
          ? null
          : DateTime.now().millisecondsSinceEpoch - fetchedAt;
      final cacheFresh =
          !force &&
          cacheAge != null &&
          cacheAge >= 0 &&
          cacheAge < ProfileService.profileTtl.inMilliseconds;
      var name =
          initialName ?? _name ?? cachedName ?? user?.displayName?.trim();
      var email = initialEmail ?? _email ?? cachedEmail ?? user?.email?.trim();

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

      if (user != null && !cacheFresh && (!_avatarLoaded || force)) {
        try {
          final doc = await FirebaseFirestore.instance
              .collection('users')
              .doc(user.uid)
              .get();
          final data = doc.data();
          final stored = CitizenAvatarColor.fromKey(data?['avatarColor']);
          _avatarColor = stored;
          _avatarLoaded = true;
          await prefs?.setString('cached_avatar_color_${user.uid}', stored.key);
          await prefs?.setInt(
            'cached_home_profile_at_${user.uid}',
            DateTime.now().millisecondsSinceEpoch,
          );
          _notify();
        } catch (_) {
          // Keep the default colour when the profile cannot be read.
        }
      }

      if (_disposed) return;
      if (name != null && name.isNotEmpty) {
        _name = name;
        if (email != null && email.isNotEmpty) _email = email;
        _notify();
      }
    } catch (_) {
      // The header simply falls back to the friendly greeting.
    }
  }

  Future<void> loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (_disposed) return;
      _version = info.buildNumber.isEmpty
          ? info.version
          : '${info.version} (${info.buildNumber})';
      _notify();
    } catch (_) {
      // Version display is cosmetic; ignore failures (e.g. in tests).
    }
  }

  /// Returns the saved ward, or null when there is none yet.
  Future<CitizenLocation?> restoreSavedLocation() async {
    final saved = await const AuthService().loadLocation();
    if (_disposed) return null;
    if (saved != null) {
      _location = saved;
      _notify();
      return saved;
    }
    return null;
  }

  /// True once the launch-time ward prompt has been answered on this device.
  Future<bool> wasLocationPrompted() async {
    if (_locationAsked) return true;
    return const SessionService().loadLocationPrompted();
  }

  Future<void> markLocationPrompted() async {
    if (_locationAsked) return;
    _locationAsked = true;
    await const SessionService().saveLocationPrompted();
  }

  Future<({double latitude, double longitude})?> lastKnownFix() async {
    return locationService.lastKnownFix();
  }

  Future<LocationDetectStatus> detectLocation() async {
    if (_locating) return const LocationDetectUnavailable();
    _locating = true;
    _notify();

    CitizenLocation? detected;
    try {
      detected = await locationService.detect().timeout(
        const Duration(seconds: 30),
      );
    } on TimeoutException {
      _locating = false;
      _notify();
      return const LocationDetectTimedOut();
    } on LocationFailure catch (error) {
      _locating = false;
      _notify();
      return LocationDetectFailed(error.message);
    } catch (_) {
      _locating = false;
      _notify();
      return const LocationDetectUnavailable();
    }

    _locating = false;
    _notify();

    if (detected == null) return const LocationDetectDenied();
    return LocationDetected(detected);
  }

  /// Saves a confirmed or hand-picked ward and reports how it went.
  Future<LocationSaveStatus> applyLocation(CitizenLocation location) async {
    _location = location;
    _notify();
    final saved = await const AuthService().saveLocation(location);
    if (!AuthService.isConfigured) return LocationSaveStatus.sessionOnly;
    return saved ? LocationSaveStatus.saved : LocationSaveStatus.syncFailed;
  }

  /// Reads the profile and reports whether the setup step is still needed.
  Future<ProfileSetupRequest?> loadProfileSetupRequest() async {
    if (!AuthService.isConfigured) return null;

    User? user;
    try {
      user = FirebaseAuth.instance.currentUser;
    } catch (_) {
      return null;
    }
    if (user == null) return null;

    final Map<String, dynamic>? profile;
    try {
      profile = await const AuthService().loadCitizenProfile();
    } catch (_) {
      // Network or rules failure: do not block the citizen behind a form we
      // cannot save.
      return null;
    }

    final name = (profile?['name'] as String?)?.trim() ?? '';
    final username = (profile?['username'] as String?)?.trim() ?? '';
    if (name.isNotEmpty && username.isNotEmpty) return null;
    return ProfileSetupRequest(profile);
  }

  /// Persists the answer from the profile setup dialog.
  Future<void> applyProfileSetup(String name, bool rememberMe) async {
    _rememberAnsweredInProfile = true;
    _rememberFromProfile = rememberMe;
    await const SessionService().saveRememberMe(rememberMe);
    if (!rememberMe) {
      await const SessionService().saveAppLock(false);
    }
    _name = name;
    _notify();
  }

  /// Remembers that the remember-me popup turned remembering on.
  void markRememberedFromPrompt() {
    _rememberFromProfile = true;
    _notify();
  }

  Future<UpdateCheckResult> checkForUpdates() async {
    if (_checkingForUpdate) return const UpdateUpToDate();
    _checkingForUpdate = true;
    _notify();

    try {
      final update = await updateService.checkForUpdate(force: true);
      if (update == null) return const UpdateUpToDate();
      return UpdateAvailable(update);
    } on UpdateException catch (error) {
      return UpdateCheckFailed(error.message);
    } catch (error) {
      return UpdateCheckFailed('$error');
    } finally {
      _checkingForUpdate = false;
      _notify();
    }
  }

  Future<void> signOut() async {
    ProfileService.instance.clear();
    await authService.signOut();
    await const SessionService().clearStaffSession();
    await const SessionService().saveRememberMe(false);
    await const SessionService().saveAppLock(false);
  }

  /// First word of the citizen's name, or [fallback] when it is unknown.
  String firstNameOr(String fallback) {
    final name = _name?.trim();
    if (name == null || name.isEmpty) return fallback;
    return name.split(RegExp(r'\s+')).first;
  }

  /// Up to two letters for the avatar.
  String get initials {
    final name = _name?.trim();
    if (name == null || name.isEmpty || name == 'NagarSathi citizen') {
      return 'NS';
    }
    final parts = name.split(RegExp(r'\s+'));
    if (parts.length == 1) return _firstLetter(parts.first);
    return '${_firstLetter(parts.first)}${_firstLetter(parts.last)}';
  }

  String _firstLetter(String value) {
    if (value.isEmpty) return '';
    return value.substring(0, 1).toUpperCase();
  }

  /// Reflects a name edited on the profile screen without a network read.
  void updateName(String name) {
    _name = name;
    _notify();
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    updateService.dispose();
    super.dispose();
  }
}
