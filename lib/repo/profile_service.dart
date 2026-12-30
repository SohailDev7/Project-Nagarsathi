import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../model/app_notification.dart';
import '../model/user_profile.dart';
import '../constants/validators.dart';
import 'auth_service.dart';
import 'avatar_moderation_service.dart';
import 'cloudinary_service.dart';
import 'notification_store.dart';
import 'release_notification_service.dart';

/// Thrown when the cropped avatar was kept on the device but could not be
/// uploaded to Cloudinary, so the account still shows the older cloud photo.
class AvatarUploadException implements Exception {
  const AvatarUploadException([this.message = 'Avatar upload failed.']);

  final String message;

  @override
  String toString() => 'AvatarUploadException: $message';
}

/// Thrown when the automatic photo check says the image does not show a
/// person. The photo is not saved, so the previous avatar stays in place.
class AvatarNotPersonException implements Exception {
  const AvatarNotPersonException();

  @override
  String toString() => 'AvatarNotPersonException: not a person';
}

/// Manages the signed-in citizen's profile, local avatar file, home ward,
/// and notification channel preferences.
///
/// Exposes [notifier] so the home screen, avatar button, posts, and comments
/// reflect edits immediately without restarting the app.
class ProfileService {
  ProfileService._();

  static final ProfileService instance = ProfileService._();

  static const _users = 'users';

  /// How long a Firestore profile read stays authoritative. Revisiting a tab
  /// inside this window reuses the local/disk copy instead of spending a read,
  /// which is what made Home → Profile → Home feel like a refresh.
  static const profileTtl = Duration(minutes: 5);

  /// Overridable for tests so the AI check never needs the network.
  @visibleForTesting
  Future<AvatarCheckResult> Function(Uint8List bytes)? avatarCheckForTest;

  final ValueNotifier<UserProfile?> notifier = ValueNotifier<UserProfile?>(
    null,
  );

  String _uidKey(String base, String uid) => '${base}_$uid';

  /// Drops the in-memory profile so the next signed-in account never sees the
  /// previous account's name, avatar or ward. Called on every sign-out.
  void clear() {
    notifier.value = null;
  }

  String _currentUid() {
    if (AuthService.isConfigured) {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null && uid.isNotEmpty) return uid;
    }
    return 'local_citizen';
  }

  /// Loads cached preferences + Firestore profile (if configured) and updates
  /// [notifier].
  Future<UserProfile> loadProfile({
    String? fallbackName,
    bool forceRefresh = false,
  }) async {
    final uid = _currentUid();
    // A profile left over from another account (for example a ward officer
    // who signed out before the citizen signed in) must never show while the
    // new profile loads.
    if (notifier.value != null && notifier.value!.uid != uid) {
      notifier.value = null;
    }
    final prefs = await _safePrefs();
    final fetchedAt = prefs?.getInt(_uidKey('cached_profile_at', uid));
    final cacheAge = fetchedAt == null
        ? null
        : DateTime.now().millisecondsSinceEpoch - fetchedAt;
    final cacheFresh =
        !forceRefresh &&
        cacheAge != null &&
        cacheAge >= 0 &&
        cacheAge < profileTtl.inMilliseconds;

    var profile = notifier.value?.uid == uid
        ? notifier.value!
        : UserProfile(uid: uid, displayName: fallbackName?.trim() ?? '');

    String? cachedPhotoUrl;
    if (prefs != null) {
      var cachedName = prefs.getString('cached_display_name')?.trim();
      // Only trust the cached name when it belongs to this account, so a
      // switched account never shows the previous account's name.
      final cachedProfileUid = prefs.getString('cached_profile_uid');
      if (cachedProfileUid != null && cachedProfileUid != uid) {
        cachedName = null;
      }
      final cachedUsername = prefs
          .getString(_uidKey('cached_username', uid))
          ?.trim();
      final cachedAvatarColor = prefs
          .getString(_uidKey('cached_avatar_color', uid))
          ?.trim();
      final cachedAvatar = prefs
          .getString(_uidKey('cached_local_avatar', uid))
          ?.trim();
      cachedPhotoUrl = prefs
          .getString(_uidKey('cached_cloud_avatar', uid))
          ?.trim();
      final cachedWard = prefs.getInt(_uidKey('cached_home_ward', uid));
      final cachedMunicipality = prefs
          .getString(_uidKey('cached_home_municipality', uid))
          ?.trim();
      final cachedChannels = prefs.getStringList(
        _uidKey('cached_notification_channels', uid),
      );

      final validLocalAvatar =
          cachedAvatar != null &&
              cachedAvatar.isNotEmpty &&
              File(cachedAvatar).existsSync()
          ? cachedAvatar
          : null;

      final parsedChannels = <NotificationChannel>{};
      if (cachedChannels != null) {
        for (final key in cachedChannels) {
          final parsed = NotificationChannel.fromKey(key);
          if (parsed != null) parsedChannels.add(parsed);
        }
        // Older installs may only have had SMS selected, which is no longer
        // offered: keep push so the citizen still hears about their ward.
        if (parsedChannels.isEmpty) {
          parsedChannels.add(NotificationChannel.push);
        }
      }

      profile = profile.copyWith(
        displayName: (cachedName != null && cachedName.isNotEmpty)
            ? cachedName
            : profile.displayName,
        username: (cachedUsername != null && cachedUsername.isNotEmpty)
            ? cachedUsername
            : profile.username,
        avatarColor: (cachedAvatarColor != null && cachedAvatarColor.isNotEmpty)
            ? cachedAvatarColor
            : profile.avatarColor,
        localPhotoPath: validLocalAvatar,
        clearLocalPhotoPath: validLocalAvatar == null,
        photoUrl: (cachedPhotoUrl != null && cachedPhotoUrl.isNotEmpty)
            ? cachedPhotoUrl
            : null,
        clearPhotoUrl: cachedPhotoUrl == null || cachedPhotoUrl.isEmpty,
        homeWard: cachedWard ?? profile.homeWard,
        homeMunicipality:
            (cachedMunicipality != null && cachedMunicipality.isNotEmpty)
            ? cachedMunicipality
            : profile.homeMunicipality,
        notificationChannels: cachedChannels != null
            ? parsedChannels
            : profile.notificationChannels,
      );
    }

    if (AuthService.isConfigured && !cacheFresh) {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        if (profile.displayName.isEmpty &&
            user.displayName != null &&
            user.displayName!.trim().isNotEmpty) {
          profile = profile.copyWith(displayName: user.displayName!.trim());
        }
        try {
          final doc = await FirebaseFirestore.instance
              .collection(_users)
              .doc(user.uid)
              .get();
          if (doc.exists) {
            final remote = UserProfile.fromMap(user.uid, doc.data());
            profile = profile.copyWith(
              displayName: remote.displayName.isNotEmpty
                  ? remote.displayName
                  : profile.displayName,
              username: remote.username ?? profile.username,
              avatarColor: remote.avatarColor ?? profile.avatarColor,
              photoUrl: remote.photoUrl,
              clearPhotoUrl: remote.photoUrl == null,
              homeMunicipality: remote.homeMunicipality,
              homeWard: remote.homeWard ?? profile.homeWard,
              notificationChannels: doc.data()?['notificationChannels'] != null
                  ? remote.notificationChannels
                  : profile.notificationChannels,
            );

            // The account's photo is the same on every phone. When it changed
            // somewhere else, the cropped file kept on this device belongs to
            // the older photo, so it is dropped instead of winning over the
            // newer cloud one on the next launch.
            final remotePhoto = remote.photoUrl;
            if ((remotePhoto ?? '') != (cachedPhotoUrl ?? '')) {
              final staleLocal = prefs
                  ?.getString(_uidKey('cached_local_avatar', uid))
                  ?.trim();
              if (staleLocal != null && staleLocal.isNotEmpty) {
                try {
                  final staleFile = File(staleLocal);
                  if (staleFile.existsSync()) staleFile.deleteSync();
                } catch (_) {}
              }
              profile = profile.copyWith(clearLocalPhotoPath: true);
              await prefs?.remove(_uidKey('cached_local_avatar', uid));
              if (remotePhoto != null && remotePhoto.isNotEmpty) {
                await prefs?.setString(
                  _uidKey('cached_cloud_avatar', uid),
                  remotePhoto,
                );
              } else {
                await prefs?.remove(_uidKey('cached_cloud_avatar', uid));
              }
            }

            if (prefs != null) {
              await prefs.setInt(
                _uidKey('cached_profile_at', user.uid),
                DateTime.now().millisecondsSinceEpoch,
              );
              if (profile.username != null && profile.username!.isNotEmpty) {
                await prefs.setString(
                  _uidKey('cached_username', user.uid),
                  profile.username!,
                );
              }
              if (profile.avatarColor != null &&
                  profile.avatarColor!.isNotEmpty) {
                await prefs.setString(
                  _uidKey('cached_avatar_color', user.uid),
                  profile.avatarColor!,
                );
              }
            }
            await _syncPublicProfile(user.uid, profile);
          }
        } catch (_) {
          // Keep cached/local profile if offline or rules reject read.
        }
      }
    }

    notifier.value = profile;
    return profile;
  }

  /// Validates and saves a new display name, updating [notifier] immediately.
  Future<UserProfile> updateDisplayName(String rawName) async {
    final error = Validators.displayName(rawName);
    if (error != null) {
      throw ArgumentError(error);
    }
    final cleanName = rawName.trim();
    final current = notifier.value ?? UserProfile(uid: _currentUid());
    final updated = current.copyWith(displayName: cleanName);
    notifier.value = updated;

    final prefs = await _safePrefs();
    await prefs?.setString('cached_display_name', cleanName);
    await prefs?.setString('cached_profile_uid', _currentUid());

    if (AuthService.isConfigured) {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        try {
          await user.updateDisplayName(cleanName);
        } catch (_) {}
        await _mergeUserDoc(user.uid, {
          'name': cleanName,
          'displayName': cleanName,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        await _syncPublicProfile(user.uid, updated);
      }
    }

    return updated;
  }

  /// Saves the cropped avatar bytes locally and updates [notifier] immediately,
  /// then uploads them to Cloudinary and stores the CDN URL in `photoUrl` so
  /// the photo follows the account to other devices.
  ///
  /// Throws [AvatarUploadException] when the cloud upload fails; the device
  /// copy is kept either way. When Cloudinary is not configured the photo is
  /// only stored locally.
  Future<UserProfile> saveAvatarBytes(Uint8List croppedBytes) async {
    final uid = _currentUid();
    final current = notifier.value ?? UserProfile(uid: uid);

    final docsDir = await getApplicationDocumentsDirectory();
    final avatarDir = Directory(
      '${docsDir.path}${Platform.pathSeparator}avatars',
    );
    if (!avatarDir.existsSync()) {
      avatarDir.createSync(recursive: true);
    }

    // Use a timestamped filename so Image.file cache refreshes immediately.
    final fileName = '${uid}_${DateTime.now().millisecondsSinceEpoch}.png';
    final file = File('${avatarDir.path}${Platform.pathSeparator}$fileName');
    await file.writeAsBytes(croppedBytes, flush: true);

    // Clean up previous local avatar file if present.
    final oldPath = current.localPhotoPath;
    if (oldPath != null && oldPath != file.path) {
      try {
        final oldFile = File(oldPath);
        if (oldFile.existsSync()) oldFile.deleteSync();
      } catch (_) {}
    }

    var updated = current.copyWith(
      localPhotoPath: file.path,
      clearPhotoUrl: true,
    );
    notifier.value = updated;

    final prefs = await _safePrefs();
    await prefs?.setString(_uidKey('cached_local_avatar', uid), file.path);

    // The person check runs after the photo is saved. A non-person photo is
    // removed later and the citizen is told about it.
    _startAvatarPersonCheck(croppedBytes, file.path);

    if (!CloudinaryService.instance.isConfigured) return updated;

    try {
      final url = await CloudinaryService.instance.uploadAvatar(
        croppedBytes,
        uid: uid,
      );
      // The photo was removed or replaced while the upload ran (for example
      // by the person check). Do not bring it back.
      if (notifier.value?.localPhotoPath != file.path) {
        return notifier.value ?? updated;
      }
      updated = updated.copyWith(photoUrl: url);
      notifier.value = updated;
      await prefs?.setString(_uidKey('cached_cloud_avatar', uid), url);

      if (AuthService.isConfigured) {
        final user = FirebaseAuth.instance.currentUser;
        if (user != null) {
          try {
            await user.updatePhotoURL(url);
          } catch (_) {}
          await _mergeUserDoc(user.uid, {
            'photoUrl': url,
            'updatedAt': FieldValue.serverTimestamp(),
          });
          await _syncPublicProfile(user.uid, updated);
        }
      }
    } on CloudinaryException {
      throw const AvatarUploadException();
    }

    return updated;
  }

  /// Runs the automatic person check in the background and removes the photo
  /// when it does not show a person.
  void _startAvatarPersonCheck(Uint8List bytes, String savedPath) {
    final check =
        avatarCheckForTest ?? AvatarModerationService.instance.checkPerson;
    unawaited(() async {
      AvatarCheckResult result;
      try {
        result = await check(bytes);
      } catch (_) {
        return;
      }
      if (result != AvatarCheckResult.notPerson) return;
      // Skip when the citizen changed or removed the photo in the meantime.
      if (notifier.value?.localPhotoPath != savedPath) return;
      try {
        await resetAvatar();
      } catch (_) {
        return;
      }
      await _notifyAvatarRejected();
    }());
  }

  /// Tells the citizen that the photo check removed the profile photo, using
  /// the notification bell and a local banner.
  Future<void> _notifyAvatarRejected() async {
    const title = 'Profile photo removed';
    const body =
        'Your profile photo was removed because it does not show a person. '
        'Please choose a photo that shows a person.';
    try {
      await NotificationStore.instance.add(
        AppNotification(
          id: 'avatar_rejected_${DateTime.now().millisecondsSinceEpoch}',
          type: AppNotificationType.general,
          title: title,
          body: body,
          createdAt: DateTime.now(),
        ),
      );
    } catch (_) {}
    try {
      await ReleaseNotificationService.instance
          .showLocalAvatarRejectedNotification(title: title, body: body);
    } catch (_) {}
  }

  /// Resets the avatar back to the system default icon/initials.
  Future<UserProfile> resetAvatar() async {
    final uid = _currentUid();
    final current = notifier.value ?? UserProfile(uid: uid);

    final oldPath = current.localPhotoPath;
    if (oldPath != null) {
      try {
        final oldFile = File(oldPath);
        if (oldFile.existsSync()) oldFile.deleteSync();
      } catch (_) {}
    }

    final updated = current.copyWith(
      clearLocalPhotoPath: true,
      clearPhotoUrl: true,
    );
    notifier.value = updated;

    final prefs = await _safePrefs();
    await prefs?.remove(_uidKey('cached_local_avatar', uid));
    await prefs?.remove(_uidKey('cached_cloud_avatar', uid));

    if (AuthService.isConfigured) {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        try {
          await user.updatePhotoURL(null);
        } catch (_) {}
        await _mergeUserDoc(user.uid, {
          'photoUrl': FieldValue.delete(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
        await _syncPublicProfile(user.uid, updated, clearPhotoUrl: true);
      }
    }

    return updated;
  }

  /// Saves the citizen's home ward and preferred notification channels.
  Future<UserProfile> updatePreferences({
    required int? homeWard,
    String homeMunicipality = 'Kathmandu Metropolitan City',
    required Set<NotificationChannel> notificationChannels,
  }) async {
    final uid = _currentUid();
    final current = notifier.value ?? UserProfile(uid: uid);
    final updated = current.copyWith(
      homeWard: homeWard,
      clearHomeWard: homeWard == null,
      homeMunicipality: homeMunicipality,
      notificationChannels: Set<NotificationChannel>.from(notificationChannels),
    );
    notifier.value = updated;

    final prefs = await _safePrefs();
    if (prefs != null) {
      if (homeWard != null) {
        await prefs.setInt(_uidKey('cached_home_ward', uid), homeWard);
      } else {
        await prefs.remove(_uidKey('cached_home_ward', uid));
      }
      await prefs.setString(
        _uidKey('cached_home_municipality', uid),
        homeMunicipality,
      );
      await prefs.setStringList(
        _uidKey('cached_notification_channels', uid),
        notificationChannels.map((c) => c.key).toList()..sort(),
      );
    }

    if (AuthService.isConfigured) {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        await _mergeUserDoc(user.uid, {
          'homeMunicipality': homeMunicipality,
          'homeWard': ?homeWard,
          'notificationChannels':
              notificationChannels.map((c) => c.key).toList()..sort(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    }

    return updated;
  }

  /// Allows tests to seed a profile directly without disk/Firebase I/O.
  @visibleForTesting
  void setForTest(UserProfile? profile) {
    notifier.value = profile;
  }

  Future<void> _syncPublicProfile(
    String uid,
    UserProfile profile, {
    bool clearPhotoUrl = false,
  }) async {
    try {
      await FirebaseFirestore.instance
          .collection('public_profiles')
          .doc(uid)
          .set({
            if (profile.displayName.trim().isNotEmpty)
              'name': profile.displayName.trim(),
            if (profile.username != null && profile.username!.trim().isNotEmpty)
              'username': profile.username!.trim(),
            if (clearPhotoUrl)
              'photoUrl': FieldValue.delete()
            else if (profile.photoUrl != null &&
                profile.photoUrl!.trim().isNotEmpty)
              'photoUrl': profile.photoUrl!.trim(),
            if (profile.avatarColor != null &&
                profile.avatarColor!.trim().isNotEmpty)
              'avatarColor': profile.avatarColor!.trim().toLowerCase(),
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
    } catch (_) {
      // Best-effort mirror; never blocks profile updates offline.
    }
  }

  Future<void> _mergeUserDoc(String uid, Map<String, dynamic> fields) async {
    try {
      await FirebaseFirestore.instance.collection(_users).doc(uid).set({
        'uid': uid,
        'role': 'citizen',
        ...fields,
      }, SetOptions(merge: true));
    } catch (_) {
      // Local state and SharedPreferences remain updated even if offline.
    }
  }

  Future<SharedPreferences?> _safePrefs() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }
}
