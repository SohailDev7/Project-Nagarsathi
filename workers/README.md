# Cloudflare Workers

Server-side pieces of NagarSathi that the Flutter app calls. Each folder is an
independent Worker with its own `wrangler.toml`, so deploy them one at a time.

| Folder | Worker name | Purpose | App setting |
| --- | --- | --- | --- |
| [`otp-worker/`](otp-worker/README.md) | `nagarsathi-otp` | Email OTP sign-in, staff invites/deletion, citizen profile deletion, data export, public profile links, report edit/withdraw, AI photo category suggestions | `OTP_WORKER_URL` |
| [`admin-mail-worker/`](admin-mail-worker/) | `nagarsathi-admin-mail` | Sends officer emails and deletes Firebase Auth accounts for the ward-officer screen | `ADMIN_MAIL_WORKER_URL` |
| [`release-proxy-worker/`](release-proxy-worker/README.md) | `nagarsathi-releases` | Caches the GitHub release feed so the updater never hits GitHub's rate limit | `UPDATE_PROXY_URL` |

## Deploying

```sh
cd workers/otp-worker            # or admin-mail-worker / release-proxy-worker
npx wrangler login               # once
npx wrangler deploy
```

`otp-worker` also needs its D1 schema and secrets; see its README for the full
first-time setup (`npm run d1:init`, `wrangler secret put ...`).

## Layout rules

- One folder per Worker, with `wrangler.toml` + `src/index.js` at its root.
- No shared modules across folders: `wrangler` bundles each folder on its own,
  so cross-folder imports would break `wrangler dev` and `deploy`.
- Never commit `.wrangler/`, `node_modules/` or `dist/`; they are git-ignored.
- Secrets go through `wrangler secret put` only. Nothing sensitive belongs in
  `wrangler.toml` or `src/`.
