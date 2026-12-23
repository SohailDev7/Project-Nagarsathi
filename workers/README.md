# Cloudflare Workers

Server-side pieces of NagarSathi that the Flutter app calls. Each folder is an
independent Worker with its own `wrangler.toml`, so deploy them one at a time.

| Folder | Worker name | Purpose | App setting |
| --- | --- | --- | --- |
| [`central-worker/`](central-worker/README.md) | `nagarsathi-central` | **Central backend:** Firebase/Firestore, Gmail, push helpers, OTP sign-in, staff and citizen admin, data export, public pages, report lifecycle, moderation | `CENTRAL_WORKER_URL` |
| [`admin-mail-worker/`](admin-mail-worker/) | `nagarsathi-admin-mail` | Sends officer emails and deletes Firebase Auth accounts for the ward-officer screen | `ADMIN_MAIL_WORKER_URL` |
| [`release-proxy-worker/`](release-proxy-worker/README.md) | `nagarsathi-releases` | Caches the GitHub release feed so the updater never hits GitHub's rate limit | `UPDATE_PROXY_URL` |

## Deploying

```sh
cd workers/central-worker      # or another worker folder
npx wrangler login             # once
npx wrangler deploy
```

`central-worker` also needs its D1 schema and secrets; see its README for the full
first-time setup (`npm run d1:init`, `wrangler secret put ...`). The D1
database still has the old name `nagarsathi-otp`.

## Layout rules

- One folder per Worker, with `wrangler.toml` + `src/index.js` at its root.
- No shared modules across folders: `wrangler` bundles each folder on its own,
  so cross-folder imports would break `wrangler dev` and `deploy`.
- Never commit `.wrangler/`, `node_modules/` or `dist/`; they are git-ignored.
- Secrets go through `wrangler secret put` only. Nothing sensitive belongs in
  `wrangler.toml` or `src/`.
