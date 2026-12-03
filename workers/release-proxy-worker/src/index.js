/**
 * Release feed proxy for the NagarSathi updater.
 *
 * The app used to call api.github.com itself, which allows only 60 requests
 * per hour per IP — easy to exhaust on Nepali mobile carriers, where thousands
 * of subscribers share one IP. GitHub's Terms of Service also forbid sharing
 * an API token with users to get around that limit, so the token lives here on
 * Cloudflare and the app only ever talks to this Worker.
 *
 * The response is the same compact array of releases the app already parses,
 * cached at the edge so GitHub sees a handful of requests per hour no matter
 * how many citizens open the app.
 */

const GITHUB_API = "https://api.github.com";
const DEFAULT_REPO = "SohailDev7/Project-Nagarsathi";
const FRESH_TTL_SECONDS = 10 * 60;
const STALE_TTL_SECONDS = 7 * 24 * 60 * 60;
const MAX_RELEASES = 20;

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, HEAD, OPTIONS",
  "Access-Control-Allow-Headers": "*",
};

function json(data, status = 200, headers = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "Content-Type": "application/json", ...corsHeaders, ...headers },
  });
}

function rawJson(body, status = 200, headers = {}) {
  return new Response(body, {
    status,
    headers: { "Content-Type": "application/json", ...corsHeaders, ...headers },
  });
}

function cacheRequest(request, tag) {
  const url = new URL(request.url);
  return new Request(`${url.origin}/__cache/${tag}`, { method: "GET" });
}

async function readCached(request, tag) {
  const cached = await caches.default.match(cacheRequest(request, tag));
  if (!cached) return null;
  return {
    body: await cached.text(),
    etag: cached.headers.get("X-Upstream-Etag") || "",
    storedAt: Number(cached.headers.get("X-Stored-At") || "0"),
  };
}

async function writeCached(request, tag, body, etag, ttl) {
  const headers = new Headers({
    "Content-Type": "application/json",
    "Cache-Control": `public, max-age=${ttl}`,
    "X-Stored-At": String(Date.now()),
  });
  if (etag) headers.set("X-Upstream-Etag", etag);
  await caches.default.put(
    cacheRequest(request, tag),
    new Response(body, { headers }),
  );
}

/**
 * Keeps only the fields the updater reads, so the cached body stays small even
 * when release notes are long.
 */
function compactReleases(releases) {
  return releases.slice(0, MAX_RELEASES).map((release) => ({
    tag_name: release.tag_name || "",
    draft: release.draft === true,
    prerelease: release.prerelease === true,
    body: release.body || "",
    html_url: release.html_url || "",
    published_at: release.published_at || null,
    assets: (release.assets || []).map((asset) => ({
      name: asset.name || "",
      size: asset.size || 0,
      browser_download_url: asset.browser_download_url || "",
    })),
  }));
}

async function fetchReleases(env, etag) {
  const repo = (env.GITHUB_REPO || DEFAULT_REPO).trim();
  const headers = {
    Accept: "application/vnd.github+json",
    "X-GitHub-Api-Version": "2022-11-28",
    "User-Agent": "NagarSathi-ReleaseProxy",
  };
  if (env.GITHUB_TOKEN) headers.Authorization = `Bearer ${env.GITHUB_TOKEN}`;
  if (etag) headers["If-None-Match"] = etag;

  return fetch(`${GITHUB_API}/repos/${repo}/releases?per_page=${MAX_RELEASES}`, {
    headers,
  });
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: corsHeaders });
    }
    if (request.method !== "GET" && request.method !== "HEAD") {
      return json({ error: "Method not allowed." }, 405);
    }
    if (url.pathname !== "/" && url.pathname !== "/releases") {
      return json({ error: "Not found." }, 404);
    }

    const fresh = await readCached(request, "releases");
    if (fresh && Date.now() - fresh.storedAt < FRESH_TTL_SECONDS * 1000) {
      return rawJson(fresh.body, 200, { "X-Cache": "hit" });
    }

    // The stale copy outlives the fresh one and carries the ETag, so a cold
    // cache still revalidates with GitHub instead of spending quota.
    const stale = await readCached(request, "stale");
    const known = fresh || stale;

    let upstream;
    try {
      upstream = await fetchReleases(env, known?.etag);
    } catch (error) {
      if (known) return rawJson(known.body, 200, { "X-Cache": "stale" });
      return json({ error: "Could not reach GitHub." }, 503);
    }

    if (upstream.status === 304 && known) {
      await writeCached(
        request,
        "releases",
        known.body,
        known.etag,
        FRESH_TTL_SECONDS,
      );
      return rawJson(known.body, 200, { "X-Cache": "revalidated" });
    }

    if (upstream.status === 200) {
      let releases = null;
      try {
        releases = await upstream.json();
      } catch (error) {
        releases = null;
      }
      if (!Array.isArray(releases)) {
        if (known) return rawJson(known.body, 200, { "X-Cache": "stale" });
        return json({ error: "Unexpected GitHub response." }, 502);
      }

      const body = JSON.stringify(compactReleases(releases));
      const etag = upstream.headers.get("ETag") || "";
      await Promise.all([
        writeCached(request, "releases", body, etag, FRESH_TTL_SECONDS),
        writeCached(request, "stale", body, etag, STALE_TTL_SECONDS),
      ]);
      return rawJson(body, 200, { "X-Cache": "miss" });
    }

    // Rate limited (403/429), server error, or a misconfigured token: serve the
    // last good list so citizens still get the update prompt.
    if (known) {
      return rawJson(known.body, 200, {
        "X-Cache": "stale",
        "X-Upstream-Status": String(upstream.status),
      });
    }
    return json(
      { error: `GitHub responded with ${upstream.status}.` },
      upstream.status === 403 || upstream.status === 429 ? 503 : 502,
    );
  },
};
