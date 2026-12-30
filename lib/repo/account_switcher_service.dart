import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../model/municipality.dart';
import '../model/saved_account.dart';
import 'firebase_bootstrap.dart';
import 'session_service.dart';
import 'staff_auth_service.dart';

/// Why an account could not be switched.
class AccountSwitchException implements Exception {
  const AccountSwitchException(this.message, {this.needsSignIn = false});
  final String message;

  /// True when the saved session can no longer switch by itself and the user
  /// must sign in to this account again.
  final bool needsSignIn;

  @override
  String toString() => message;
}

/// Result of trying to save an account on this device.
class AccountSaveResult {
  const AccountSaveResult({required this.saved, this.limitReached = false});
  final bool saved;
  final bool limitReached;
}

/// Keeps up to four signed-in accounts on this device so the user can switch
/// between them like YouTube, without typing login details again.
///
/// Limits: 2 citizen, 1 staff, and 1 super admin account. Only a Firebase
/// refresh token is stored (in secure storage, never a password). Account
/// switching exchanges that token through the central worker for a short-lived
/// custom token and signs the account back in.
class AccountSwitcherService {
  AccountSwitcherService._();

  static final AccountSwitcherService instance = AccountSwitcherService._();

  static const _storageKey = 'ns_saved_accounts_v1';
  static const _workerUrl = String.fromEnvironment(
    'CENTRAL_WORKER_URL',
    defaultValue: 'https://nagarsathi-central.sohailk2064.workers.dev',
  );

  static const int citizenLimit = 2;
  static const int staffLimit = 1;
  static const int municipalityLimit = 2;
  static const int superAdminLimit = 1;

  /// True while the login screen was opened from "Add another account".
  /// A new account that would pass a role limit is then refused instead of
  /// being signed in but unsaved.
  bool addingAccount = false;

  Future<SharedPreferences?> _prefs() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  Future<String?> _read() async {
    try {
      final value = await const FlutterSecureStorage().read(key: _storageKey);
      if (value != null && value.trim().isNotEmpty) return value;
    } catch (_) {
      // Secure storage is unavailable in tests; use the preferences fallback.
    }
    try {
      final prefs = await _prefs();
      return prefs?.getString(_storageKey);
    } catch (_) {
      return null;
    }
  }

  Future<void> _write(String value) async {
    // Mirror to preferences as well as secure storage so the list survives a
    // keystore read failure. Both live in the app's private data folder.
    try {
      final prefs = await _prefs();
      await prefs?.setString(_storageKey, value);
    } catch (_) {}
    try {
      await const FlutterSecureStorage().write(key: _storageKey, value: value);
    } catch (_) {
      // Secure storage is unavailable in tests and on some devices.
    }
  }

  Future<List<SavedAccount>> loadAccounts() async {
    try {
      final raw = await _read();
      if (raw == null || raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final accounts = decoded
          .map(SavedAccount.fromJson)
          .whereType<SavedAccount>()
          .toList();
      accounts.sort((a, b) {
        final left = a.lastUsedAt ?? a.addedAt;
        final right = b.lastUsedAt ?? b.addedAt;
        if (left == null && right == null) return 0;
        if (left == null) return 1;
        if (right == null) return -1;
        return right.compareTo(left);
      });
      return accounts;
    } catch (_) {
      return const [];
    }
  }

  Future<void> _store(List<SavedAccount> accounts) async {
    await _write(
      jsonEncode(accounts.map((account) => account.toJson()).toList()),
    );
  }

  int _countRole(List<SavedAccount> accounts, AccountRole role) =>
      accounts.where((account) => account.role == role).length;

  static int limitFor(AccountRole role) => switch (role) {
    AccountRole.citizen => citizenLimit,
    AccountRole.staff => staffLimit,
    AccountRole.municipality => municipalityLimit,
    AccountRole.superAdmin => superAdminLimit,
  };

  /// Saves or updates one account. Returns `limitReached: true` when the slot
  /// for its role is already full.
  Future<AccountSaveResult> registerAccount({
    required String uid,
    required String email,
    required String displayName,
    required AccountRole role,
    required String refreshToken,
  }) async {
    final cleanUid = uid.trim();
    final cleanEmail = email.trim().toLowerCase();
    if (cleanUid.isEmpty || cleanEmail.isEmpty) {
      return const AccountSaveResult(saved: false);
    }
    final accounts = await loadAccounts();
    final index = accounts.indexWhere((account) => account.uid == cleanUid);
    final cleanName = displayName.trim().isNotEmpty
        ? displayName.trim()
        : cleanEmail.split('@').first;
    final now = DateTime.now();

    if (index >= 0) {
      final existing = accounts[index];
      accounts[index] = existing.copyWith(
        email: cleanEmail,
        displayName: cleanName,
        role: role,
        refreshToken: refreshToken.trim().isNotEmpty
            ? refreshToken.trim()
            : existing.refreshToken,
        lastUsedAt: existing.lastUsedAt,
      );
      await _store(accounts);
      return const AccountSaveResult(saved: true);
    }

    if (_countRole(accounts, role) >= limitFor(role)) {
      return const AccountSaveResult(saved: false, limitReached: true);
    }

    accounts.add(
      SavedAccount(
        uid: cleanUid,
        email: cleanEmail,
        displayName: cleanName,
        role: role,
        refreshToken: refreshToken.trim(),
        addedAt: now,
        lastUsedAt: now,
      ),
    );
    await _store(accounts);
    return const AccountSaveResult(saved: true);
  }

  /// Saves the current Firebase session details without a refresh token.
  /// Used for accounts that signed in before the switcher existed, or with a
  /// provider that does not return a refresh token.
  Future<void> syncCurrentSession() async {
    if (!FirebaseBootstrap.isReady) return;
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      final accounts = await loadAccounts();
      if (accounts.any((account) => account.uid == user.uid)) return;

      final staffSession = await const SessionService().loadStaffSession();
      final role = staffSession == null
          ? AccountRole.citizen
          : staffSession.isMunicipality
          ? AccountRole.municipality
          : (staffSession.isSuperAdmin
                ? AccountRole.superAdmin
                : AccountRole.staff);
      if (_countRole(accounts, role) >= limitFor(role)) return;

      final email = user.email?.trim().isNotEmpty == true
          ? user.email!.trim().toLowerCase()
          : (user.phoneNumber?.trim().isNotEmpty == true
                ? user.phoneNumber!.trim()
                : staffSession?.identifier ?? user.uid);
      final name = user.displayName?.trim().isNotEmpty == true
          ? user.displayName!.trim()
          : email.split('@').first;
      await registerAccount(
        uid: user.uid,
        email: email,
        displayName: name,
        role: role,
        refreshToken: '',
      );
    } catch (_) {
      // Startup or test environments without Firebase simply skip this.
    }
  }

  /// Signs in with email and password through the Identity Toolkit REST API
  /// only to obtain a refresh token for the saved account. Returns null when
  /// the network call fails; the normal sign-in still works in that case.
  Future<Map<String, String>?> _refreshTokenFor(
    String email,
    String password,
  ) async {
    try {
      final response = await http
          .post(
            Uri.parse(
              'https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=${Uri.encodeComponent(FirebaseConfig.apiKey)}',
            ),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email': email.trim().toLowerCase(),
              'password': password,
              'returnSecureToken': true,
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body);
      if (data is! Map) return null;
      final refresh = data['refreshToken'];
      final localId = data['localId'];
      if (refresh is! String || refresh.isEmpty) return null;
      if (localId is! String || localId.isEmpty) return null;
      return {
        'refreshToken': refresh,
        'uid': localId,
        'email': (data['email'] as String?) ?? email.trim().toLowerCase(),
        'displayName': (data['displayName'] as String?) ?? '',
      };
    } catch (_) {
      return null;
    }
  }

  /// Best-effort capture after a successful password sign-in. Never throws.
  Future<AccountSaveResult> capturePasswordAccount({
    required String email,
    required String password,
    required AccountRole role,
    String? fallbackName,
  }) async {
    try {
      final token = await _refreshTokenFor(email, password);
      if (token == null) return const AccountSaveResult(saved: false);
      final displayName = token['displayName']!.trim().isNotEmpty
          ? token['displayName']!
          : (fallbackName?.trim().isNotEmpty == true
                ? fallbackName!.trim()
                : token['email']!.split('@').first);
      return await registerAccount(
        uid: token['uid']!,
        email: token['email']!,
        displayName: displayName,
        role: role,
        refreshToken: token['refreshToken']!,
      );
    } catch (_) {
      return const AccountSaveResult(saved: false);
    }
  }

  Future<void> markActive(String uid) async {
    final accounts = await loadAccounts();
    final index = accounts.indexWhere((account) => account.uid == uid);
    if (index < 0) return;
    accounts[index] = accounts[index].copyWith(lastUsedAt: DateTime.now());
    await _store(accounts);
  }

  Future<void> removeAccount(String uid) async {
    final accounts = await loadAccounts();
    accounts.removeWhere((account) => account.uid == uid);
    await _store(accounts);
  }

  /// Clears every saved account. Called on an explicit Sign out.
  Future<void> clearAll() async {
    addingAccount = false;
    // The secure delete is fire-and-forget so sign-out never waits on the
    // platform keystore (and never hangs in widget tests without the plugin).
    unawaited(
      const FlutterSecureStorage()
          .delete(key: _storageKey)
          .catchError((Object _) {}),
    );
    try {
      final prefs = await _prefs();
      await prefs?.remove(_storageKey);
    } catch (_) {}
  }

  /// Returns the saved account that matches the live Firebase user, if any.
  Future<SavedAccount?> currentAccount() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return null;
      final accounts = await loadAccounts();
      for (final account in accounts) {
        if (account.uid == user.uid) return account;
      }
    } catch (_) {}
    return null;
  }

  /// Switches to [account] without a password.
  ///
  /// Throws [AccountSwitchException] when the account must sign in again, for
  /// example a saved account whose refresh token was revoked.
  Future<SavedAccount> switchTo(SavedAccount account) async {
    final token = account.refreshToken.trim();
    if (token.isEmpty) {
      throw const AccountSwitchException(
        'This account needs to sign in again before you can switch to it.',
        needsSignIn: true,
      );
    }

    final http.Response response;
    try {
      response = await http
          .post(
            Uri.parse('$_workerUrl/account-switch-token'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'refreshToken': token}),
          )
          .timeout(const Duration(seconds: 25));
    } catch (_) {
      throw const AccountSwitchException(
        'Could not reach the account service. Check your connection and try again.',
      );
    }

    Map<String, dynamic> payload = const {};
    if (response.body.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) payload = Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    if (response.statusCode != 200 ||
        payload['customToken'] is! String ||
        (payload['customToken'] as String).isEmpty) {
      final message = payload['error'];
      final text = message is String && message.trim().isNotEmpty
          ? message.trim()
          : 'This account needs to sign in again.';
      throw AccountSwitchException(
        text,
        needsSignIn:
            response.statusCode == 400 ||
            response.statusCode == 401 ||
            response.statusCode == 403 ||
            text.toLowerCase().contains('sign in'),
      );
    }

    final newRefresh = payload['refreshToken'] is String
        ? payload['refreshToken'] as String
        : token;
    final newUid = payload['uid'] is String ? payload['uid'] as String : '';

    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {}

    try {
      await FirebaseAuth.instance.signInWithCustomToken(
        payload['customToken'] as String,
      );
    } on FirebaseAuthException catch (error) {
      throw AccountSwitchException(
        'Could not switch account: ${error.message ?? error.code}',
        needsSignIn:
            error.code == 'invalid-custom-token' ||
            error.code == 'custom-token-mismatch' ||
            error.code == 'user-not-found' ||
            error.code == 'user-disabled',
      );
    } catch (_) {
      throw const AccountSwitchException(
        'Could not switch account. Please try again.',
      );
    }

    final updated = account.copyWith(
      uid: newUid.isNotEmpty ? newUid : account.uid,
      refreshToken: newRefresh,
      lastUsedAt: DateTime.now(),
    );
    await registerAccount(
      uid: updated.uid,
      email: updated.email,
      displayName: updated.displayName,
      role: updated.role,
      refreshToken: newRefresh,
    );
    await markActive(updated.uid);
    final session = const SessionService();
    if (account.role == AccountRole.citizen) {
      await session.clearStaffSession();
    } else {
      await session.saveStaffSession(
        identifier: account.email,
        isPhone: false,
        isSuperAdmin: account.role == AccountRole.superAdmin,
        municipality: staffSessionMunicipality(account),
      );
    }
    await session.saveRememberMe(true);
    try {
      final prefs = await _prefs();
      await prefs?.setString('cached_display_name', updated.displayName);
      await prefs?.setString('cached_email', updated.email);
      await prefs?.setString('cached_profile_uid', updated.uid);
    } catch (_) {}
    addingAccount = false;
    return updated;
  }

  /// The municipality of a saved municipality account, or null for other
  /// account types.
  Municipality? staffSessionMunicipality(SavedAccount account) =>
      account.role == AccountRole.municipality
      ? StaffAuthService.municipalityForEmail(account.email) ?? Municipality.kmc
      : null;
}
