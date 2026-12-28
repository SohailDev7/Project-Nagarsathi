/// Verifies a Firebase ID token with Google's public signing keys.
///
/// This worker is deployed on its own so the central worker is never replaced, so it
/// cannot reuse that worker's service-account lookup. Firebase signs ID tokens
/// with the public `securetoken` key set, so checking a caller needs no secret:
/// the only secrets this worker holds are the AI provider keys.

const JWKS_URL =
  "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com";
const JWKS_TTL_MS = 60 * 60 * 1000;
/// Firebase tokens are short lived; a few minutes of clock drift is tolerated.
const CLOCK_SKEW_SECONDS = 300;

let cachedKeys = null;
let cachedAt = 0;

function unauthorized() {
  return { error: "Sign in to scan a photo.", status: 401 };
}

function base64UrlToBytes(value) {
  const normalized = String(value).replace(/-/g, "+").replace(/_/g, "/");
  const padded = normalized + "=".repeat((4 - (normalized.length % 4)) % 4);
  const binary = atob(padded);
  const bytes = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index += 1) {
    bytes[index] = binary.charCodeAt(index);
  }
  return bytes;
}

function decodeJsonSegment(segment) {
  return JSON.parse(new TextDecoder().decode(base64UrlToBytes(segment)));
}

async function loadKeys(fetcher, at, force = false) {
  if (!force && cachedKeys && at - cachedAt < JWKS_TTL_MS) return cachedKeys;

  const response = await fetcher(JWKS_URL);
  if (!response.ok) throw new Error(`keystore ${response.status}`);
  const body = await response.json();

  const keys = new Map();
  for (const jwk of Array.isArray(body?.keys) ? body.keys : []) {
    if (!jwk?.kid || !jwk?.n || !jwk?.e) continue;
    const key = await crypto.subtle.importKey(
      "jwk",
      { kty: "RSA", n: jwk.n, e: jwk.e },
      { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
      false,
      ["verify"],
    );
    keys.set(jwk.kid, key);
  }
  cachedKeys = keys;
  cachedAt = at;
  return keys;
}

/// Drops the cached signing keys. Tests use it; a missing key id also uses it
/// so a rotated key set is picked up on the next call.
export function clearSigningKeyCache() {
  cachedKeys = null;
  cachedAt = 0;
}

export async function verifyFirebaseIdToken(env, idToken, options = {}) {
  const fetcher = options.fetch || fetch;
  const now = options.now || (() => Date.now());
  const projectId = String(env?.FIREBASE_PROJECT_ID || "").trim();
  if (!projectId) {
    return { error: "The AI service is not configured.", status: 500 };
  }

  const parts = String(idToken || "").split(".");
  if (parts.length !== 3) return unauthorized();

  let header;
  let payload;
  try {
    header = decodeJsonSegment(parts[0]);
    payload = decodeJsonSegment(parts[1]);
  } catch {
    return unauthorized();
  }

  if (header?.alg !== "RS256" || !header.kid) return unauthorized();

  const seconds = Math.floor(now() / 1000);
  if (!payload?.exp || payload.exp <= seconds) return unauthorized();
  if (!payload.iat || payload.iat > seconds + CLOCK_SKEW_SECONDS) {
    return unauthorized();
  }
  // The token must have been minted for this project, or a token from any
  // other Firebase app would unlock the AI keys.
  if (payload.aud !== projectId) return unauthorized();
  if (payload.iss !== `https://securetoken.google.com/${projectId}`) {
    return unauthorized();
  }
  if (!payload.sub) return unauthorized();

  const at = now();
  let keys;
  try {
    keys = await loadKeys(fetcher, at);
    if (!keys.has(header.kid)) {
      // A rotated sign-in key: fetch the key set once more before refusing.
      keys = await loadKeys(fetcher, at, true);
    }
  } catch {
    return { error: "Could not check your sign-in.", status: 503 };
  }

  const key = keys.get(header.kid);
  if (!key) return unauthorized();

  let valid = false;
  try {
    valid = await crypto.subtle.verify(
      "RSASSA-PKCS1-v1_5",
      key,
      base64UrlToBytes(parts[2]),
      new TextEncoder().encode(`${parts[0]}.${parts[1]}`),
    );
  } catch {
    return unauthorized();
  }
  if (!valid) return unauthorized();

  return { uid: String(payload.sub), email: payload.email || null };
}
