/// The account types that can share one device.
enum AccountRole { citizen, staff, municipality, superAdmin }

/// One account saved on this device for instant switching.
///
/// The refresh token is kept in secure storage and is never shown. It can be
/// empty for an account that was signed in before the switcher was added, or
/// that signed in with a provider that does not return one.
class SavedAccount {
  const SavedAccount({
    required this.uid,
    required this.email,
    required this.displayName,
    required this.role,
    this.refreshToken = '',
    this.addedAt,
    this.lastUsedAt,
  });

  final String uid;
  final String email;
  final String displayName;
  final AccountRole role;
  final String refreshToken;
  final DateTime? addedAt;
  final DateTime? lastUsedAt;

  bool get isSaved => refreshToken.trim().isNotEmpty;

  String get roleLabel => switch (role) {
    AccountRole.citizen => 'Citizen',
    AccountRole.staff => 'Staff',
    AccountRole.municipality => 'Municipality',
    AccountRole.superAdmin => 'Super admin',
  };

  String get initials {
    final clean = displayName.trim();
    if (clean.isEmpty) {
      final local = email.split('@').first.trim();
      return local.isEmpty ? 'NS' : local.substring(0, 1).toUpperCase();
    }
    final parts = clean.split(RegExp(r'\s+'));
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first.substring(0, 1)}${parts.last.substring(0, 1)}'
        .toUpperCase();
  }

  SavedAccount copyWith({
    String? uid,
    String? email,
    String? displayName,
    AccountRole? role,
    String? refreshToken,
    DateTime? addedAt,
    DateTime? lastUsedAt,
  }) {
    return SavedAccount(
      uid: uid ?? this.uid,
      email: email ?? this.email,
      displayName: displayName ?? this.displayName,
      role: role ?? this.role,
      refreshToken: refreshToken ?? this.refreshToken,
      addedAt: addedAt ?? this.addedAt,
      lastUsedAt: lastUsedAt ?? this.lastUsedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'uid': uid,
    'email': email,
    'displayName': displayName,
    'role': role.name,
    'refreshToken': refreshToken,
    if (addedAt != null) 'addedAt': addedAt!.toIso8601String(),
    if (lastUsedAt != null) 'lastUsedAt': lastUsedAt!.toIso8601String(),
  };

  static SavedAccount? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final uid = (raw['uid'] as String?)?.trim() ?? '';
    final email = (raw['email'] as String?)?.trim() ?? '';
    if (uid.isEmpty || email.isEmpty) return null;
    final roleName = (raw['role'] as String?) ?? 'citizen';
    final role = AccountRole.values.firstWhere(
      (value) => value.name == roleName,
      orElse: () => AccountRole.citizen,
    );
    return SavedAccount(
      uid: uid,
      email: email,
      displayName: (raw['displayName'] as String?)?.trim().isNotEmpty == true
          ? (raw['displayName'] as String).trim()
          : email.split('@').first,
      role: role,
      refreshToken: (raw['refreshToken'] as String?) ?? '',
      addedAt: DateTime.tryParse((raw['addedAt'] as String?) ?? ''),
      lastUsedAt: DateTime.tryParse((raw['lastUsedAt'] as String?) ?? ''),
    );
  }
}
