/// Configuration for GitHub release based updates and Shorebird.
///
/// The release feed and repository are fixed constants, so a normal
/// `flutter build apk` needs no `--dart-define` flags.
abstract final class UpdateConfig {
  static const owner = 'SohailDev7';
  static const repo = 'Project-Nagarsathi';

  /// Cloudflare Worker that proxies the releases API, so the phone never hits
  /// GitHub's 60-requests-per-hour-per-IP limit and no token ships in the APK.
  static const proxyUrl =
      'https://nagarsathi-releases.sohailk2064.workers.dev/releases';

  /// Minimum gap between automatic GitHub release checks.
  ///
  /// The public releases API allows 60 requests per hour per IP, and mobile
  /// carriers share IPs across many users, so checking on every resume burns
  /// the quota and earns a 403. Cached responses are reused in between; the
  /// manual "Check for updates" button bypasses this interval.
  static const checkInterval = Duration(minutes: 30);

  /// How long "Later" postpones a non-priority update.
  static const snoozeDuration = Duration(hours: 24);

  static bool get isConfigured =>
      proxyUrl.isNotEmpty || (owner.isNotEmpty && repo.isNotEmpty);

  static Uri get releasesApi => proxyUrl.isNotEmpty
      ? Uri.parse(proxyUrl)
      : Uri.https('api.github.com', '/repos/$owner/$repo/releases');

  static String get releasesUrl => 'https://github.com/$owner/$repo/releases';
}
