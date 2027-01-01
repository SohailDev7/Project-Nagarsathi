# NagarSathi

A Flutter application with a playful green civic authentication flow and in-app
updates (GitHub releases for APKs, Shorebird for Dart-only patches).

## Requirements

- Flutter 3.47.0 or newer (stable channel)
- Dart SDK `^3.13.4`
- Android device/emulator (in-app APK installs are Android-only)
- JDK 17 or newer for Android builds (Android Studio's bundled JDK 25 is supported)

Android builds are verified with Flutter 3.50.0 using Gradle 9.3.1, Android Gradle
Plugin 9.1.1 and Kotlin 2.4.10. These versions meet Flutter 3.50's minimum Android
build requirements.

## Getting started

```sh
flutter pub get
flutter run
```

### Building an APK

```sh
flutter build apk --release
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`. For
smaller per-architecture APKs use `--split-per-abi`.

The Android SDK 34 install on this machine is incomplete and `open_filex`
declares `compileSdk 34`, so `android/build.gradle.kts` bumps plugin modules to
the installed SDK 36 instead of triggering a download. Once SDK 34 is installed
properly (Android Studio SDK Manager), that block can be removed.

## Authentication UI

- Sign in with a single email-or-phone field (the field detects `@` for email and
  digits for phone, showing an inline EMAIL/PHONE badge) plus a password
- **Continue with Google** opens the native Android account picker (Credential
  Manager) and signs in through Firebase Auth. There is no web/browser fallback.
- Compact single-viewport layout: brand and the always-visible **Staff portal**
  entry sit in a pinned top bar, so no auth action needs scrolling on a small phone
- Forgot-password flow that sends a reset link to an email or phone number
- Two-step sign-up: email, password and confirm password (plus terms), then the
  6-digit email OTP
- After the first sign-in the app asks for the full name, a unique username and
  an optional phone number (only the phone can be skipped); the same form appears
  for anyone whose profile is still missing them
- Separate staff sign-in with a work-email/password portal, staff badge and staff
  workspace; staff sign-out returns to the staff login screen
- Shared green theme: vivid lime actions, forest ink and cream paper, bundled
  Geist in 400–900 weights, chunky depth buttons and inputs, springy entrance
  animations, haptics and one-shot confetti (all motion honours reduced-motion)

### Firebase accounts

Citizen sign-up, sign-in and password resets are wired to Firebase:

- `lib/repo/firebase_bootstrap.dart` initializes Firebase once and never
  blocks start-up. If the project is not configured, the app stays in **offline
  demo mode** and the UI behaves exactly as before.
- `lib/repo/auth_service.dart` creates accounts with Firebase Authentication
  and writes a `users/{uid}` profile (`name`, `email`, `phone`, `role: citizen`,
  timestamps) to Cloud Firestore. The post-login profile form adds `username`,
  reserving it in `usernames/{lowercase}` so two citizens cannot share one.
- Sign-in refreshes that profile document; password resets use
  `sendPasswordResetEmail`.
- Citizen passwordless sign-in ("Try another way" → **Sign in with an email
  link**) uses Firebase Authentication email links. The app stores the requested
  email locally and completes the link when it opens on Android.
- Sign-up email verification, email OTP sign-in, Firestore writes, Gmail mail
  and push helpers run on the central Cloudflare Worker in
  `workers/central-worker/` (deployed as `nagarsathi-central`). See
  [`workers/central-worker/README.md`](workers/central-worker/README.md)
  for deployment details.

Configure a project once:

```bash
dart pub global activate flutterfire_cli
flutterfire configure            # writes lib/firebase_options.dart
```

`lib/firebase_options.dart` and `android/app/google-services.json` are
**git-ignored** because they contain the Firebase client API key. Create them
locally with `flutterfire configure`; a fresh clone still builds and runs in
offline demo mode without them. In CI or on another machine, either recreate
both files from secure storage or skip them entirely and pass dart-defines:

```bash
flutter run \
  --dart-define=FIREBASE_API_KEY=... \
  --dart-define=FIREBASE_APP_ID=... \
  --dart-define=FIREBASE_MESSAGING_SENDER_ID=... \
  --dart-define=FIREBASE_PROJECT_ID=...
```

> **API key note:** the key committed earlier is still present in git history.
> Firebase client keys are not secrets by themselves, but restrict yours in
> Google Cloud Console (APIs & Services → Credentials): limit the Android key to
> package `com.softwarica.nagarsathi.projectnagarsathi` plus your signing
> SHA-1/SHA-256, and limit the allowed APIs. Purge the old commits separately if
> you want the string gone from history.

In the Firebase console, enable **Email/Password**, **Email link (passwordless
sign-in)**, and **Phone** under Authentication. Add the Android app's SHA-1 and
SHA-256 fingerprints, and create a Cloud Firestore database. The email-link
flow uses the project's default Firebase Hosting domain
(`nagar-sathi-23080.firebaseapp.com`) and an Android App Link for
`/__/auth/links`; configure the fingerprints for every signing certificate
(debug and release) so Android can verify the link and open the installed app.
Deploy the included rules with
`firebase deploy --only firestore:rules`.

Provision each staff member in the `staff` collection:

```text
staff/{firebaseAuthUid}
  role: "staff"
  active: true
  email: "ward.staff@example.gov.np"
  phone: "+9779841234567"
```

The document ID must be the Firebase Auth UID for email/password staff. Phone
OTP lookup uses the normalized `phone` field, which must include Nepal's `+977`
country code. Staff documents are read-only from the app; create and update
them only from a trusted admin environment.

The email accounts `admin@nagarsathi.app`, `freefuzxcoj2@gmail.com`, `sohail@nagarsathi.app`, and `sohailk2064@outlook.com` are granted super-admin access to ward-officer management by both the staff sign-in flow and Firestore rules. Their Firebase Auth emails must be verified; the rules do not trust a client-side email check alone.

### Citizen profile deletion

The citizen account's **Settings → Account → Delete my profile** action starts
deletion (staff and super admins do not see it). Deletion requires explicit
confirmation and fresh password or SMS verification. Citizens
who signed in with Google or Facebook verify with that same linked account.
The server removes the private profile and credentials, anonymizes public
contributions, revokes sessions, and sends a final email when an email address
is available. Interrupted cleanup and email delivery are retried hourly.

The Firestore rules/indexes and the central worker's retention schedule must be
deployed before this workflow is available in a live build. See the
[central worker README](workers/central-worker/README.md) for the deployment steps.

### Google sign-in

Across Authentication → Sign-in method, enable **Google**. It opens the built-in
Android account picker; the app never redirects to a browser.

Register the Android signing certificates so Google can verify the app. Under
Project settings → Your apps (Android, package
`com.softwarica.nagarsathi.projectnagarsathi`), these fingerprints are
registered for this machine's debug keystore (`~/.android/debug.keystore`):

- SHA-1: `30:12:DA:D5:57:4F:BA:63:9F:54:DA:3F:83:01:63:81:FE:7A:97:40`
- SHA-256: `4F:56:ED:23:9B:1E:22:99:C4:26:9B:3C:8E:8C:C0:74:B7:04:AB:2E:8B:6A:68:23:B6:E3:47:95:A2:2F:2C:F1`

These older debug fingerprints are also registered, so existing debug and
release builds signed with that keystore keep working:

- SHA-1: `62:57:33:C5:36:43:6D:DF:12:A1:74:43:A6:23:36:8A:F6:5E:AE:09`
- SHA-256: `D8:08:F2:F2:8D:B7:CB:40:76:4C:65:9B:F4:90:9A:15:DD:90:54:4D:62:CC:D5:C7:F1:0C:64:F1:32:AC:78:B2`

If `~/.android/debug.keystore` is regenerated again, register the new
fingerprints before testing Google sign-in. Add your release keystore's
fingerprints too before shipping. After enabling
Google, re-run `flutterfire configure` (or re-download `google-services.json`
into `android/app/`, where it stays git-ignored) so the file contains a web
OAuth client (`client_type: 3`) next to the Android client. If you keep the JSON
outside the app, pass the Web client ID with
`--dart-define=GOOGLE_SERVER_CLIENT_ID=...` instead.

### Facebook sign-in

The citizen login uses `flutter_facebook_auth` (native Facebook SDK) and then
`FacebookAuthProvider` in Firebase Auth, so the **Facebook** provider must be
enabled under Authentication → Sign-in method with this app's ID
(`1195903589782570`) and token.

Facebook authenticates the app by the hash of the certificate that signed the
APK, and only the *native* flow checks it — which is why a login can pass in an
emulator (no Facebook app installed, so the SDK falls back to the web dialog)
and fail on phones that have the Facebook app. For this machine's debug keystore:

- Key hash: `h3ZEzGxpLkghUCZMqpOiBZfzVrY=`

Regenerate it (and add a release/Play App Signing hash before shipping) with:

```bash
keytool -exportcert -alias androiddebugkey -keystore ~/.android/debug.keystore \
  -storepass android -keypass android | openssl sha1 -binary | openssl base64
```

Add the values in the Meta app dashboard under Settings → Basic → Android
platform, then confirm the app is **Live** (or the Facebook account is on the
app's developer team): a Development-mode app only lets admins, developers and
testers sign in, on any device. `AndroidManifest.xml` also declares the
`com.facebook.katana.provider.PlatformProvider` visibility entry required by
Android 11+ before the app may hand off to the installed Facebook app.

### Location & ward

The citizen home asks for location permission once, reverse geocodes the fix
with the device geocoder (`geolocator` + `geocoding`) and asks the citizen to
confirm the result:

> Are you from **KMC WARD -16?**

Tapping **Yes, that's me** saves the confirmed ward on their profile:

```text
users/{uid}
  location: { latitude, longitude, municipality, ward }
```

The label uses the municipality initials (`Kathmandu Metropolitan City` →
`KMC`), and the saved value is reused on every later launch. Detection runs
once per install; afterwards the pill only detects when tapped, so a citizen who
declined is not prompted on every launch.

If the geocoder cannot read a ward (common for Nepali addresses), a **Choose your
ward** sheet opens: pick KMC (1–32) or LMC (1–29), tap the ward and save. The
same sheet opens from "Not quite" in the confirmation dialog and by tapping the
ward line on the profile screen. A hand-picked ward is stored with
`source: 'manual'`; it keeps a real GPS fix when one exists and otherwise uses
the municipality centre as a placeholder. Android needs the
`ACCESS_COARSE_LOCATION` and `ACCESS_FINE_LOCATION` permissions declared in
`android/app/src/main/AndroidManifest.xml`; the system prompt is shown at
runtime.


### Avatar, profile sharing & email verification

Citizens can use a photo or an avatar colour. A cropped photo is saved on the
device (so it shows instantly and offline) and uploaded to Cloudinary; the
returned CDN URL is stored as `users/{uid}.photoUrl` and cached in
SharedPreferences, so the photo follows the account to other devices.
`lib/repo/cloudinary_service.dart` uploads through an **unsigned upload
preset** — an API secret must never ship in the app. Configure it with:

```text
flutter run --dart-define=CLOUDINARY_CLOUD_NAME=your-cloud \
            --dart-define=CLOUDINARY_UPLOAD_PRESET=nagarsathi-avatars \
            --dart-define=CLOUDINARY_REPORTS_UPLOAD_PRESET=nagarsathi-reports
```

Create the preset as unsigned in Cloudinary and allow the `nagarsathi/avatars`
folder. Without those values photos stay on the device. Removing a photo
clears `photoUrl`; the CDN asset itself is left in place.

Before a profile photo is saved or uploaded, `AvatarModerationService` sends the
cropped image to the moderation worker (`POST /avatar-check`), which asks Gemini
vision if it clearly shows a real person. A photo with no person is not saved:
the old avatar stays, and the app shows a message that it is not an appropriate
profile picture. If the check cannot run (offline, signed out or no AI key), the
photo is allowed and the check is skipped.

### Report photos

Report photos use their own unsigned preset, `nagarsathi-reports` (asset folder
`nagarsathi/reports`), so the two upload paths can be limited and revoked
independently. `CloudinaryService.uploadReportPhoto` returns a
`CloudinaryPhoto` containing:

- `url` — the photo capped at 1600 px wide (`c_limit,w_1600,q_auto,f_auto`)
- `thumbnailUrl` — a `480×320` crop for feed cards
- `publicId` — used by the trusted backend to delete the asset

Store the URLs on the report (`photos: [url, …]`) instead of uploading the bytes
to Firestore, and keep `publicId` alongside them when the report form is built.
Unsigned presets can only create assets; deletes belong in `workers/central-worker` with
the API key/secret, never in the app.

The avatar colour (`avatarColor`, one of `forest`, `lime`, `teal`, `sky`, `sun`,
`rose`, `plum`, `slate`) is only offered while there is no photo, and renders
the initials preview through `lib/widgets/ns_citizen_avatar.dart` on the home
header, profile header and account sheet.

**Share profile** opens the native share sheet (`share_plus`) with a public
link:

```text
https://nagarsathi-central.sohailk2064.workers.dev/u/{username}
```

The central worker serves that page from `users/{usernameLower}` and shows only the
display name, handle and confirmed ward. Existing links keep working without
the app installed.

Email verification is enforced before a citizen reaches the app. After an OTP
sign-in the app asks the worker to stamp `emailVerified` on the Firebase
account (`POST /mark-email-verified`, authenticated with the ID token). Anyone
who signed in with a password but never verified sees
`NsEmailVerificationGate`: it sends a 6-digit code to the account email, checks
it with the same central worker, then refreshes the gate. Google and Facebook
sign-ins and phone-only accounts are not gated. The worker mirrors the flag to
`users/{uid}.emailVerified`.


## Updates

The app has two independent update channels.

### 1. GitHub release updates (full APK)

`lib/repo/update_service.dart` reads the public releases of
`SohailDev7/Project-Nagarsathi` and compares the newest release tag with
`version` + `build number` from `pubspec.yaml`.

Behaviour:

| Situation | Result |
| --- | --- |
| Normal release | Dialog with **Later** (snoozes 24h) and **Update** (download + install) |
| Tag ends in `-priority` or `+priority` | Blocking dialog with only **Update now**; back button and outside taps do nothing |
| Tapping outside / pressing back on a normal update | Dialog closes, no snooze is stored |

- Checks run on startup and when the app returns to the foreground.
- Automatic checks are throttled to once every 30 minutes (`UpdateConfig.checkInterval`).
- Only non-draft, non-prerelease releases that contain a `.apk` asset are considered.
- The APK is downloaded to the temp directory and handed to the Android package
  installer via `open_filex`; the first install requires the user to allow
  **Install unknown apps** for NagarSathi.

#### Tag format

```
v1.2.3            major.minor.patch
1.2.3+4           optional build number
v1.2.3-priority   optional priority/forced-update marker
v1.2.3+4+priority
```

Anything else (e.g. `v1.2`, `v1.2.3-beta`) is ignored so a stray tag cannot
trigger a bogus update prompt.

#### Publishing a release

1. Bump `version` in `pubspec.yaml` (for example `1.1.0+2`). Keep the version
   part identical to the release tag — the app compares its own `versionName`
   against the tag, so an APK built as `1.0.0` will keep offering `v1.0.1`
   forever, even after it is installed.
2. Build the APK:

   ```sh
   flutter build apk --release
   ```

3. Create a GitHub release using a tag that follows the format above and attach
   `build/app/outputs/flutter-apk/app-release.apk` (rename it with `.apk`).
4. For a forced update, suffix the tag with `-priority`.

The release body is shown in the dialog under "What's new". To change it, edit
the release description on GitHub — no new build is needed, the app reads it
from the API. Keep it short; the dialog shows the first few lines.

The app validates a downloaded file (size and ZIP/APK signature) before opening
the installer. A corrupted or partial download is rejected with a retry prompt
instead of Android's "There was a problem parsing the package" error.

#### Update notifications

Publishing a GitHub release runs `.github/workflows/release-notify.yml`, which
signs the release payload and posts it to `workers/push-worker` at
`/release-webhook`. The worker broadcasts one data-only `github_release` message
to the `app_updates` FCM topic, so a closed app shows the update notification in
the tray. The first time the app sees a release it also stores it in the in-app
bell and skips duplicates per version. The secret on both sides is
`RELEASE_WEBHOOK_SECRET`; the Worker URL is stored in the
`FIREBASE_RELEASE_WEBHOOK_URL` GitHub secret.

The update sheet shows "What's new" as swipeable cards (swipe left or right,
or tap the page dots), with the release highlights parsed from the GitHub
release notes.

#### Background download

`lib/repo/background_update_service.dart` registers a WorkManager periodic
task (every six hours, on any connection with the battery not low) that checks
GitHub and downloads the APK while the app is closed. The next time the app
opens, the update dialog finds the finished file and shows **Install update**
instead of a download. Android's Doze mode and OEM battery savers make the
timing best-effort, so the in-app download stays as the fallback.

#### Signing

Android only installs an APK signed with the same key as the installed build. The
default template uses debug signing, which is fine for local testing but will
block updates for users who installed a release-signed build (and vice versa).
Configure a stable release keystore in `android/app/build.gradle.kts` before
shipping.

#### Release feed proxy

The app reads releases through the Cloudflare Worker in
`workers/release-proxy-worker/`, which keeps the GitHub token server-side and caches the
list at the edge, so phones never hit GitHub's 60-requests-per-hour-per-IP limit
(see that folder's README for deploy steps). The feed URL is built into the
app (`lib/constants/update_config.dart`), so a normal `flutter build apk
--release` needs no extra flags.

Don't ship a token in the APK: GitHub's Terms of Service forbid sharing a token
to exceed rate limits. Put `GITHUB_TOKEN` on the Worker with
`npx wrangler secret put GITHUB_TOKEN`.

### 2. Shorebird over-the-air patches

`lib/repo/shorebird_service.dart` wraps `shorebird_code_push` and runs on
startup. When a patch is downloaded the app shows a snackbar asking the user to
restart; the patch then applies on the next launch.

Patches only work in builds produced by the Shorebird CLI. In debug builds or
normal `flutter build apk` output the updater reports `unavailable` and the check
is skipped silently.

One-time setup (requires a Shorebird account):

```sh
shorebird login
shorebird init
```

`shorebird init` writes `shorebird.yaml` with the app id used to fetch patches.
Commit that file.

Shipping a release and its patches:

```sh
shorebird release android
shorebird patch android
```

Patches only carry Dart/asset changes. Anything touching native code, plugins or
the app version needs a new `shorebird release android` plus a GitHub release.

## Checks

```sh
flutter analyze
flutter test --no-pub
```

Tests live in feature folders under `test/` (`auth/`, `home/`, `feed/`,
`reports/`, `ward/`, `profile/`, `notifications/`, `admin/`, `core/`).
`test/manual/` holds screenshot and contrast-audit tests. They are tagged
`manual` and skipped in the normal run. Run them when you change visuals:

```sh
flutter test --run-skipped -t manual test/manual
```

Worker tests:

```sh
cd workers/central-worker && npm test
cd workers/ai-worker && npm test
cd workers/moderation-worker && npm test
cd workers/push-worker && npm test
```

## Project structure

```
lib/main.dart                      App entry point and root widget
lib/constants/                     Theme, strings, helpers and build config
lib/constants/update_config.dart   GitHub repo, intervals and overrides
lib/model/app_update.dart          Release tag parsing, priority detection
lib/repo/                          Firebase, GitHub release and patch services
lib/view/                          Login, sign up, home, staff and feed screens
lib/viewmodel/                     Screen state and business logic
lib/widgets/                       Shared inputs, buttons, cards and dialogs
test/                         Flutter tests, grouped by feature folder
test/core/smoke_test.dart     Auth flow smoke test
test/auth/staff_auth_test.dart Staff navigation, validation and sign-out tests
test/core/update_version_test.dart Release tag parsing tests
test/manual/                  Screenshot and visual audit tests (tag: manual)
```
