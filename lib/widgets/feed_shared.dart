import '../constants/app_strings.dart';
import '../model/citizen_avatar.dart';
import '../model/civic_report.dart';
import '../model/user_profile.dart';
import '../model/ward_triage_decision.dart';
import '../constants/app_theme.dart';

import 'package:material_ui/material_ui.dart';

/// The author details a feed card shows, already resolved from the report and
/// the signed-in citizen's live profile.
class FeedAuthor {
  const FeedAuthor({
    required this.displayName,
    required this.handle,
    required this.avatarProfile,
    required this.avatarColor,
  });

  final String displayName;
  final String? handle;
  final UserProfile avatarProfile;
  final CitizenAvatarColor avatarColor;

  /// The name a comment thread writes in front of a comment body.
  String get captionName => handle ?? displayName;
}

/// Prefers the live profile for your own reports, then the details stored on
/// the report itself.
FeedAuthor resolveFeedAuthor(
  SubmittedReport report,
  bool isMine,
  UserProfile? liveProfile,
  AppStrings strings,
) {
  // US-35: an anonymous report shows only the generic label, never the
  // citizen's name, handle, photo or avatar colour.
  if (report.isAnonymous) {
    final label = strings.feedAnonymousCitizen;
    return FeedAuthor(
      displayName: label,
      handle: null,
      avatarColor: feedDeterministicColor(report.id),
      avatarProfile: UserProfile(
        uid: report.id,
        displayName: label,
      ),
    );
  }
  final name =
      (isMine &&
              liveProfile != null &&
              liveProfile.displayName.trim().isNotEmpty
          ? liveProfile.displayName.trim()
          : report.authorName?.trim()) ??
      '';
  final usernameRaw =
      (isMine &&
              liveProfile?.username != null &&
              liveProfile!.username!.trim().isNotEmpty
          ? liveProfile.username!.trim()
          : report.authorUsername?.trim()) ??
      '';
  final handle = usernameRaw.isEmpty
      ? null
      : (usernameRaw.startsWith('@') ? usernameRaw : '@$usernameRaw');

  final displayName = name.isNotEmpty
      ? name
      : (handle ?? (isMine ? strings.feedYou : strings.feedCitizen));

  final colorKey = isMine && liveProfile?.avatarColor != null
      ? liveProfile!.avatarColor
      : report.authorAvatarColor;
  final avatarColor = colorKey != null
      ? CitizenAvatarColor.fromKey(colorKey)
      : feedDeterministicColor(report.reporterId ?? report.id);

  final photoUrl = isMine && liveProfile != null
      ? liveProfile.photoUrl
      : report.authorPhotoUrl;
  final localPhotoPath = isMine && liveProfile != null
      ? liveProfile.localPhotoPath
      : null;

  return FeedAuthor(
    displayName: displayName,
    handle: handle,
    avatarColor: avatarColor,
    avatarProfile: UserProfile(
      uid: report.reporterId ?? report.id,
      displayName: name.isNotEmpty ? name : displayName,
      username: usernameRaw.isEmpty ? null : usernameRaw,
      photoUrl: photoUrl,
      localPhotoPath: localPhotoPath,
    ),
  );
}

/// Stable avatar colour for a citizen without a saved one.
CitizenAvatarColor feedDeterministicColor(String seed) {
  var hash = 0;
  for (final code in seed.codeUnits) {
    hash = (hash * 31 + code) & 0x7fffffff;
  }
  return CitizenAvatarColor.values[hash % CitizenAvatarColor.values.length];
}

/// Status name plus the dot colour that goes with it.
(String, Color) feedStatusStyle(
  String status,
  AppStrings strings,
  NsColors tokens,
) {
  return switch (status) {
    SubmittedReport.statusPending => (
      strings.reportStatusPending,
      tokens.muted,
    ),
    SubmittedReport.statusUnderReview => (
      strings.reportStatusUnderReview,
      AppColors.sky,
    ),
    SubmittedReport.statusAssigned => (
      strings.reportStatusAssigned,
      AppColors.sun,
    ),
    SubmittedReport.statusAccepted => (
      strings.reportStatusAccepted,
      tokens.accentText,
    ),
    SubmittedReport.statusResolvedPending => (
      'Awaiting approval',
      AppColors.sky,
    ),
    SubmittedReport.statusResolved => (
      strings.reportStatusResolved,
      tokens.accentText,
    ),
    SubmittedReport.statusDisputed => (
      strings.reportStatusDisputed,
      AppColors.error,
    ),
    SubmittedReport.statusRejected => (
      strings.reportStatusRejected,
      AppColors.error,
    ),
    SubmittedReport.statusCancelled => (
      strings.reportStatusCancelled,
      tokens.muted,
    ),
    _ => (strings.reportStatusSubmitted, AppColors.sun),
  };
}

/// The rejection wording a feed card and report sheet show: the official
/// reason label plus the note the ward added, or the official citizen message
/// when there is no note. Null unless the ward rejected the report.
({String label, String detail})? feedRejectionInfo(SubmittedReport report) {
  if (!report.isRejected) return null;
  final reason = TriageRejectionReason.tryFromWire(report.rejectionReason);
  final note = report.rejectionNote?.trim() ?? '';
  final detail = note.isNotEmpty ? note : (reason?.citizenMessage ?? '');
  return (label: reason?.label ?? 'No reason recorded', detail: detail);
}

/// "Just now", "10m ago", a day count, then a plain date.
String feedRelativeTime(DateTime createdAt, AppStrings strings) {
  final diff = DateTime.now().difference(createdAt.toLocal());
  if (diff.inMinutes < 1) return strings.feedJustNow;
  if (diff.inMinutes < 60) return strings.feedMinutesAgo(diff.inMinutes);
  if (diff.inHours < 24) return strings.feedHoursAgo(diff.inHours);
  if (diff.inDays < 7) return strings.feedDaysAgo(diff.inDays);
  final local = createdAt.toLocal();
  return '${local.day}/${local.month}/${local.year}';
}
