# NagarSathi admin mail worker

Cloudflare Worker behind the ward-officer management screen. It sends officer
notifications through the Gmail Apps Script endpoint and deletes the Firebase
Auth account of an officer so the email address can be reused.

## Endpoints

| Endpoint | Body | Response |
| --- | --- | --- |
| `POST /send-officer-email` | `{ "to", "subject", "text", "html"? }` (Bearer Firebase ID token) | `{ sent: true }` |
| `POST /delete-officer-auth` | `{ "uid"?, "email"? }` (Bearer Firebase ID token) | `{ deleted, uid }` |

Both endpoints require an active staff manager (`staff/{uid}` with `role` staff
or admin, `active: true`, and `admin: true` or `accountType: ward_creator`).

## Deploy

```sh
cd workers/admin-mail-worker
npx wrangler login                                     # once
npx wrangler secret put GMAIL_MAIL_ENDPOINT            # Apps Script web app URL
npx wrangler secret put GMAIL_MAIL_SECRET              # shared MAIL_API_KEY
npx wrangler secret put FIREBASE_SERVICE_ACCOUNT       # service account JSON
npx wrangler deploy
```

Point the app at the deployed URL with
`--dart-define=ADMIN_MAIL_WORKER_URL=https://nagarsathi-admin-mail.<subdomain>.workers.dev`.
