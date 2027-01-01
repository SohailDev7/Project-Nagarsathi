# nagarsathi-moderation

AI-only helper for report moderation. It suggests duplicate reports for a
moderation target, using Gemini with Groq as fallback. You can set several
Gemini API keys: when one key hits its quota or fails auth, the next key is
tried in the same request.

Firestore reads/writes, admin checks and Gmail warning emails live in the
central worker [`workers/central-worker`](../central-worker/README.md), which
already holds the `FIREBASE_SERVICE_ACCOUNT` and Gmail secrets. This worker
needs only `GEMINI_API_KEY` and/or `GROQ_API_KEY`.

## Endpoints

| Route | Caller | Body | Purpose |
| --- | --- | --- | --- |
| `POST /duplicate-candidates` | central worker (staff moderation, forwards the staff member's Firebase ID token) or the Flutter app (citizen report wizard, with the citizen's Firebase ID token) | `{ "target": { "id", "category", "ward", "place", "createdAt", "description", "latitude"?, "longitude"? }, "candidates": [ ...same shape... ], "radiusMeters"? }` | Checks the Firebase ID token, asks Gemini (or Groq) and returns `{ matches: [{ id, confidence, reason }], provider, candidatesChecked }`. Only candidates with confidence >= 0.55 are returned, highest first, at most 5. When the target has `latitude` and `longitude`, the worker keeps only candidates with the same category and within `radiusMeters` (default `100`, max `500`) before asking the AI. Answers `503` with `code: "unconfigured"` when no AI key is set. |
| `POST /avatar-check` | the Flutter app (profile photo upload, with the citizen's Firebase ID token) | `{ "imageBase64": "<base64 or data URL of the cropped photo>" }` | Checks that the photo clearly shows a person. JPEG, PNG or WebP up to 5 MB. Returns `{ person, confidence, provider }`; `person` is `false` when the image has no person or confidence is below 0.6. Answers `503` with `code: "unconfigured"` when no Gemini key is set. |
| `GET /health` | any | none | Lists which provider keys the deployment has (`providers`) and the number of Gemini keys (`geminiKeys`). |

The caller's Firebase ID token is verified against Google's public secure-token
keys and the project id in `FIREBASE_PROJECT_ID` (from `wrangler.toml`), so no
service account is needed here. Contact details and other private report fields
are never sent to this worker.

## Citizen duplicate check (US-33)

The report wizard calls `POST /duplicate-candidates` directly with the citizen's
Firebase ID token. The target is the unfinished draft (`id: "draft"`) with its
category, description and pin coordinates. The candidates are the open reports
with a location that the app already has. The worker keeps the same-category
reports within `radiusMeters` (default `100`) and asks Gemini (or Groq) which of
them describe the same issue. The app shows the `Possible Duplicate Found`
banner only for the confirmed matches; when the check cannot run (offline,
signed out or no AI key) it falls back to the proximity matches.

The app reads the worker base URL from `--dart-define=MODERATION_WORKER_URL`,
defaulting to `https://nagarsathi-moderation.sohailk2064.workers.dev`.

## Profile photo person check

When a citizen adds or changes a profile photo, the app sends the cropped image
to `POST /avatar-check` before saving it. The worker (with the citizen's
Firebase ID token) asks Gemini vision whether the image clearly shows a real
person. Cartoons, animals, objects, screenshots, landscapes and unclear images
come back as `person: false`. The app then does not save the photo, keeps the
old avatar, and shows a message that the photo is not an appropriate profile
picture. When the worker is offline or has no key, the app allows the photo and
the check is skipped, so a network problem never blocks profile editing.

The app reads the worker base URL from `--dart-define=MODERATION_WORKER_URL`,
defaulting to `https://nagarsathi-moderation.sohailk2064.workers.dev`.

## Gemini key pool

Gemini keys are read from these secrets:

- `GEMINI_API_KEY` (first key)
- `GEMINI_API_KEY_1` ... `GEMINI_API_KEY_20` (extra slots)
- `GEMINI_API_KEYS` (optional comma or space separated list)

Duplicate keys are dropped. On a `429` (quota) or `400`/`401`/`403` (auth)
error, the key goes on cooldown (10 minutes for quota, 1 hour for auth) and the
next key is tried. Later requests skip cooled-down keys first. If every Gemini
key fails, Groq is used when `GROQ_API_KEY` is set.

## Setup and deploy

```bash
cd workers/moderation-worker
npx wrangler secret put GEMINI_API_KEY   # first key
# Add 12 more keys in slots 2 to 13:
for i in 2 3 4 5 6 7 8 9 10 11 12 13; do npx wrangler secret put GEMINI_API_KEY_$i; done
npx wrangler secret put GROQ_API_KEY     # optional fallback provider
npx wrangler deploy
```

Keep the Worker name `nagarsathi-moderation` in `wrangler.toml`. The central
worker (`nagarsathi-central`) already has `MODERATION_WORKER_URL` set to
`https://nagarsathi-moderation.sohailk2064.workers.dev` in its `wrangler.toml`.
The Flutter app talks to the central worker, so no app build flags are needed.

Check the deployment:

```bash
curl https://nagarsathi-moderation.sohailk2064.workers.dev/health
```

It should list `gemini` (and `groq` if set) and `geminiKeys` with the number of
Gemini keys found.

## Tests

```bash
node --test test/*.test.js
```
