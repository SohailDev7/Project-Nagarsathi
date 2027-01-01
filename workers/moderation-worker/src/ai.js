// AI-only duplicate suggestions for report moderation.
//
// Firestore reads/writes and Gmail warning emails live in the central worker
// (`workers/central-worker`), which already holds those secrets. It sends compact report text here together with
// the caller's Firebase ID token. This worker checks that token, asks Gemini
// (with Groq as fallback) and answers with candidate ids, confidence and a
// short reason. Only GEMINI_API_KEY and/or GROQ_API_KEY are needed here.

const REPORT_ID = /^[A-Za-z0-9_-]{3,128}$/;

const GEMINI_ENDPOINT = "https://generativelanguage.googleapis.com/v1beta/models";
const GEMINI_MODEL = "gemini-3.5-flash-lite";
const GEMINI_KEY_SLOTS = 20;
const GEMINI_KEY_ERROR_STATUSES = new Set([400, 401, 403, 429]);
const GEMINI_QUOTA_COOLDOWN_MS = 10 * 60 * 1000;
const GEMINI_AUTH_COOLDOWN_MS = 60 * 60 * 1000;
const GROQ_ENDPOINT = "https://api.groq.com/openai/v1/chat/completions";
const GROQ_MODEL = "qwen/qwen3.8-27b";
const PROVIDER_TIMEOUT_MS = 20000;

const MAX_CANDIDATES = 30;
const MAX_MATCHES = 5;
const MIN_MATCH_CONFIDENCE = 0.55;
const MAX_DESCRIPTION_IN_PROMPT = 300;
// The citizen wizard checks reports within this many metres by default. The
// app may send a different radius, capped below so one call stays small.
const DEFAULT_NEARBY_RADIUS_METERS = 100;
const MAX_NEARBY_RADIUS_METERS = 500;
const MAX_NEARBY_CANDIDATE_POOL = 100;

// Profile photo person check. The app sends the cropped avatar as base64.
const MAX_AVATAR_BYTES = 5 * 1024 * 1024;
const MIN_PERSON_CONFIDENCE = 0.6;
const AVATAR_SCHEMA = {
  type: "object",
  properties: {
    person: { type: "boolean" },
    confidence: { type: "number" },
  },
  required: ["person", "confidence"],
};
const AVATAR_PROMPT = [
  "You check profile photos for NagarSathi, a civic issue reporting app in Nepal.",
  "Look at the image and decide if it clearly shows at least one real human person (a face or a body).",
  "A person is present when a real human being is clearly visible, even in a group photo or a full-body shot.",
  "Not a person: animals, cartoons, drawings, anime, memes, logos, text, screenshots, objects, vehicles, buildings, landscapes, empty or blank images.",
  "If you are not sure, answer person: false.",
  'Reply with JSON ONLY in this format: {"person":true,"confidence":0.0}',
  "confidence is a number from 0 to 1.",
].join("\n");

const DEFAULT_PROJECT_ID = "nagar-sathi-23080";
const GOOGLE_JWKS_URL =
  "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com";
const JWKS_TTL_MS = 60 * 60 * 1000;

export function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Access-Control-Allow-Origin": "*",
      "Access-Control-Allow-Headers": "Content-Type, Authorization",
      "Access-Control-Allow-Methods": "POST, OPTIONS",
    },
  });
}

function readBearerToken(request) {
  const header = request.headers.get("Authorization") || "";
  const match = /^Bearer\s+(.+)$/i.exec(header.trim());
  return match ? match[1].trim() : "";
}

async function parseJson(request) {
  try {
    return await request.json();
  } catch {
    return null;
  }
}

// ─── Firebase ID token check (no service account needed) ────────────────────

function base64UrlToBytes(value) {
  let normalized = String(value || "").replaceAll("-", "+").replaceAll("_", "/");
  while (normalized.length % 4 !== 0) normalized += "=";
  const binary = atob(normalized);
  const bytes = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index += 1) {
    bytes[index] = binary.charCodeAt(index);
  }
  return bytes;
}

function decodeJsonSegment(segment) {
  return JSON.parse(new TextDecoder().decode(base64UrlToBytes(segment)));
}

let jwksCache = null;
let jwksExpiresAt = 0;

async function googleKeys(fetchImpl, nowMs) {
  if (jwksCache && jwksExpiresAt > nowMs) return jwksCache;
  const response = await fetchImpl(GOOGLE_JWKS_URL).catch(() => null);
  if (!response || !response.ok) return jwksCache;
  const payload = await response.json().catch(() => null);
  const keys = Array.isArray(payload?.keys) ? payload.keys : null;
  if (!keys) return jwksCache;
  jwksCache = keys;
  jwksExpiresAt = nowMs + JWKS_TTL_MS;
  return keys;
}

/// Checks a Firebase Auth ID token against Google's public secure-token keys.
/// Returns `{ uid, email }` or `null`. No secret is used.
export async function verifyFirebaseIdToken(
  idToken,
  env,
  { fetch: fetchImpl = (...args) => fetch(...args), now = Date.now } = {},
) {
  const projectId = String(
    env?.FIREBASE_PROJECT_ID || DEFAULT_PROJECT_ID,
  ).trim();
  const parts = String(idToken || "").trim().split(".");
  if (parts.length !== 3 || !parts[0] || !parts[1] || !parts[2]) return null;

  let header = null;
  let payload = null;
  try {
    header = decodeJsonSegment(parts[0]);
    payload = decodeJsonSegment(parts[1]);
  } catch {
    return null;
  }
  if (header?.alg !== "RS256" || typeof header?.kid !== "string") return null;

  const nowSeconds = Math.floor(now() / 1000);
  const exp = Number(payload?.exp);
  const iat = Number(payload?.iat);
  if (!Number.isFinite(exp) || exp <= nowSeconds) return null;
  if (!Number.isFinite(iat) || iat > nowSeconds + 60) return null;
  if (String(payload?.aud || "") !== projectId) return null;
  if (
    String(payload?.iss || "") !==
    `https://securetoken.google.com/${projectId}`
  ) {
    return null;
  }
  const uid = String(payload?.sub || "").trim();
  if (!uid) return null;

  const keys = await googleKeys(fetchImpl, now());
  const jwk = Array.isArray(keys)
    ? keys.find((key) => key?.kid === header.kid)
    : null;
  if (!jwk || jwk.kty !== "RSA" || !jwk.n || !jwk.e) return null;

  try {
    const key = await crypto.subtle.importKey(
      "jwk",
      { kty: "RSA", n: jwk.n, e: jwk.e },
      { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
      false,
      ["verify"],
    );
    const valid = await crypto.subtle.verify(
      "RSASSA-PKCS1-v1_5",
      key,
      base64UrlToBytes(parts[2]),
      new TextEncoder().encode(`${parts[0]}.${parts[1]}`),
    );
    if (!valid) return null;
  } catch {
    return null;
  }
  return { uid, email: String(payload?.email || "").trim().toLowerCase() };
}

// ─── Prompt and providers ───────────────────────────────────────────────────

function coordinatesOf(value) {
  const latitude = value?.latitude;
  const longitude = value?.longitude;
  if (typeof latitude !== "number" || typeof longitude !== "number") {
    return null;
  }
  if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) return null;
  if (latitude < -90 || latitude > 90) return null;
  if (longitude < -180 || longitude > 180) return null;
  return { latitude, longitude };
}

/// Great-circle distance between two points, in metres (haversine formula).
function distanceMetersBetween(latitude1, longitude1, latitude2, longitude2) {
  const earthRadiusMeters = 6371000;
  const radians = (degrees) => (degrees * Math.PI) / 180;
  const deltaLat = radians(latitude2 - latitude1);
  const deltaLon = radians(longitude2 - longitude1);
  const a =
    Math.sin(deltaLat / 2) * Math.sin(deltaLat / 2) +
    Math.cos(radians(latitude1)) *
      Math.cos(radians(latitude2)) *
      Math.sin(deltaLon / 2) *
      Math.sin(deltaLon / 2);
  return 2 * earthRadiusMeters * Math.asin(Math.min(1, Math.sqrt(a)));
}

function nearbyRadius(body) {
  const requested = Number(body?.radiusMeters);
  if (!Number.isFinite(requested) || requested <= 0) {
    return DEFAULT_NEARBY_RADIUS_METERS;
  }
  return Math.min(MAX_NEARBY_RADIUS_METERS, Math.max(1, requested));
}

function compactEntry(entry) {
  const ward = Number(entry?.ward);
  const coordinates = coordinatesOf(entry);
  return {
    id: String(entry?.id || "").trim(),
    category: String(entry?.category || "").trim(),
    ward: Number.isFinite(ward) ? ward : null,
    place: String(entry?.place || "").trim().slice(0, 80),
    createdAt: String(entry?.createdAt || ""),
    description: String(entry?.description || "")
      .replace(/\s+/g, " ")
      .trim()
      .slice(0, MAX_DESCRIPTION_IN_PROMPT),
    latitude: coordinates ? coordinates.latitude : null,
    longitude: coordinates ? coordinates.longitude : null,
  };
}

function buildDuplicatePrompt(target, candidates, { nearby = false } = {}) {
  return [
    "You are a moderation assistant for NagarSathi, a civic issue reporting app in Nepal.",
    "Compare the TARGET report with each CANDIDATE report and decide which candidates describe the same physical civic issue as the target (same problem at the same place, even if the wording is different).",
    "Be strict: reports about the same category in the same ward are NOT duplicates unless the text clearly points to the same issue. Related but separate issues are not duplicates.",
    ...(nearby
      ? [
          "The candidates share the target category and are within the check radius of the target. Keep only candidates that describe the same physical issue.",
        ]
      : []),
    "",
    `TARGET: ${JSON.stringify(target)}`,
    "",
    "CANDIDATES:",
    ...candidates.map((candidate) => JSON.stringify(candidate)),
    "",
    "Reply with JSON ONLY in this format:",
    '{"matches":[{"id":"<candidate id>","confidence":0.0,"reason":"<short reason, max 20 words>"}]}',
    "Rules:",
    "- Only include candidates with confidence >= 0.55, sorted highest first, at most 5.",
    "- Use only candidate ids from the CANDIDATES list.",
    "- confidence is a number from 0 to 1.",
    '- If nothing is a duplicate, return {"matches":[]}.',
  ].join("\n");
}

/// Models sometimes wrap JSON in a code fence despite instructions.
function parseAnswer(text) {
  if (typeof text !== "string" || !text.trim()) return null;
  let cleaned = text
    .trim()
    .replace(/^```(?:json)?/i, "")
    .replace(/```$/, "")
    .trim();
  try {
    const parsed = JSON.parse(cleaned);
    return parsed && typeof parsed === "object" ? parsed : null;
  } catch {
    const start = cleaned.indexOf("{");
    const end = cleaned.lastIndexOf("}");
    if (start < 0 || end <= start) return null;
    cleaned = cleaned.slice(start, end + 1);
    try {
      const parsed = JSON.parse(cleaned);
      return parsed && typeof parsed === "object" ? parsed : null;
    } catch {
      return null;
    }
  }
}

/// Collects Gemini API keys from GEMINI_API_KEY, GEMINI_API_KEY_1.._20 and
/// GEMINI_API_KEYS (comma or space separated). Duplicate keys are dropped.
export function geminiApiKeys(env) {
  const keys = [];
  const add = (value) => {
    if (typeof value !== "string") return;
    for (const part of value.split(/[\s,]+/)) {
      const key = part.trim();
      if (key && !keys.includes(key)) keys.push(key);
    }
  };
  add(env?.GEMINI_API_KEY);
  for (let slot = 1; slot <= GEMINI_KEY_SLOTS; slot += 1) {
    add(env?.[`GEMINI_API_KEY_${slot}`]);
  }
  add(env?.GEMINI_API_KEYS);
  return keys;
}

async function geminiJson(apiKey, parts, responseSchema, fetchImpl) {
  const response = await fetchImpl(
    `${GEMINI_ENDPOINT}/${GEMINI_MODEL}:generateContent`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "x-goog-api-key": apiKey,
      },
      body: JSON.stringify({
        contents: [{ role: "user", parts }],
        generationConfig: {
          temperature: 0,
          maxOutputTokens: 700,
          responseMimeType: "application/json",
          responseSchema,
        },
      }),
      signal: AbortSignal.timeout(PROVIDER_TIMEOUT_MS),
    },
  );
  if (!response.ok) {
    const error = new Error(`gemini-${response.status}`);
    error.geminiStatus = response.status;
    throw error;
  }
  const payload = await response.json().catch(() => null);
  const answerParts = payload?.candidates?.[0]?.content?.parts;
  const text = Array.isArray(answerParts)
    ? answerParts.map((part) => part?.text || "").join("")
    : "";
  const answer = parseAnswer(text);
  if (!answer) throw new Error("gemini-bad-json");
  return answer;
}

const MATCHES_SCHEMA = {
  type: "object",
  properties: {
    matches: {
      type: "array",
      items: {
        type: "object",
        properties: {
          id: { type: "string" },
          confidence: { type: "number" },
          reason: { type: "string" },
        },
        required: ["id", "confidence", "reason"],
      },
    },
  },
  required: ["matches"],
};

async function geminiAnswerWithKey(apiKey, prompt, fetchImpl) {
  return geminiJson(apiKey, [{ text: prompt }], MATCHES_SCHEMA, fetchImpl);
}

/// Tries each Gemini key in turn. Keys that hit quota or an auth error are put
/// on a cooldown and skipped first on later calls. Other keys are still tried
/// when a call fails, so one empty key never blocks the rest.
async function geminiWithKeys(keys, keyState, askWithKey, logger) {
  if (keys.length === 0) throw new Error("gemini-no-key");
  const now = Date.now();
  const ordered = keys
    .map((key) => ({ key, cooled: (keyState.get(key) || 0) > now }))
    .sort((a, b) => Number(a.cooled) - Number(b.cooled));
  let lastError = null;
  for (const entry of ordered) {
    try {
      const answer = await askWithKey(entry.key);
      keyState.delete(entry.key);
      return answer;
    } catch (error) {
      lastError = error;
      const status = Number(error?.geminiStatus || 0);
      logger.error?.("Gemini key failed.", {
        status: status || String(error?.message || error),
        keySlot: keys.indexOf(entry.key) + 1,
        ofKeys: keys.length,
      });
      if (!GEMINI_KEY_ERROR_STATUSES.has(status)) throw error;
      const cooldown =
        status === 429 ? GEMINI_QUOTA_COOLDOWN_MS : GEMINI_AUTH_COOLDOWN_MS;
      keyState.set(entry.key, Date.now() + cooldown);
    }
  }
  throw lastError || new Error("gemini-failed");
}

async function geminiAnswer(keys, keyState, prompt, fetchImpl, logger) {
  return geminiWithKeys(
    keys,
    keyState,
    (key) => geminiAnswerWithKey(key, prompt, fetchImpl),
    logger,
  );
}

async function groqAnswer(env, prompt, fetchImpl) {
  const response = await fetchImpl(GROQ_ENDPOINT, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${env.GROQ_API_KEY}`,
    },
    body: JSON.stringify({
      model: GROQ_MODEL,
      temperature: 0,
      max_tokens: 700,
      response_format: { type: "json_object" },
      messages: [{ role: "user", content: prompt }],
    }),
    signal: AbortSignal.timeout(PROVIDER_TIMEOUT_MS),
  });
  if (!response.ok) throw new Error(`groq-${response.status}`);
  const payload = await response.json().catch(() => null);
  const answer = parseAnswer(payload?.choices?.[0]?.message?.content || "");
  if (!answer) throw new Error("groq-bad-json");
  return answer;
}

function providerList(env, fetchImpl, geminiKeyState, logger) {
  const providers = [];
  const geminiKeys = geminiApiKeys(env);
  if (geminiKeys.length > 0) {
    providers.push({
      name: "gemini",
      ask: (prompt) =>
        geminiAnswer(geminiKeys, geminiKeyState, prompt, fetchImpl, logger),
    });
  }
  if (env?.GROQ_API_KEY) {
    providers.push({
      name: "groq",
      ask: (prompt) => groqAnswer(env, prompt, fetchImpl),
    });
  }
  return providers;
}

function normalizeMatches(answer, candidateById) {
  const raw = Array.isArray(answer?.matches) ? answer.matches : [];
  const seen = new Set();
  const matches = [];
  for (const entry of raw) {
    if (!entry || typeof entry !== "object") continue;
    const id = String(entry.id || "").trim();
    if (!candidateById.has(id) || seen.has(id)) continue;
    let confidence = Number(entry.confidence);
    if (!Number.isFinite(confidence)) continue;
    if (confidence > 1 && confidence <= 100) confidence /= 100;
    confidence = Math.min(1, Math.max(0, confidence));
    if (confidence < MIN_MATCH_CONFIDENCE) continue;
    seen.add(id);
    const reason = String(entry.reason || "")
      .replace(/\s+/g, " ")
      .trim()
      .slice(0, 180);
    matches.push({
      id,
      confidence: Math.round(confidence * 100) / 100,
      reason,
    });
  }
  matches.sort((a, b) => b.confidence - a.confidence);
  return matches.slice(0, MAX_MATCHES);
}

export function createDuplicateSuggestionHandler({
  fetch: fetchImpl = (...args) => fetch(...args),
  verifyToken = (token, env) =>
    verifyFirebaseIdToken(token, env, { fetch: fetchImpl }),
  logger = console,
} = {}) {
  // Shared per handler instance so a key that hits its quota stays on
  // cooldown for later requests in the same worker isolate.
  const geminiKeyState = new Map();
  return async function suggestDuplicates(request, env) {
    const idToken = readBearerToken(request);
    if (!idToken) {
      return json({ error: "Sign in to continue." }, 401);
    }
    const caller = await verifyToken(idToken, env).catch(() => null);
    if (!caller?.uid) {
      return json(
        { error: "Your session has expired. Sign in again." },
        401,
      );
    }

    const body = await parseJson(request);
    if (!body || typeof body !== "object") {
      return json({ error: "The request could not be read." }, 400);
    }
    const target = compactEntry(body.target);
    if (!REPORT_ID.test(target.id)) {
      return json({ error: "A valid target report is required." }, 400);
    }

    // When the target carries coordinates (the citizen wizard draft), the
    // worker itself keeps only same-category reports inside the radius. The
    // staff moderation flow sends no coordinates, so it checks every candidate.
    const radiusMeters = nearbyRadius(body);
    const nearbyOnly =
      target.latitude !== null && target.longitude !== null;
    const candidateById = new Map();
    const rawCandidates = Array.isArray(body.candidates) ? body.candidates : [];
    for (const raw of rawCandidates.slice(0, MAX_NEARBY_CANDIDATE_POOL)) {
      const entry = compactEntry(raw);
      if (!REPORT_ID.test(entry.id) || entry.id === target.id) continue;
      if (nearbyOnly) {
        if (entry.latitude === null || entry.longitude === null) continue;
        if (target.category && entry.category !== target.category) continue;
        const distance = distanceMetersBetween(
          target.latitude,
          target.longitude,
          entry.latitude,
          entry.longitude,
        );
        if (distance > radiusMeters) continue;
      }
      candidateById.set(entry.id, entry);
      if (candidateById.size >= MAX_CANDIDATES) break;
    }
    const candidates = [...candidateById.values()];
    if (candidates.length === 0) {
      return json({ matches: [], provider: null, candidatesChecked: 0 });
    }

    const providers = providerList(env, fetchImpl, geminiKeyState, logger);
    if (providers.length === 0) {
      return json(
        {
          error:
            "AI duplicate check is not configured. Add GEMINI_API_KEY or GROQ_API_KEY to the moderation worker.",
          code: "unconfigured",
        },
        503,
      );
    }

    const prompt = buildDuplicatePrompt(target, candidates, {
      nearby: nearbyOnly,
    });
    let answer = null;
    let providerName = null;
    for (const provider of providers) {
      try {
        answer = await provider.ask(prompt);
        providerName = provider.name;
        break;
      } catch (error) {
        logger.error?.("Duplicate suggestion failed.", {
          provider: provider.name,
          code: String(error?.message || error),
        });
      }
    }
    if (!answer) {
      return json(
        {
          error: "AI duplicate check is unavailable right now. Try again.",
          code: "unavailable",
        },
        502,
      );
    }

    return json({
      matches: normalizeMatches(answer, candidateById),
      provider: providerName,
      candidatesChecked: candidates.length,
    });
  };
}

// ─── Profile photo person check ──────────────────────────────────────────────

/// Reads the image type from the first bytes so a renamed file is still judged
/// by its real format. Returns "" when the bytes are not JPEG, PNG or WebP.
function imageMimeOf(bytes) {
  const at = (index) => bytes[index];
  if (bytes.length >= 3 && at(0) === 0xff && at(1) === 0xd8 && at(2) === 0xff) {
    return "image/jpeg";
  }
  if (
    bytes.length >= 8 &&
    at(0) === 0x89 &&
    at(1) === 0x50 &&
    at(2) === 0x4e &&
    at(3) === 0x47 &&
    at(4) === 0x0d &&
    at(5) === 0x0a &&
    at(6) === 0x1a &&
    at(7) === 0x0a
  ) {
    return "image/png";
  }
  if (
    bytes.length >= 12 &&
    at(0) === 0x52 &&
    at(1) === 0x49 &&
    at(2) === 0x46 &&
    at(3) === 0x46 &&
    at(8) === 0x57 &&
    at(9) === 0x45 &&
    at(10) === 0x42 &&
    at(11) === 0x50
  ) {
    return "image/webp";
  }
  return "";
}

/// Accepts raw base64 or a `data:image/...;base64,` string. Returns
/// `{ mimeType, base64 }` or null when the image is missing, too large or not
/// JPEG, PNG or WebP.
export function decodeAvatarImage(raw) {
  if (typeof raw !== "string") return null;
  let text = raw.trim();
  if (text.startsWith("data:")) {
    const match = /^data:image\/(?:png|jpe?g|webp);base64,/i.exec(text);
    if (!match) return null;
    text = text.slice(match[0].length);
  }
  text = text.replace(/\s+/g, "");
  if (!text || !/^[A-Za-z0-9+/]+={0,2}$/.test(text)) return null;
  let binary = "";
  try {
    binary = atob(text);
  } catch {
    return null;
  }
  if (!binary.length || binary.length > MAX_AVATAR_BYTES) return null;
  const bytes = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index += 1) {
    bytes[index] = binary.charCodeAt(index);
  }
  const mimeType = imageMimeOf(bytes);
  if (!mimeType) return null;
  return { mimeType, base64: text };
}

/// Checks one profile photo with Gemini vision. Answers `{ person, confidence,
/// provider }`. Photos that do not show a person clearly enough come back as
/// `person: false`.
export function createAvatarCheckHandler({
  fetch: fetchImpl = (...args) => fetch(...args),
  verifyToken = (token, env) =>
    verifyFirebaseIdToken(token, env, { fetch: fetchImpl }),
  logger = console,
} = {}) {
  const geminiKeyState = new Map();
  return async function checkAvatar(request, env) {
    const idToken = readBearerToken(request);
    if (!idToken) {
      return json({ error: "Sign in to continue." }, 401);
    }
    const caller = await verifyToken(idToken, env).catch(() => null);
    if (!caller?.uid) {
      return json(
        { error: "Your session has expired. Sign in again." },
        401,
      );
    }

    const body = await parseJson(request);
    if (!body || typeof body !== "object") {
      return json({ error: "The request could not be read." }, 400);
    }
    const image = decodeAvatarImage(body.imageBase64 ?? body.image);
    if (!image) {
      return json(
        { error: "Send a JPEG, PNG or WebP profile photo up to 5 MB." },
        400,
      );
    }

    const keys = geminiApiKeys(env);
    if (keys.length === 0) {
      return json(
        {
          error:
            "Profile photo check is not configured. Add GEMINI_API_KEY to the moderation worker.",
          code: "unconfigured",
        },
        503,
      );
    }

    let answer = null;
    try {
      answer = await geminiWithKeys(
        keys,
        geminiKeyState,
        (key) =>
          geminiJson(
            key,
            [
              { text: AVATAR_PROMPT },
              { inlineData: { mimeType: image.mimeType, data: image.base64 } },
            ],
            AVATAR_SCHEMA,
            fetchImpl,
          ),
        logger,
      );
    } catch (error) {
      logger.error?.("Profile photo check failed.", {
        code: String(error?.message || error),
      });
      return json(
        {
          error: "Profile photo check is unavailable right now. Try again.",
          code: "unavailable",
        },
        502,
      );
    }

    let confidence = Number(answer?.confidence);
    if (!Number.isFinite(confidence)) confidence = 0;
    if (confidence > 1 && confidence <= 100) confidence /= 100;
    confidence = Math.min(1, Math.max(0, confidence));
    const person = answer?.person === true && confidence >= MIN_PERSON_CONFIDENCE;
    return json({
      person,
      confidence: Math.round(confidence * 100) / 100,
      provider: "gemini",
    });
  };
}
