# Cloudflare Workers

Server-side pieces of NagarSathi that the Flutter app calls. Each folder is an
independent Worker with its own `wrangler.toml`, so deploy them one at a time.

## Central worker (start here)

[`central-worker/`](central-worker/README.md), deployed as
`nagarsathi-central`, is the **central backend** of NagarSathi. It used to be
called `otp-worker`, because email OTP sign-in was its first job. It now owns:

- the Firebase service account: Firestore reads/writes and Firebase Auth admin;
- Gmail mail delivery through the Apps Script endpoint;
- push/FCM helpers used for report notifications;
- AI photo classification, report editing and withdrawal, data export, staff
  and citizen admin, public profile and report pages, and report moderation.

New features that need Firestore, Gmail or push should live in (or call) the
central worker instead of adding another copy of these secrets. The AI helpers
(`nagarsathi-ai`, `nagarsathi-moderation`) need only `GEMINI_API_KEY` /
`GROQ_API_KEY`, and the central worker calls them.

| Folder | Worker name | Purpose |
| --- | --- | --- |
| [`central-worker/`](central-worker/README.md) | `nagarsathi-central` | **Central backend:** Firebase/Firestore, Gmail, push helpers, OTP sign-in, staff and citizen admin, data export, public pages, report lifecycle, moderation |
| [`ai-worker/`](ai-worker/README.md) | `nagarsathi-ai` | Smart Capture photo to category classifier |
| [`moderation-worker/`](moderation-worker/README.md) | `nagarsathi-moderation` | AI-only duplicate suggestions for moderation |
| [`admin-mail-worker/`](admin-mail-worker/) | `nagarsathi-admin-mail` | Sends officer emails and deletes Firebase Auth accounts for the ward-officer screen |
| [`push-worker/`](push-worker/README.md) | `nagarsathi-push` | Sends report notifications for the citizen app through FCM |
| [`release-proxy-worker/`](release-proxy-worker/README.md) | `nagarsathi-releases` | Caches the GitHub release feed so the updater never hits GitHub's rate limit |
| [`transcribe-worker/`](transcribe-worker/README.md) | `nagarsathi-transcribe` | Voice-note transcription |

The app has the URL of `nagarsathi-central`, `nagarsathi-admin-mail` and
`nagarsathi-releases` built in, so a normal `flutter build apk` needs no
`--dart-define` flags.

## Deploying

```sh
cd workers/central-worker      # or another worker folder
npx wrangler login             # once
npx wrangler deploy
```

`central-worker` also needs its D1 schema and secrets; see its README for the
full first-time setup (`npm run d1:init`, `wrangler secret put ...`). The D1
database still has the old name `nagarsathi-otp`.

> The Worker used to be named `nagarsathi-otp`. Cloudflare treats a rename as a
> new Worker, so after deploying `nagarsathi-central` set its secrets again with
> `npx wrangler secret put ...`.

## Layout rules

- One folder per Worker, with `wrangler.toml` + `src/index.js` at its root.
- Never commit `.wrangler/`, `node_modules/` or `dist/`; they are git-ignored.
- Secrets go through `wrangler secret put` only. Nothing sensitive belongs in
  `wrangler.toml` or `src/`.
- Prefer the central worker for Firebase, Firestore, Gmail and push work.
