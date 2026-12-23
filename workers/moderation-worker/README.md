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
| `POST /duplicate-candidates` | central worker (forwards the signed-in staff member's Firebase ID token) | `{ "target": { "id", "category", "ward", "place", "createdAt", "description" }, "candidates": [ ...same shape... ] }` | Checks the Firebase ID token, asks Gemini (or Groq) and returns `{ matches: [{ id, confidence, reason }], provider, candidatesChecked }`. Only candidates with confidence >= 0.55 are returned, highest first, at most 5. Answers `503` with `code: "unconfigured"` when no AI key is set. |
| `GET /health` | any | none | Lists which provider keys the deployment has (`providers`) and the number of Gemini keys (`geminiKeys`). |

The caller's Firebase ID token is verified against Google's public secure-token
keys and the project id in `FIREBASE_PROJECT_ID` (from `wrangler.toml`), so no
service account is needed here. Contact details and other private report fields
are never sent to this worker.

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
