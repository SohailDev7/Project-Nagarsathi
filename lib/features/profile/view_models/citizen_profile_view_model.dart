import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../../../models/citizen_avatar.dart';
import '../../../models/citizen_location.dart';
import '../../../models/civic_report.dart';
import '../../../models/user_profile.dart';
import '../../../services/auth_service.dart';
import '../../../services/profile_service.dart';
import '../../../services/report_service.dart';

/// Outcome of withdrawing a report from the profile activity list.
enum ProfileWithdrawStatus { withdrew, locked, failed }

/// Outcome of permanently deleting a report from the profile activity list.
enum ProfileDeleteStatus { deleted, locked, failed }

/// Owns the citizen's own profile: identity card values, preferences and the
/// activity list of their reports.
class CitizenProfileViewModel extends ChangeNotifier {
  CitizenProfileViewModel({
    this.authService = const AuthService(),
    this.initialName,
  }) : _name = initialName;

  final AuthService authService;
  final String? initialName;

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
  bool _disposed = false;

  bool get loading => _loading;
  String? get name => _name;
  String? get username => _username;
  String? get phone => _phone;
  DateTime? get joinedAt => _joinedAt;
  DateTime? get usernameChangedAt => _usernameChangedAt;
  CitizenLocation? get location => _location;
  CitizenAvatarColor get avatarColor => _avatarColor;
  UserProfile? get profile => _profile;
  List<SubmittedReport> get reports => _reports;
  int get reportCount => _reportCount;
  int get pendingCount => _pendingCount;
  bool get reportsLoading => _reportsLoading;
  String? get busyReportId => _busyReportId;

  ValueListenable<UserProfile?> get profileListenable =>
      ProfileService.instance.notifier;

  void start() {
    load();
  }

  Future<void> load() async {
    var name = initialName;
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

        final profile = await authService.loadCitizenProfile();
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

    if (_disposed) return;
    _name = name;
    _username = username;
    _phone = phone;
    _joinedAt = joinedAt;
    _usernameChangedAt = usernameChangedAt;
    _location = location;
    _avatarColor = avatarColor;
    _loading = false;
    notifyListeners();

    // The citizen's own reports come from Firestore, so they are loaded after
    // the identity card is already on screen.
    unawaited(loadReports());

    // Photo, home ward and notification channels live on the shared profile.
    // Loaded after the first paint so the screen never waits behind a spinner.
    UserProfile? profile;
    try {
      profile = await ProfileService.instance.loadProfile(fallbackName: name);
    } catch (_) {
      profile = ProfileService.instance.notifier.value;
    }
    if (_disposed || profile == null) return;

    final liveName = profile.displayName.trim();
    _profile = profile;
    if (liveName.isNotEmpty) _name = liveName;
    notifyListeners();
  }

  Future<void> loadReports() async {
    final service = ReportService.instance;
    final reports = await service.myReports();
    final count = await service.countMyReports();
    if (_disposed) return;
    _reports = reports;
    _reportCount = count > reports.length ? count : reports.length;
    _reportsLoading = false;
    notifyListeners();

    // The on-device queue is read from disk, so it lands after the feed.
    final pending = await service.pendingCount();
    if (_disposed) return;
    _pendingCount = pending;
    notifyListeners();
  }

  Future<ProfileWithdrawStatus> withdraw(SubmittedReport report) async {
    _busyReportId = report.id;
    notifyListeners();
    try {
      await ReportService.instance.withdrawReport(report.id);
      await loadReports();
      return ProfileWithdrawStatus.withdrew;
    } on ReportLockedException {
      await loadReports();
      return ProfileWithdrawStatus.locked;
    } catch (_) {
      return ProfileWithdrawStatus.failed;
    } finally {
      _busyReportId = null;
      _notify();
    }
  }

  /// Permanently deletes one of the citizen's own reports: the Firestore
  /// document and every photo, clip and voice note it referenced.
  Future<ProfileDeleteStatus> delete(SubmittedReport report) async {
    _busyReportId = report.id;
    notifyListeners();
    try {
      await ReportService.instance.deleteReport(report.id);
      await loadReports();
      return ProfileDeleteStatus.deleted;
    } on ReportLockedException {
      await loadReports();
      return ProfileDeleteStatus.locked;
    } catch (_) {
      return ProfileDeleteStatus.failed;
    } finally {
      _busyReportId = null;
      _notify();
    }
  }

  /// Saves a ward chosen from the picker, keeping the shared profile in sync.
  /// Returns null when there is nothing to save the ward to (offline demo), or
  /// the backend result.
  Future<bool?> changeWard(CitizenLocation picked) async {
    final saved = await authService.saveLocation(picked);
    await ProfileService.instance.updatePreferences(
      homeWard: picked.ward,
      homeMunicipality: picked.municipality,
      notificationChannels:
          _profile?.notificationChannels ?? const {NotificationChannel.push},
    );
    if (_disposed) return saved;
    _location = picked;
    _profile = ProfileService.instance.notifier.value ?? _profile;
    notifyListeners();
    return saved;
  }

  /// Message for the native share sheet.
  String shareText() {
    final name = displayName;
    final username = _username?.trim() ?? '';
    final link = username.isEmpty ? '' : AuthService.profileLink(username);
    final location = _location;
    final ward = location == null
        ? ''
        : ' · ${location.municipality} Ward ${location.ward}';
    return username.isEmpty
        ? '$name · NagarSathi'
        : '$name (@$username) on NagarSathi$ward\n$link';
  }

  String get displayName {
    final name = _name?.trim();
    return (name == null || name.isEmpty) ? 'NagarSathi citizen' : name;
  }

  String get handle {
    final username = _username?.trim();
    if (username == null || username.isEmpty) return '@citizen';
    return '@$username';
  }

  String get initials {
    final parts = displayName
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'NS';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }

  static DateTime? _readTimestamp(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
