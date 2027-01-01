# NagarSathi central worker (`nagarsathi-central`)

This is the **central backend** of NagarSathi, in `workers/central-worker` and
deployed as `nagarsathi-central`. It used to be called `otp-worker` because
email OTP sign-in was its first job.

The central worker owns:

- the Firebase service account: Firestore reads/writes and Firebase Auth admin;
- Gmail mail delivery through the Apps Script endpoint (`sendMail`);
- push/FCM helpers used for report notifications;
- email OTP sign-in, staff/citizen admin, data export, public profile and
  report pages, report edit/withdraw/delete, AI photo classification and report
  moderation.

New workers that need Firestore, Gmail or push should call the central worker,
or add their endpoint here, instead of keeping another copy of the Firebase or
Gmail secrets. The AI-only helpers `workers/ai-worker` and
`workers/moderation-worker` hold just `GEMINI_API_KEY` / `GROQ_API_KEY`, and the
central worker calls them.

Some names keep the old "otp" wording for compatibility: the D1 database
`nagarsathi-otp`, the `OTP_PEPPER` secret, and the `/request-email-otp` style
endpoint paths.

## Endpoints

| Endpoint | Body | Response |
| --- | --- | --- |
| `POST /request-email-otp` | `{ "email": "..." }` | `{ expiresInSeconds, remainingResends }` |
| `POST /verify-email-otp` | `{ "email": "...", "otp": "123456" }` | `{ verified: true, token, verificationToken }` |
| `POST /admin/delete-staff-account` | `{ "uid"?, "email"? }` | `{ deleted, uid }` |
| `POST /admin/send-staff-invite` | `{ "email", "name", "ward", "tempPassword" }` | `{ sent: true }` |
| `POST /delete-citizen-profile` | `{ "confirm": true, "immediate"?: true }` | `{ status: "deactivated" \| "deleted", deleteAt, emailStatus }` |
| `POST /cancel-citizen-deletion` | `{ "confirm": true }` | `{ status: "active" }` |
| `POST /request-data-export` | `Authorization: Bearer <firebaseIdToken>`, `{ "locale": "en\|ne" }` | `{ exportId, status, email, formats, reportCount, commentCount, requestedAt, expiresAt, deliverySlaMinutes: 15 }`. `status` is `sent` when the email went out, or `processing` when it was queued for the 5-minute delivery retry. |
| `GET /data-export/download?token=...` | Encrypted AES-256-GCM token (`&format=zip\|json\|pdf`) | Encrypted-at-rest ZIP (JSON + PDF), JSON, or PDF download; expires in 48 hours |
| `POST /reports/edit` | `Authorization: Bearer <firebaseIdToken>`, `{ "reportId", "category", "description", "photos": [{ "url", "thumbnailUrl" }] }` | `{ report: { id, status, revision, updatedAt, photoUrls, photoThumbnails } }` |
| `POST /reports/notify` | `Authorization: Bearer <firebaseIdToken>`, `{ "reportId", "notify": true \| false }` | `{ reportId, watching }` — "Notify me": turns progress notifications on or off for any report by writing or removing `reports/{id}/watchers/{uid}`. |
| `POST /reports/withdraw` | `Authorization: Bearer <firebaseIdToken>`, `{ "reportId", "reason"? }` | `{ report: { id, status: "cancelled", revision, updatedAt, cancellationReason } }` |
| `POST /reports/reopen` | `Authorization: Bearer <firebaseIdToken>`, `{ "reportId", "explanation", "photo": { "url", "thumbnailUrl" } }` | `{ report: { id, status: "disputed", revision, updatedAt, reopenPhotos, reopenExplanation, reopenedAt, reopenCount } }` — US-41: the author re-opens a resolved report inside the re-open window (testing: 10 minutes after `resolvedAt`). |
| `POST /ai/classify-issue` | `Authorization: Bearer <firebaseIdToken>`, `{ "image": "<base64 JPEG>", "mimeType": "image/jpeg", "language": "en\|ne", "categories": [{ "key", "label" }] }` | `{ category, confidence, severity, provider, latencyMs }`, or `{ unclear: true, reason }` when the photo cannot be classified — the app then keeps manual selection. Needs `GEMINI_API_KEY` and/or `GROQ_API_KEY`; without a key it answers `503` and the app continues. |
| `POST /reports/delete-media` | `Authorization: Bearer <firebaseIdToken>`, `{ "urls": ["https://res.cloudinary.com/..."] }` | `{ deleted, failed }` — destroys report photos/clips that no report references any more (a replaced picture, or uploads from a filing that never saved). Only the citizen who filed the report may remove its media. Needs `CLOUDINARY_CLOUD_NAME`, `CLOUDINARY_API_KEY` and `CLOUDINARY_API_SECRET`; without them it answers 503 and the app carries on. |
| `POST /anonymous/identity` | `Authorization: Bearer <firebaseIdToken>`, `{ "kind": "report\|comment\|owner", "id", "reportId"? }` | `{ identityCipher, identityTag }` for an anonymous report or comment, or `{ identityTag }` for `owner`. `identityCipher` is AES-256-GCM ciphertext bound to the document path; `identityTag` is a keyed HMAC of the UID. |
| `POST /anonymous/reveal` | Super-admin `Authorization: Bearer <firebaseIdToken>`, `{ "kind": "report\|comment", "id", "reportId"? }` | `{ identity }` — decrypts the anonymous identity for an abuse audit. The reveal is logged with the admin UID. |
| `POST /comments/delete` | `Authorization: Bearer <firebaseIdToken>`, `{ "reportId", "commentId" }` | `{ deleted: true }` — removes the caller's own comment. Anonymous comments are checked by `identityTag`; plain comments by `authorId`. |
| `GET /u/{username}` | none — public page | Shareable citizen profile: avatar photo (or initials), display name, handle, ward, verified badge and reports filed, plus Open Graph tags so the photo and name show in link previews. Deactivated or deleted accounts answer as not found. |
| `POST /moderation/duplicate-scan/start` | verified super-admin / active staff manager | `Authorization: Bearer <firebaseIdToken>` | Clears the old scan and starts a new batch duplicate scan of every report. Returns `{ scan }`. |
| `POST /moderation/duplicate-scan/step` | verified super-admin / active staff manager | `Authorization: Bearer <firebaseIdToken>` | Runs one small batch: pages Firestore, pre-filters same category + ward text in D1, sends only likely pairs to the moderation worker, stores confident pairs in D1, and returns `{ scan, openCount }`. Repeat until `scan.status` is `done`. |
| `POST /moderation/duplicate-scan/status` | verified super-admin / active staff manager | `Authorization: Bearer <firebaseIdToken>` | Returns `{ scan, pairs, openCount }`; `pairs` are the open duplicate pairs (max 100) for review. |
| `POST /moderation/duplicate-pair/resolve` | verified super-admin / active staff manager | `Authorization: Bearer <firebaseIdToken>`, `{ "pairId", "outcome": "merged" \| "dismissed" }` | Removes a scanned pair from the review list after a merge or when it is not a duplicate. |
| `POST /moderation/duplicate-candidates` | verified super-admin / active staff manager | `Authorization: Bearer <firebaseIdToken>`, `{ "reportId": "..." }` | Reads the report and recent candidates, sends compact text to the moderation worker, and returns `{ matches: [{ reportId, trackingCode, confidence, reason, description, category, ward, createdAt, status, upvoteCount, likeCount }], provider, candidatesChecked }`. |
| `POST /moderation/merge-duplicate` | verified super-admin / active staff manager | `{ "primaryReportId", "duplicateReportId" }` | Links a duplicate to the primary master report: adds upvotes and supporters, copies comments into the primary thread, hides the duplicate (`mergedInto`). |
| `POST /moderation/merge-group` | verified super-admin / active staff manager | `{ "primaryReportId", "duplicateReportIds": [ ... ] }` | Merges many duplicates into one master in one request (max 50). Returns `{ primary, mergedReportIds, mergedCount, failed }`. |
| `POST /moderation/flag-spam` | verified super-admin / active staff manager | `{ "reportId", "reason": "spam" \| "false" \| "abusive", "note"? }` | Hides the report at once and starts a 7-day hold (`holdUntil`). Writes a warning with the delete date to the author's in-app notifications and emails the same warning. A second flag on the same report is blocked. |
| `POST /moderation/dispute-flag` | report author | `{ "reportId", "reason": "not_spam" \| "wrong_photo" \| "already_fixed" \| "other", "message"? }` | Marks the flag dispute as `pending`. One dispute per flag, then one appeal after an `upheld` decision. Each window is 7 days. A pending dispute pauses the hold. |
| `POST /moderation/resolve-dispute` | verified super-admin / active staff manager | `{ "reportId", "decision": "restore" \| "uphold", "reason", "note"? }` | Restores the report or upholds the flag. `reason` is required (`valid_report`, `wrong_flag`, `still_spam`, `still_false`, `still_abusive`, `insufficient_evidence`). The author gets the reason, the note and the outcome. |
| `POST /moderation/history` | verified super-admin / active staff manager | `{}` | Returns `{ entries }` from `moderation_logs`, newest first (max 200). |
| `POST /moderation/undo-restore` | verified super-admin / active staff manager | `{ "reportId", "note"? }` | Puts a restored report back on a 7-day hold and logs `undo_restore`. |

A cron sweep (`processHolds`, runs with the central worker cron) sends one reminder at day 6 and deletes the report at day 7. It first removes the Cloudinary media (photos, clips and voice notes), then deletes the report and its comments. If Cloudinary media delete fails, the report stays and the next cron run retries it. A pending dispute pauses the delete, and a withdrawn report cancels its hold.

The two `/admin/*` endpoints require an `Authorization: Bearer <Firebase ID token>`
header from a verified super-admin (or an active staff manager) and are used by
the Ward Officer Management screen.

`/anonymous/identity` implements US-35. An anonymous report or comment stores
no name, phone, email or UID. It keeps `identityCipher` (AES-256-GCM over the
identity, keyed by `ANONYMOUS_IDENTITY_KEY`, falling back to
`EXPORT_ENCRYPTION_KEY` or `OTP_PEPPER`) and `identityTag` (HMAC-SHA256 of the
UID). Backend ownership checks, account deletion and data export use the tag;
abuse auditing uses `/anonymous/reveal`, which only a super admin may call.

`/reports/reopen` implements US-41. The author adds a fresh photo and an explanation inside the re-open window after the ward resolved the report. The window is measured on the stored `resolvedAt` (48 hours; change `REOPEN_WINDOW_HOURS` in `src/report_edits.js` and `SubmittedReport.reopenWindow` in the app together). The report changes to `disputed` so it returns to the ward officer's priority queue with the new photo and explanation attached.

`/reports/edit` and `/reports/withdraw` implement US-19. Firestore rules refuse
every client update of `reports`, so these endpoints are the only way an author
can revise or withdraw a filing. Each one derives the citizen from a verified
ID token, reads the stored report, and refuses the change unless the caller is
the reporter and the status is still `reported` (the ward has not accepted it).
The write is committed with the document's `updateTime` as a precondition, so a
ward transition that lands mid-request answers `409` instead of being
overwritten; the revision is incremented and `updatedAt` is a server timestamp.
Category and desk are resolved on the server, and photos must be HTTPS
Cloudinary delivery URLs (at most five).

`/request-data-export` builds the JSON + PDF bundle, encrypts it at rest in
`data_exports`, and emails the download link to the citizen's registered
address immediately. If the mail provider is down the row stays queued and the
`*/5 * * * *` cron retries it, so the link still lands inside the 15-minute
delivery promise; a row that misses that window is discarded. The table and
its indexes are created on first use, so a database that predates this feature
cannot make the endpoint fail with a non-JSON 500.

`/delete-citizen-profile` performs the US-13 profile deletion. It needs the
service account secret (`FIREBASE_SERVICE_ACCOUNT`) and the citizen's freshly
verified ID token: the app reauthenticates first, then sends the token. The
worker derives the account from that token and refuses staff/administrator
accounts.

Confirming now **deactivates** the account instead of removing it:

- `users/{uid}` gets `deletionStatus: "deactivated"`,
  `deletionRequestedAt` and `deletionScheduledFor` (epoch milliseconds). The app
  reads those fields on sign-in and shows the deletion notice, so the citizen is
  told about the deletion and can keep the account.
- A `citizen_deletions` row holds the 30-day deadline and the confirmation
  address. The worker emails the date once and drops the address from D1.
- The account keeps working and can sign in during the window.
  `POST /cancel-citizen-deletion` sets the row to `cancelled` and the profile
  back to `active`, which the dialog's "Keep my account" option calls.
- When the deadline passes, the hourly cron (or `immediate: true` in the
  request) runs the final purge: disable and revoke, anonymize reports and
  comments, delete the `users/{uid}` document tree, remove the Firebase OTP
  challenge and the Auth account. A failed purge stays queued and is retried
  every hour.

The worker creates `citizen_deletions` and its index on first use
(`CREATE TABLE IF NOT EXISTS`), so a database whose schema predates this
endpoint cannot fail the request with a missing table. Cloud Functions were not used because
the Firebase project is on the Spark plan, which cannot deploy them. `delete-staff-account` removes the Firebase
Auth account so an email can be reused after an officer is deleted;
`send-staff-invite` emails the officer their temporary password through the
Gmail Apps Script endpoint.

`token` is the Firebase custom token. It is `null` when the worker has no
service account configured — the code is still verified, but the app cannot
open a session from it and falls back to the password/reset message.

## First-time setup

1. **Create the D1 database** (already configured in `wrangler.toml`):

   ```bash
   npx wrangler d1 create nagarsathi-otp
   npx wrangler d1 execute nagarsathi-otp --remote --file=schema.sql
   ```

2. **Apply the schema** (creates `citizen_deletions` as well):

   ```bash
   npm run d1:init
   ```

3. **Set the existing secrets**: `OTP_PEPPER`, `GMAIL_MAIL_ENDPOINT`,
   `GMAIL_MAIL_SECRET`. `GMAIL_MAIL_ENDPOINT` is the deployed Google Apps
   Script web app built from [`gmail_apps_script.js`](gmail_apps_script.js), and
   `GMAIL_MAIL_SECRET` is that script's `MAIL_API_KEY`.

   ```bash
   npx wrangler secret put OTP_PEPPER
   npx wrangler secret put GMAIL_MAIL_ENDPOINT
   npx wrangler secret put GMAIL_MAIL_SECRET
   ```

4. **Create a Firebase service account key**

   Firebase console → Project settings → **Service accounts** → *Generate new
   private key*. Download the JSON file.

   Store the whole JSON (it includes `project_id`, `client_email` and
   `private_key`) as a single secret:

   ```bash
   npx wrangler secret put FIREBASE_SERVICE_ACCOUNT
   # paste the JSON file contents when prompted
   ```

   Alternatively set the three parts separately:

   ```bash
   npx wrangler secret put FIREBASE_PROJECT_ID
   npx wrangler secret put FIREBASE_CLIENT_EMAIL
   npx wrangler secret put FIREBASE_PRIVATE_KEY   # paste with \n escapes intact
   ```

5. **Allow the worker to delete removed report photos (optional)**

   Cloudinary only destroys an asset with a signed request, so the API secret
   stays on the worker. Create a key pair in the Cloudinary console → *API
   Keys*:

   ```bash
   npx wrangler secret put CLOUDINARY_CLOUD_NAME   # e.g. dci0jcm2v
   npx wrangler secret put CLOUDINARY_API_KEY
   npx wrangler secret put CLOUDINARY_API_SECRET
   ```

   With these set, `POST /reports/delete-media` removes report photos and clips
   the app no longer references. Without them the endpoint answers 503 and the
   app leaves the asset on the CDN, which the report flow tolerates.

6. **Deploy**

   ```bash
   npx wrangler deploy
   ```

   The app already calls `https://nagarsathi-central.sohailk2064.workers.dev`
   by default, so a normal `flutter build apk` needs no `--dart-define` flags.
   `CENTRAL_WORKER_URL` still overrides it for tests or a different host.

   > If you are moving from the old `nagarsathi-otp` Worker, Cloudflare treats
   > the new name as a new Worker. Set all secrets again on
   > `nagarsathi-central` after the first deploy.

## Report moderation

Report moderation runs on this worker so it reuses the existing
`FIREBASE_SERVICE_ACCOUNT` and `GMAIL_MAIL_ENDPOINT` + `GMAIL_MAIL_SECRET`
secrets. No new secrets are needed here.

`findDuplicateCandidates` sends compact report text to the moderation worker at
`MODERATION_WORKER_URL` (set in `wrangler.toml`, default
`https://nagarsathi-moderation.sohailk2064.workers.dev`) with the caller's
Firebase ID token. That worker holds only `GEMINI_API_KEY` and/or
`GROQ_API_KEY`. See [`workers/moderation-worker/README.md`](../moderation-worker/README.md).

## AI photo suggestions (US-24)

`POST /ai/classify-issue` powers Smart Capture: the report wizard sends one
photo and the list of categories the citizen can actually pick, and gets back
the closest category, a confidence and a severity, which pre-fill the form.

- **The keys never reach the app.** Set them once:

  ```bash
  npx wrangler secret put GEMINI_API_KEY
  npx wrangler secret put GROQ_API_KEY   # optional, used when Gemini fails
  ```

  For local `wrangler dev` runs put the same names in `.dev.vars` (git-ignored).
- Providers are tried in the order they are configured: Gemini
  `gemini-3.5-flash-lite` (measured 1.1–1.6 s for a 217 KB photo), then Groq's
  `qwen/qwen3.8-27b` (0.7–0.9 s, but its free tier rate-limits image requests
  quickly, so it only covers a Gemini failure). A provider that errors or
  exceeds 2.5 s falls through to the next; if none answers the endpoint still
  returns `200` with `{ "unclear": true, "reason": "unavailable" }` so the
  wizard just keeps manual selection. Add a provider in `providerList()` in
  `src/ai_classify.js`.
- Google retires model names: `gemini-2.5-flash` and Groq's
  `llama-4-scout` both answer `404` now. If suggestions stop working, check the
  model ids against `GET /v1beta/models` (Gemini) and `GET /openai/v1/models`
  (Groq) before changing anything else.
- Answers are validated before they leave the worker: the category must be one
  of the keys the app sent, the confidence must be at least `0.55`, and the
  severity one of `low | medium | high | critical`. An invented category, an
  unclear photo or a low-confidence guess returns `unclear` instead of a bad
  pre-fill.
- Each citizen is metered in D1 (`ai_classify_calls`, created on first use) at
  20 scans an hour, so a modified client cannot spend the project's credits.
  Photos are never stored or logged; only the call's uid and time are kept.

## How sign-in works

1. The app asks the worker to email a code.
2. The worker stores only `sha256(pepper:email:code)` in D1, with a 5-minute TTL
   and attempt/resend limits.
3. On verify, the worker:
   - looks up the Firebase Auth user for the email (Admin REST),
   - signs a Firebase custom token for that uid (RS256, 1 hour TTL).
4. The app exchanges the token with `signInWithCustomToken`, so the citizen lands
   in a normal Firebase session with the same uid as password sign-in.

The worker never creates accounts: sign-up verifies the code through the same
endpoint and then creates the account with a password, so creating a passwordless
user during verification would make sign-up fail. If no account owns the email,
`token` is `null` and `tokenReason` is `"user-not-found"`.

Because the uid is shared, the `users/{uid}` Firestore profile, ward location
and remember-me state all continue to work for code sign-in.
