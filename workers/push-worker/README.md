# NagarSathi push worker

Sends report notifications for the citizen app. It runs on the free Cloudflare
Workers plan and calls the free FCM HTTP v1 API, so no Firebase Blaze plan is
needed.

## What it does

`POST /notify` (Bearer Firebase ID token) with:

```json
{
  "event": "report_accepted",
  "toUid": "<citizen uid>",
  "reportId": "<report id>",
  "title": "optional override",
  "body": "optional override",
  "version": "optional, for app_update"
}
```

- A citizen may notify only themselves (`toUid` empty).
- Active staff (`staff/{uid}` with `active: true` and role `staff` or `admin`)
  may notify the report author.
- The worker reads `users/{uid}` and sends a **data-only** FCM message to every
  token in `fcmTokens`. A data-only message never shows a banner by itself; the
  app stores it in the bell and shows the banner only when Push is on.
- If `notificationChannels` contains `email`, the same text also goes to the
  Gmail Apps Script endpoint.
- Invalid (unregistered) tokens are removed from the profile.

`POST /release-webhook` receives GitHub's `release` event, checks the
`X-Hub-Signature-256` HMAC against `RELEASE_WEBHOOK_SECRET`, and sends
one data-only `github_release` message to the `app_updates` FCM topic. The app
subscribes to that topic, so every installed copy shows the update banner. A
Firestore marker (`notification_events/release_<tag>`) keeps repeated `edited`
events from sending the same release twice.

`GET /health` returns `{ ok: true }`.

## Deploy

Live worker: `https://nagarsathi-push.sohailk2064.workers.dev`

Email uses one of two options:

- **Gmail Apps Script** (`GMAIL_MAIL_ENDPOINT` + `GMAIL_MAIL_SECRET`): deploy
  [`gmail-apps-script.js`](gmail-apps-script.js) as a web app and set its
  `MAIL_API_KEY` script property to the same value as `GMAIL_MAIL_SECRET`.
- **Resend** (`RESEND_API_KEY`, optional `RESEND_FROM_EMAIL`): used only when the
  Gmail pair is missing.

```sh
cd workers/push-worker
npx wrangler login                                       # once
npx wrangler secret put FIREBASE_SERVICE_ACCOUNT         # full service-account JSON
npx wrangler secret put GMAIL_MAIL_ENDPOINT              # Apps Script web app URL
npx wrangler secret put GMAIL_MAIL_SECRET              # shared MAIL_API_KEY
npx wrangler secret put RELEASE_WEBHOOK_SECRET        # same value as the GitHub secret
npx wrangler deploy
```

Set two GitHub Actions secrets so `.github/workflows/release-notify.yml` can
call the webhook when a release is published:

```sh
gh secret set FIREBASE_RELEASE_WEBHOOK_URL --body "https://nagarsathi-push.sohailk2064.workers.dev/release-webhook"
gh secret set RELEASE_WEBHOOK_SECRET --body "<same value as the Worker secret>"
```

Then build the app with the worker URL:

```sh
flutter build apk --release \
  --dart-define=PUSH_WORKER_URL=https://nagarsathi-push.sohailk2064.workers.dev
```

The service account needs these roles on the Firebase project: Cloud Datastore
User (Firestore reads/writes) and Firebase Cloud Messaging API access. Enable
the **Cloud Messaging API (V1)** in Google Cloud, and upload an APNs key in
Firebase if iOS pushes are needed.
