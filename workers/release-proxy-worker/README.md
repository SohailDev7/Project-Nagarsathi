# NagarSathi release feed proxy

A single Cloudflare Worker that sits between the NagarSathi app and GitHub.

## Why it exists

The updater used to call `https://api.github.com/repos/SohailDev7/Project-Nagarsathi/releases`
from the phone. Unauthenticated GitHub API requests are limited to **60 per
hour per IP**, and mobile carriers put thousands of subscribers behind one IP,
so the app regularly received `403` responses.

Putting a GitHub token in the APK would raise the limit, but GitHub's Terms of
Service (Section H) say: *"You may not share API tokens to exceed GitHub's rate
limitations."* The token therefore stays on Cloudflare, and the app only talks
to this Worker.

## What it does

- `GET /` or `GET /releases` → JSON array of releases, shaped exactly like the
  subset of the GitHub response the updater parses (`tag_name`, `draft`,
  `prerelease`, `body`, `html_url`, `assets[]`).
- Caches the list at the edge for 10 minutes, revalidates with GitHub using the
  `ETag` (a `304` costs no quota), and keeps a 7-day copy to serve if GitHub is
  rate limiting or down.
- `X-Cache: hit | miss | revalidated | stale` tells you where a response came
  from.

## Deploy

```sh
cd workers/release-proxy-worker
npx wrangler login                       # once, opens the browser
npx wrangler secret put GITHUB_TOKEN     # paste a fine-grained token, Contents: Read-only
npx wrangler deploy
```

`GITHUB_REPO` is set in `wrangler.toml`; override the Worker name there if you
publish it under a different Cloudflare account.

The deploy prints a URL like
`https://nagarsathi-releases.<your-subdomain>.workers.dev`. Check it:

```sh
curl -s https://nagarsathi-releases.<your-subdomain>.workers.dev/releases | head -c 400
```

You should get a JSON array (an empty `[]` is normal until the first release is
published).

## App URL

`lib/constants/update_config.dart` already points at
`https://nagarsathi-releases.sohailk2064.workers.dev/releases`, so a normal
`flutter build apk --release` needs no `--dart-define` flags. If your Worker
lives at a different address, edit `UpdateConfig.proxyUrl` in that file.

If the proxy is unreachable, the app still tries the public GitHub releases
API, which works but is subject to the 60/hour IP limit.

## Local development

```sh
cd workers/release-proxy-worker
npx wrangler dev
# then
curl -s http://127.0.0.1:8787/releases
```

`GITHUB_TOKEN` is not required locally; without it the Worker uses the
unauthenticated API, which is fine for a couple of requests.
