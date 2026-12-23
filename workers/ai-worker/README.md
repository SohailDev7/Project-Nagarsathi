# nagarsathi-ai

US-24 Smart Capture: one photo in, a suggested category and severity out.

This worker is deliberately separate from the central worker
(`workers/central-worker`, deployed as `nagarsathi-central`) so deploying the
photo reader never replaces the central backend's production code. It imports the
same tested classifier module (`../central-worker/src/ai_classify.js`), so there is
one implementation of the prompt, the JSON schema, the provider fallback and the
per-citizen rate limit.

## Endpoints

| Route | Method | Purpose |
| --- | --- | --- |
| `/ai/classify-issue` | POST | `{ image: base64, mimeType, language, categories, location?, latitude?, longitude? }` with `Authorization: Bearer <Firebase ID token>` |
| `/health` | GET | Which provider keys this deployment actually has (names only) |

Answers are `{ category, confidence, severity, description?, provider, latencyMs }`,
or `{ unclear: true, reason }` when the photo cannot be read — the app then keeps
manual selection. Failures are `401` (no or bad sign-in), `429` (too many scans
this hour), `503` (no provider configured).

## The map pin

The app sends the exact pin it got from the map (`latitude`, `longitude`) plus the
address it already read (`location`). The worker puts both in the prompt, so the
summary names the real place and never contradicts the pin.

When the pin has no name yet, the worker asks OpenStreetMap Nominatim for one
(amenity, road, neighbourhood) and uses it as the place name. That lookup has a
5 s ceiling and a failure only loses the name: the scan still runs.

## How a photo reaches the model

1. The app compresses the photo to a JPEG, base64-encodes it and posts the whole
   body as JSON to `/ai/classify-issue`, together with the category catalogue.
2. The worker verifies the caller's Firebase ID token, then hands the base64
   image straight to a provider: Gemini receives it as `inline_data` with the
   image mime type, Groq receives it as an `image_url` data URI. No image is
   stored anywhere.
3. The model's answer is validated against the catalogue (an unknown category or
   a confidence below the floor becomes `unclear`), the answer is metered in D1
   and returned to the app.

Adding a provider is one entry in `providerList()` plus one secret.

## Sign-in

Callers are verified with Google's public `securetoken` signing keys, so this
worker needs no Firebase service account: only `FIREBASE_PROJECT_ID` (public,
set in `wrangler.toml`).

## Deploy

```bash
cd workers/ai-worker
npx wrangler secret put GEMINI_API_KEY
npx wrangler secret put GROQ_API_KEY
npx wrangler deploy
```

Then `curl https://nagarsathi-ai.sohailk2064.workers.dev/health` should list both
providers. The app reads the base URL from `AI_WORKER_URL` (see
`lib/repo/issue_classifier_service.dart`).

## Local development

Put `GEMINI_API_KEY` / `GROQ_API_KEY` in `.dev.vars` (git-ignored), then
`npx wrangler dev --port 8788` and run the app with
`--dart-define=AI_WORKER_URL=http://10.0.2.2:8788` (Android emulator) or your
phone's loopback through `adb reverse tcp:8788 tcp:8788`.

## Tests

```bash
node --test test/*.test.js
```
