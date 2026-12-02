import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../models/user_profile.dart';

/// Chooses the avatar source and derives the fallback initials.
class NsUserAvatarViewModel {
  NsUserAvatarViewModel({
    this.profile,
    this.fallbackInitials,
    this.initials,
  });

  final UserProfile? profile;
  final String? fallbackInitials;
  final String? initials;

  String? get localPath => profile?.localPhotoPath;

  String? get remoteUrl => profile?.photoUrl;

  bool get hasLocalFile {
    final path = localPath;
    return path != null &&
        path.trim().isNotEmpty &&
        File(path).existsSync();
  }

  bool get hasRemoteUrl {
    final url = remoteUrl;
    return url != null && url.trim().isNotEmpty;
  }

  String? get computedInitials {
    final name = profile?.displayName.trim();
    if (name != null && name.isNotEmpty) {
      final parts = name.split(RegExp(r'\s+'));
      if (parts.length == 1) {
        return parts.first.characters.first.toUpperCase();
      }
      return (parts.first.characters.first + parts.last.characters.first)
          .toUpperCase();
    }
    final fallback = fallbackInitials?.trim();
    if (fallback != null && fallback.isNotEmpty && fallback != 'NS') {
      return fallback;
    }
    return null;
  }

  String get resolvedInitials => computedInitials ?? initials ?? 'NS';
}
