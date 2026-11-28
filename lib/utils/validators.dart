import 'package:flutter/widgets.dart';

import '../l10n/app_strings.dart';
import '../l10n/language_controller.dart';

/// Shared form validators with immediate bilingual localization.
enum IdentifierKind { empty, email, phone, unknown }

abstract final class Validators {
  static final _emailPattern = RegExp(r'^[\w.\-+]+@[\w\-]+(\.[\w\-]+)+$');
  static final _phoneCharacters = RegExp(r'^[+]?[\d\s()\-]+$');
  static final _devanagariDigits = RegExp(r'[०-९]');
  static final _nepaliMobilePattern = RegExp(r'^9[6-8]\d{8}$');
  static final _otpPattern = RegExp(r'^\d{6}$');
  static final _usernamePattern = RegExp(r'^[a-zA-Z][a-zA-Z0-9._]{2,19}$');

  static AppStrings _resolveStrings([AppStrings? strings]) =>
      strings ?? AppStrings.forLocale(LanguageController.instance.value);

  /// Detects whether the shared sign-in field holds an email or a phone.
  static IdentifierKind identifierKind(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return IdentifierKind.empty;
    if (trimmed.contains('@')) return IdentifierKind.email;
    if (_phoneCharacters.hasMatch(trimmed)) return IdentifierKind.phone;
    return IdentifierKind.unknown;
  }

  static String? identifier(String? value, {AppStrings? strings}) {
    final s = _resolveStrings(strings);
    switch (identifierKind(value)) {
      case IdentifierKind.empty:
        return s.errEmailOrPhone;
      case IdentifierKind.email:
        return email(value, strings: s);
      case IdentifierKind.phone:
        return phone(value, strings: s);
      case IdentifierKind.unknown:
        return s.errInvalidEmailOrPhone;
    }
  }

  static String? name(String? value, {AppStrings? strings}) {
    final s = _resolveStrings(strings);
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return s.errName;
    if (trimmed.length < 2) return s.errNameLength;
    return null;
  }

  static String? email(String? value, {AppStrings? strings}) {
    final s = _resolveStrings(strings);
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return s.errEmail;
    if (!_emailPattern.hasMatch(trimmed)) return s.errInvalidEmail;
    return null;
  }

  static String? phone(String? value, {AppStrings? strings}) {
    final s = _resolveStrings(strings);
    final digits = (value ?? '').replaceAll(RegExp(r'[^\d]'), '');
    if (digits.isEmpty) return s.errPhone;
    if (digits.length < 7 || digits.length > 15) {
      return s.errInvalidPhone;
    }
    return null;
  }

  /// Public handle: 3–20 characters, starting with a letter, then letters,
  /// digits, dots or underscores.
  static String? username(String? value, {AppStrings? strings}) {
    final s = _resolveStrings(strings);
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return s.errUsername;
    if (trimmed.length < 3 || trimmed.length > 20) return s.errUsernameLength;
    if (!_usernamePattern.hasMatch(trimmed)) return s.errUsernameFormat;
    return null;
  }

  static String? optionalPhone(String? value, {AppStrings? strings}) {
    if ((value ?? '').trim().isEmpty) return null;
    return phone(value, strings: strings);
  }

  /// Converts local, `+977`, `977` and `00977` input to an E.164 number.
  /// Returns null when the number is not a Nepali mobile number.
  static String? normalizeNepaliPhone(String? value) {
    final localized = (value ?? '').replaceAllMapped(
      _devanagariDigits,
      (match) => String.fromCharCode(
        match.group(0)!.codeUnitAt(0) - '०'.codeUnitAt(0) + '0'.codeUnitAt(0),
      ),
    );
    final compact = localized.replaceAll(RegExp(r'[\s()\-]'), '');

    final national = compact.startsWith('+977')
        ? compact.substring(4)
        : compact.startsWith('00977') && compact.length == 15
        ? compact.substring(5)
        : compact.startsWith('977') && compact.length == 13
        ? compact.substring(3)
        : compact;

    if (!_nepaliMobilePattern.hasMatch(national)) return null;
    return '+977$national';
  }

  static String? nepaliPhone(String? value, {AppStrings? strings}) {
    final s = _resolveStrings(strings);
    if ((value ?? '').trim().isEmpty) return s.errPhone;
    if (normalizeNepaliPhone(value) == null) {
      return s.errNepaliPhone;
    }
    return null;
  }

  static String? otp(String? value, {AppStrings? strings}) {
    final s = _resolveStrings(strings);
    if (value == null || !_otpPattern.hasMatch(value.trim())) {
      return s.errOtpFormat;
    }
    return null;
  }

  static String? password(String? value, {AppStrings? strings}) {
    final s = _resolveStrings(strings);
    final password = value ?? '';
    if (password.isEmpty) return s.errRequired;
    if (password.length < 8) return s.errPasswordLength;
    return null;
  }

  static String? loginPassword(String? value, {AppStrings? strings}) {
    final s = _resolveStrings(strings);
    if (value == null || value.isEmpty) return s.errRequired;
    return null;
  }

  static String? Function(String?) confirmPassword(
    TextEditingController password, {
    AppStrings? strings,
  }) {
    final s = _resolveStrings(strings);
    return (String? value) {
      if (value == null || value.isEmpty) return s.errRequired;
      if (value != password.text) return s.errPasswordMatch;
      return null;
    };
  }

  /// Maximum allowed avatar upload size (5 MB).
  static const int maxAvatarBytes = 5 * 1024 * 1024;

  static final _profanityPattern = RegExp(
    r'\b(fuck|shit|bitch|asshole|bastard|dick|cunt|slut|whore|idiot|moron|stupid|dumbass|motherfucker|randi|muji|madarchod|bhenchod|chutiya)\b',
    caseSensitive: false,
  );

  /// Enforces a 3 to 40 character display name without offensive language.
  static String? displayName(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.length < 3 || trimmed.length > 40) {
      return 'Display name must be between 3 and 40 characters';
    }
    if (_profanityPattern.hasMatch(trimmed)) {
      return 'Display name contains inappropriate language';
    }
    return null;
  }

  /// Image extensions the avatar picker accepts.
  static const avatarImageExtensions = {'.jpg', '.jpeg', '.png', '.webp'};

  static const _avatarMimeTypes = {
    'image/jpeg',
    'image/jpg',
    'image/png',
    'image/webp',
  };

  /// Validates that an avatar upload is JPEG/PNG/WebP and at most 5 MB.
  ///
  /// Some Android gallery providers hand back a cached file with no extension,
  /// so [mimeType] is used as a fallback when the name has none.
  static String? validateAvatarFile({
    required String fileName,
    required int byteLength,
    String? mimeType,
  }) {
    final lower = fileName.trim().toLowerCase();
    final dot = lower.lastIndexOf('.');
    final extension = dot > 0 ? lower.substring(dot) : '';
    final mime = mimeType?.trim().toLowerCase() ?? '';
    final hasKnownExtension = avatarImageExtensions.contains(extension);
    final hasKnownMime = _avatarMimeTypes.contains(mime);
    if (!hasKnownExtension && !(extension.isEmpty && hasKnownMime)) {
      return 'Only JPEG, PNG and WebP images are supported';
    }
    if (byteLength <= 0) {
      return 'Selected image file is empty';
    }
    if (byteLength > maxAvatarBytes) {
      return 'Profile photo must be 5 MB or smaller';
    }
    return null;
  }
}
