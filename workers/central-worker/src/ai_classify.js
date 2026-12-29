// US-24 Smart Capture: the category and severity suggested by a report photo.
//
// The app never holds a provider key. This module is the only caller of the
// vision models: it authenticates the citizen with their Firebase ID token,
// meters calls per uid in D1, asks the first configured provider for strict
// JSON, and validates the answer against the live category catalogue the app
// sent, so a suggestion can never name a category the picker cannot show.
//
// Providers are tried in order. A provider that fails or times out falls
// through to the next one; if none answers — or nothing in the photo is
// classifiable with enough confidence — the endpoint returns `{ unclear: true }`
// and the app keeps manual selection (the AC's fallback path).
//
// Measured on a 217 KB photo: Gemini answers in 1.1-1.6 s, Groq's qwen3.8 in
// 0.7-0.9 s but its free tier rate-limits image requests quickly, which is why
// Gemini is asked first and Groq only covers a Gemini failure.
//
// To add another provider later, append it in `providerList()` and add its key
// to the README. Nothing else has to change.

const GEMINI_ENDPOINT =
  "https://generativelanguage.googleapis.com/v1beta/models";
// Retired upstream models (gemini-2.5-flash, llama-4-scout) answer 404, so the
// pinned names are checked against the live APIs whenever a key changes.
const GEMINI_MODEL = "gemini-3.5-flash-lite";
const GROQ_ENDPOINT = "https://api.groq.com/openai/v1/chat/completions";
const GROQ_MODEL = "qwen/qwen3.8-27b";

const MAX_IMAGE_BYTES = 4 * 1024 * 1024;
const MIN_IMAGE_BYTES = 1024;
const MAX_CATEGORIES = 40;
const MAX_KEY_LENGTH = 64;
const MAX_LABEL_LENGTH = 80;
const MAX_PLACE_LENGTH = 120;

/// Names the spot when the app could not, so a summary can say "near
/// Chabahil" instead of guessing. Never blocks a scan.
const NOMINATIM_ENDPOINT = "https://nominatim.openstreetmap.org";
const GEOCODE_TIMEOUT_MS = 5000;
const GEOCODE_USER_AGENT =
  "NagarSathi/1.0 (civic report photo reader; contact: sohailk2064@gmail.com)";

/// The citizen's "What is wrong?" field holds two sentences, so the model's
/// summary is cut to something that fits it.
const MAX_DESCRIPTION_LENGTH = 240;

/// At or above this the answer is a confident suggestion. Below it the answer
/// still comes back as a "best guess" the citizen confirms.
const MIN_CONFIDENCE = 0.55;

/// Below this the answer is treated as "not sure" instead of a guess, so junk
/// never pre-fills a report.
const BEST_GUESS_FLOOR = 0.25;

/// At most this many quick tags are suggested with one photo.
const MAX_QUICK_TAGS = 2;
const MAX_QUICK_TAG_OPTIONS = 40;

/// A staff summary reads a whole report description, so it gets a bigger cap
/// than the short photo summary.
const MAX_REPORT_TEXT_LENGTH = 2000;
const SUMMARY_PER_UID_PER_HOUR = 60;

/// A citizen scans a photo at most this many times an hour. One filing needs
/// one call, so this is generous for a person and cheap for the project.
const PER_UID_PER_HOUR = 20;
const RATE_WINDOW_MS = 60 * 60 * 1000;

/// There is no deadline on a suggestion; the app waits with a spinner. This is
/// only the ceiling for one provider attempt, so a hung request still falls
/// through to the next provider instead of holding the caller.
const PROVIDER_TIMEOUT_MS = 20000;

const SEVERITIES = new Set(["low", "medium", "high", "critical"]);
const MIME_TYPES = new Set(["image/jpeg", "image/png", "image/webp"]);

function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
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

/// The active catalogue the citizen can actually pick from. Keys stay short and
/// unique so a custom category cannot smuggle a prompt through its label.
function readCatalogue(raw) {
  if (!Array.isArray(raw)) return [];
  const seen = new Set();
  const catalogue = [];
  for (const entry of raw) {
    if (!entry || typeof entry !== "object") continue;
    const key = typeof entry.key === "string" ? entry.key.trim() : "";
    const label = typeof entry.label === "string" ? entry.label.trim() : key;
    if (!key || key.length > MAX_KEY_LENGTH) continue;
    if (!label || label.length > MAX_LABEL_LENGTH) continue;
    if (seen.has(key)) continue;
    seen.add(key);
    catalogue.push({ key, label });
    if (catalogue.length >= MAX_CATEGORIES) break;
  }
  return catalogue;
}

/// Quick tags the app can attach to a report for the chosen category. Keys stay
/// short and unique, same rules as the category catalogue.
function readQuickTags(raw) {
  if (!Array.isArray(raw)) return [];
  const seen = new Set();
  const tags = [];
  for (const entry of raw) {
    if (!entry || typeof entry !== "object") continue;
    const key = typeof entry.key === "string" ? entry.key.trim() : "";
    const label = typeof entry.label === "string" ? entry.label.trim() : key;
    if (!key || key.length > MAX_KEY_LENGTH) continue;
    if (!label || label.length > MAX_LABEL_LENGTH) continue;
    if (seen.has(key)) continue;
    seen.add(key);
    tags.push({ key, label });
    if (tags.length >= MAX_QUICK_TAG_OPTIONS) break;
  }
  return tags;
}

/// The exact spot the citizen pinned on the map, when the app sent one.
function readCoordinates(body) {
  const latitude = Number(body?.latitude);
  const longitude = Number(body?.longitude);
  if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) return null;
  if (Math.abs(latitude) > 90 || Math.abs(longitude) > 180) return null;
  return { latitude, longitude };
}

function coordinateText(coordinates) {
  if (!coordinates) return "";
  return `${coordinates.latitude.toFixed(5)}, ${coordinates.longitude.toFixed(5)}`;
}

/// The address the app already read from the pin. Cleaned and capped so it can
/// only be one short place line inside the prompt.
function readPlace(raw) {
  if (typeof raw !== "string") return "";
  return raw.replace(/\s+/g, " ").trim().slice(0, MAX_PLACE_LENGTH);
}

/// Turns the pin into a short place name (amenity, road, neighbourhood) for the
/// summary. A refused or slow lookup only loses the name, never the scan.
async function placeFromCoordinates(coordinates, fetchImpl) {
  if (!coordinates) return "";
  const query =
    `lat=${coordinates.latitude}&lon=${coordinates.longitude}` +
    "&format=jsonv2&zoom=18&addressdetails=1&accept-language=en";
  try {
    const response = await fetchImpl(`${NOMINATIM_ENDPOINT}/reverse?${query}`, {
      headers: {
        "User-Agent": GEOCODE_USER_AGENT,
        "Accept-Language": "en",
      },
      signal: AbortSignal.timeout(GEOCODE_TIMEOUT_MS),
    });
    if (!response.ok) return "";
    return readNominatimPlace(await response.json().catch(() => null));
  } catch {
    return "";
  }
}

/// "Chabahil, Chabahil Marg, Kathmandu": closest names first, no repeats.
function readNominatimPlace(payload) {
  if (!payload || typeof payload !== "object") return "";
  const address =
    payload.address && typeof payload.address === "object" ? payload.address : {};
  const parts = [
    payload.name,
    address.amenity,
    address.road,
    address.neighbourhood,
    address.suburb,
    address.city_district,
    address.village || address.town || address.city,
  ];
  const seen = new Set();
  const kept = [];
  for (const raw of parts) {
    if (typeof raw !== "string") continue;
    const value = raw.replace(/\s+/g, " ").trim();
    if (!value) continue;
    const key = value.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    kept.push(value);
  }
  return kept.join(", ").slice(0, MAX_PLACE_LENGTH);
}

/// The map pin of the report: place name plus the exact coordinates. The model
/// may name the place in the summary, but it must never contradict the pin.
function locationLines(location) {
  const place = readPlace(location?.place);
  const coordinates = coordinateText(location?.coordinates);
  if (!place && !coordinates) {
    return ["REPORT LOCATION: not sent by the app. Do not name a place."];
  }
  return [
    "REPORT LOCATION (the app's map pin for this report; it is correct):",
    place ? `- Place: ${place}` : "- Place: no name from the app",
    coordinates ? `- Exact coordinates: ${coordinates}` : "",
  ].filter(Boolean);
}

function buildPrompt(catalogue, locale, location, quickTags = []) {
  const list = catalogue.map((item) => `- ${item.key}: ${item.label}`).join("\n");
  return [
    "You are an expert civic infrastructure inspector triaging municipal issues for a reporting app serving Kathmandu, Nepal.",
    "Your job: read ONE photo of a civic problem, pick the best category, rate the urgency, and write the report summary the citizen can send without editing.",
    "",
    ...locationLines(location),
    "",
    "CATEGORIZATION RULES:",
    "Pick ONE category that best matches the issue in the photo:",
    list,
    "",
    ...(quickTags.length
      ? [
          "QUICK TAGS (pick 0 to 2 keys from this exact list; only tags clearly visible in the photo):",
          quickTags.map((item) => `- ${item.key}: ${item.label}`).join("\n"),
          'Reply with the chosen tag keys in "tags". An empty list is fine.',
        ]
      : ['Reply with an empty "tags" list.']),
    "",
    "SPECIFIC DETECTION GUIDANCE:",
    "- pothole: Cracked, damaged, or missing road surface; pits, holes, or uneven pavement",
    "- waste: Litter, garbage piles, dumping sites, overflowing bins, uncollected trash, plastic waste",
    "- streetlight: Broken, missing, non-functional, or dim street lights; exposed wiring; damaged poles",
    "- water: Leaking pipes, low water pressure, waterlogging, puddles, water loss, broken water supply",
    "- sewer: Blocked drains, overflowing sewage, damaged pipes, foul smell indicating drainage issues",
    "- tree: Dead trees, overgrown branches, damaged tree trunks, fallen trees blocking paths",
    "- other: Issues that don't fit above categories (e.g., broken benches, damaged signs, encroachments)",
    "",
    "SEVERITY ASSESSMENT (rate the urgency for the ward office):",
    "- critical: Immediate danger to life or safety",
    "  Examples: Exposed electrical wires, missing manhole covers, structural collapse, gas leaks, traffic hazard causing accidents",
    "- high: Affects service delivery or endangers health right now",
    "  Examples: Sewage overflow, complete water cutoff, streetlight out in high-traffic area, large debris blocking major road",
    "- medium: Clear damage requiring a maintenance visit; affects usability",
    "  Examples: Single pothole on side road, partially blocked drain, dim streetlight, minor water leak",
    "- low: Minor cosmetic damage; can be scheduled routine maintenance",
    "  Examples: Small crack in pavement, minor litter, single broken fence plank, faded paint",
    "",
    "SUMMARY RULES (the report's 'What is wrong?' field):",
    "Write ONE or TWO sentences, 240 characters at most, in this order:",
    "1. Name the issue and say where it is. Use the place or landmark from REPORT LOCATION, or a landmark you can clearly see in the photo.",
    "2. Say what harm it causes right now, in plain words.",
    "",
    "SUMMARY STYLE:",
    "- Keep the place short: one landmark or one street, not a full address.",
    "- Prefer the nearest landmark from REPORT LOCATION over a general area name.",
    "- Never write coordinates, distances, compass directions or ward numbers.",
    "- Never invent a street, building or landmark that is not in REPORT LOCATION and not visible in the photo.",
    "- Name what must be repaired, not only what is wrong.",
    "- Plain, action-oriented words the ward office understands at once.",
    "- No headline, greeting, advice, request, emotion, or guess about the cause or how long it has been like this.",
    "",
    "GOOD SUMMARIES:",
    "- 'Deep pothole on the road near Samakhusi Chowk. Water is pooling in it and vehicles are swerving into the opposite lane.'",
    "- 'Overflowing bin outside the Chabahil health post. Waste is spilling onto the footpath and blocking pedestrians.'",
    "- 'Street light out at the Kalanki junction. The crossing is dark at night and unsafe to walk through.'",
    "- 'Sewage flowing from the open drain near the school gate. The water is not draining and the smell is strong.'",
    "",
    "BAD SUMMARIES (never write like this):",
    "- 'There is a problem here that should be fixed.' (no issue, no place)",
    "- 'Pothole at 27.71719, 85.32400, 40 m north of the bus stop, Ward 16.' (coordinates, distances, ward)",
    "- 'Pothole near Rara Lake viewpoint.' (place not in REPORT LOCATION and not in the photo)",
    "- 'Please fix this terrible road soon.' (request and emotion, no location)",
    "",
    locale === "ne"
      ? "- Write the summary in simple Nepali. Keep the place name as it is on the map."
      : "- Write the summary in clear English.",
    "",
    "CONFIDENCE SCORING:",
    "Rate your confidence that this is truly the category and issue you identified (0.0 to 1.0):",
    "- 0.90-1.00: Crystal clear, unambiguous issue visible in the photo",
    "- 0.75-0.89: Very clear; minor visual obstruction but issue is obvious",
    "- 0.55-0.74: Fairly clear; photo quality or angle is not ideal but the issue is likely",
    "- 0.25-0.54: Rough guess from a poor photo; give your best guess with this lower score",
    '- Below 0.25: Too unclear to guess; return category "unclear" and confidence 0',
    "",
    'NOT A CIVIC ISSUE (respond with category "not-civic" and confidence 0):',
    "- Photo shows a person, a selfie, an animal, food, a document, an indoor room, or any subject that is not a public civic problem",
    "- A normal street, building or object with no visible problem at all",
    "",
    'UNCLEAR PHOTO (respond with category "unclear" and confidence 0):',
    "- Photo is blurry, too dark or too bright to read the issue",
    "- Multiple conflicting issues are visible and no single one is the main problem",
    "",
    locale === "ne"
      ? "Reply with JSON ONLY. Do not translate the category keys. Use Nepali for the description field."
      : "Reply with JSON ONLY.",
    'Format: {"category":"<key or \\"unclear\\" or \\"not-civic\\">","confidence":<0.0-1.0>,"severity":"low|medium|high|critical","description":"<1-2 sentences naming the place, max 240 chars>","tags":["<quick tag key>"]}',
  ]
    .filter(Boolean)
    .join("\n");
}

/// Models occasionally wrap JSON in a code fence despite instructions.
function parseAnswer(text) {
  if (typeof text !== "string" || !text.trim()) return null;
  const cleaned = text
    .trim()
    .replace(/^```(?:json)?/i, "")
    .replace(/```$/, "")
    .trim();
  try {
    const parsed = JSON.parse(cleaned);
    return parsed && typeof parsed === "object" ? parsed : null;
  } catch {
    return null;
  }
}

/// Keeps only an answer the app can use: a real catalogue key, a confidence the
/// citizen should see, and a severity the ward triage understands.
function normalizeAnswer(answer, catalogue, quickTags = []) {
  if (!answer || typeof answer !== "object") return null;

  const category = String(answer.category ?? "").trim();
  if (!category || category === "unclear") return null;
  if (!catalogue.some((item) => item.key === category)) return null;

  let confidence = Number(answer.confidence);
  if (!Number.isFinite(confidence)) return null;
  // Some providers answer 92 instead of 0.92 even with a number schema.
  if (confidence > 1 && confidence <= 100) confidence /= 100;
  confidence = Math.min(1, Math.max(0, confidence));
  if (confidence < BEST_GUESS_FLOOR) return null;

  const severity = String(answer.severity ?? "")
    .trim()
    .toLowerCase();
  const description = readDescription(answer.description);
  const tags = readTagKeys(answer.tags, quickTags);
  return {
    category,
    confidence: Math.round(confidence * 100) / 100,
    severity: SEVERITIES.has(severity) ? severity : "medium",
    // Below the confident line the app shows this as a "best guess" and asks
    // the citizen to confirm it.
    uncertain: confidence < MIN_CONFIDENCE,
    // Omitted when the model wrote nothing usable, so the app leaves the
    // citizen's own words alone instead of clearing the field.
    ...(description ? { description } : {}),
    ...(tags.length ? { tags } : {}),
  };
}

/// Keeps only quick tags the app sent, without repeats, at most two.
function readTagKeys(raw, quickTags) {
  if (!Array.isArray(raw) || !quickTags.length) return [];
  const allowed = new Set(quickTags.map((item) => item.key));
  const tags = [];
  for (const value of raw) {
    if (typeof value !== "string") continue;
    const key = value.trim();
    if (!key || !allowed.has(key) || tags.includes(key)) continue;
    tags.push(key);
    if (tags.length >= MAX_QUICK_TAGS) break;
  }
  return tags;
}

/// A staff summary reads a whole report description, cleaned and capped.
function readReportText(raw) {
  if (typeof raw !== "string") return "";
  return raw.replace(/\s+/g, " ").trim().slice(0, MAX_REPORT_TEXT_LENGTH);
}

function buildSummaryPrompt(input) {
  const lines = [
    "You help a ward officer triage a citizen's civic report in Kathmandu, Nepal.",
    "Read the report and write a short briefing for the officer.",
    "Write TWO short sentences, 220 characters at most:",
    "1. What the problem is and where, using only the report details.",
    "2. The first action the ward office should take.",
    "Rules:",
    "- Use only facts in the report. Never invent a place, cause or extra damage.",
    "- Plain, direct words. No greeting, no request, no emotion.",
    "- Do not write coordinates, distances or compass directions.",
    `- Category: ${input.category}`,
  ];
  if (input.priority) lines.push(`- Priority: ${input.priority}`);
  if (input.ward) lines.push(`- Ward: ${input.ward}`);
  if (input.location) lines.push(`- Place: ${input.location}`);
  lines.push(`- Report: ${input.description}`);
  lines.push(
    input.locale === "ne"
      ? "- Write in simple Nepali. Keep place names as they are."
      : "- Write in clear English.",
  );
  lines.push('Reply with JSON ONLY: {"summary":"<two sentences, max 220 chars>"}');
  return lines.join("\n");
}

/// The model's summary, cleaned into the one paragraph the app's text field
/// expects. Anything longer than two sentences is cut at the sentence end so a
/// half-sentence never reaches the form.
function readDescription(raw) {
  if (typeof raw !== "string") return "";
  const text = raw.replace(/\s+/g, " ").trim();
  if (!text) return "";
  if (text.length <= MAX_DESCRIPTION_LENGTH) return text;
  const head = text.slice(0, MAX_DESCRIPTION_LENGTH);
  const sentenceEnd = Math.max(
    head.lastIndexOf(". "),
    head.lastIndexOf("! "),
    head.lastIndexOf("? "),
  );
  if (sentenceEnd > 0) return head.slice(0, sentenceEnd + 1).trim();
  // No sentence end inside the limit: cut at the last whole word instead of
  // leaving a half-word in the form.
  const space = head.lastIndexOf(" ");
  return `${(space > 0 ? head.slice(0, space) : head).trim()}…`;
}

function decodeImage(raw) {
  if (typeof raw !== "string") return null;
  const value = raw.replace(/^data:[^,]+,/, "").trim();
  if (!value || value.length > MAX_IMAGE_BYTES * 1.4) return null;
  let bytes;
  try {
    bytes = atob(value);
  } catch {
    return null;
  }
  if (bytes.length > MAX_IMAGE_BYTES) return null;
  return { base64: value, size: bytes.length };
}

// Metering lives in D1 so one client cannot spend the project's credits. A
// database hiccup must never break the feature, so a failed meter allows the
// call.
const tablesReady = new Set();

async function ensureTable(env, table = "ai_classify_calls") {
  if (tablesReady.has(table)) return;
  await env.DB.batch([
    env.DB.prepare(
      `CREATE TABLE IF NOT EXISTS ${table} (uid TEXT NOT NULL, created_at INTEGER NOT NULL)`,
    ),
    env.DB.prepare(
      `CREATE INDEX IF NOT EXISTS ${table}_uid ON ${table} (uid, created_at)`,
    ),
  ]);
  tablesReady.add(table);
}

async function ensureFeedbackTable(env) {
  if (tablesReady.has("ai_feedback")) return;
  await env.DB.prepare(
    "CREATE TABLE IF NOT EXISTS ai_feedback (uid TEXT NOT NULL, vote TEXT NOT NULL, category TEXT, confidence REAL, severity TEXT, provider TEXT, created_at INTEGER NOT NULL)",
  ).run();
  tablesReady.add("ai_feedback");
}

async function allowCall(
  env,
  uid,
  at,
  { table = "ai_classify_calls", limit = PER_UID_PER_HOUR } = {},
) {
  if (!env.DB) return true;
  try {
    await ensureTable(env, table);
    const since = at - RATE_WINDOW_MS;
    const row = await env.DB.prepare(
      `SELECT COUNT(*) AS total FROM ${table} WHERE uid = ? AND created_at > ?`,
    )
      .bind(uid, since)
      .first();
    if (Number(row?.total || 0) >= limit) return false;
    await env.DB.batch([
      env.DB.prepare(
        `INSERT INTO ${table} (uid, created_at) VALUES (?, ?)`,
      ).bind(uid, at),
      env.DB.prepare(`DELETE FROM ${table} WHERE created_at <= ?`).bind(
        since,
      ),
    ]);
    return true;
  } catch {
    return true;
  }
}

export function createIssueClassifyHandlers({
  callerFor,
  fetch: fetchImpl = (...args) => fetch(...args),
  now = Date.now,
  logger = console,
}) {
  async function geminiAnswer(
    env,
    { image, mimeType, catalogue, locale, location, quickTags = [] },
  ) {
    const response = await fetchImpl(
      `${GEMINI_ENDPOINT}/${GEMINI_MODEL}:generateContent`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "x-goog-api-key": env.GEMINI_API_KEY,
        },
        body: JSON.stringify({
          contents: [
            {
              role: "user",
              parts: [
                { text: buildPrompt(catalogue, locale, location, quickTags) },
                { inlineData: { mimeType, data: image } },
              ],
            },
          ],
          generationConfig: {
            temperature: 0,
            maxOutputTokens: 420,
            responseMimeType: "application/json",
            // Note: gemini-3.5-flash-lite rejects `thinkingConfig` with a 400.
            responseSchema: {
              type: "object",
              properties: {
                category: {
                  type: "string",
                  enum: [
                    ...catalogue.map((item) => item.key),
                    "unclear",
                    "not-civic",
                  ],
                },
                confidence: { type: "number" },
                severity: {
                  type: "string",
                  enum: ["low", "medium", "high", "critical"],
                },
                description: { type: "string" },
                ...(quickTags.length
                  ? {
                      tags: {
                        type: "array",
                        items: {
                          type: "string",
                          enum: quickTags.map((item) => item.key),
                        },
                      },
                    }
                  : {}),
              },
              required: [
                "category",
                "confidence",
                "severity",
                "description",
                ...(quickTags.length ? ["tags"] : []),
              ],
            },
          },
        }),
        signal: AbortSignal.timeout(PROVIDER_TIMEOUT_MS),
      },
    );
    if (!response.ok) throw new Error(`gemini-${response.status}`);
    const payload = await response.json().catch(() => null);
    const parts = payload?.candidates?.[0]?.content?.parts;
    const text = Array.isArray(parts)
      ? parts.map((part) => part?.text || "").join("")
      : "";
    return parseAnswer(text);
  }

  async function groqAnswer(
    env,
    { image, mimeType, catalogue, locale, location, quickTags = [] },
  ) {
    const response = await fetchImpl(GROQ_ENDPOINT, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${env.GROQ_API_KEY}`,
      },
      body: JSON.stringify({
        model: GROQ_MODEL,
        temperature: 0,
        max_tokens: 420,
        response_format: { type: "json_object" },
        messages: [
          {
            role: "user",
            content: [
              { type: "text", text: buildPrompt(catalogue, locale, location, quickTags) },
              {
                type: "image_url",
                image_url: { url: `data:${mimeType};base64,${image}` },
              },
            ],
          },
        ],
      }),
      signal: AbortSignal.timeout(PROVIDER_TIMEOUT_MS),
    });
    if (!response.ok) throw new Error(`groq-${response.status}`);
    const payload = await response.json().catch(() => null);
    return parseAnswer(payload?.choices?.[0]?.message?.content || "");
  }

  function providerList(env) {
    const providers = [];
    if (env.GEMINI_API_KEY) {
      providers.push({
        name: "gemini",
        ask: (input) => geminiAnswer(env, input),
      });
    }
    if (env.GROQ_API_KEY) {
      providers.push({ name: "groq", ask: (input) => groqAnswer(env, input) });
    }
    return providers;
  }

  async function classifyIssue(request, env) {
    const caller = await callerFor(request, env);
    if (caller.response) return caller.response;

    const body = await parseJson(request);
    if (!body) return json({ error: "The request could not be read." }, 400);

    const mimeType = String(body.mimeType || "image/jpeg")
      .trim()
      .toLowerCase();
    if (!MIME_TYPES.has(mimeType)) {
      return json({ error: "Send a JPEG, PNG or WebP photo." }, 400);
    }

    const image = decodeImage(body.image);
    if (!image) {
      return json(
        { error: "Send one photo of at most 4 MB.", code: "bad-image" },
        400,
      );
    }
    // A thumbnail-sized photo cannot be classified; do not spend a call on it.
    if (image.size < MIN_IMAGE_BYTES) {
      return json({
        unclear: true,
        reason: "too-small",
        provider: null,
        latencyMs: 0,
      });
    }

    const catalogue = readCatalogue(body.categories);
    if (!catalogue.length) {
      return json({ error: "Send the category list." }, 400);
    }
    const quickTags = readQuickTags(body.quickTags);

    const providers = providerList(env);
    if (!providers.length) {
      return json(
        { error: "AI suggestions are not configured.", code: "unconfigured" },
        503,
      );
    }

    const at = now();
    if (!(await allowCall(env, caller.uid, at))) {
      return json(
        { error: "Too many photo scans. Try again later.", code: "rate-limited" },
        429,
      );
    }

    const locale = body.language === "ne" ? "ne" : "en";
    // The app sends the address it read from the pin. When the pin has no name
    // yet, the coordinates name the spot, so the summary can still say where.
    const coordinates = readCoordinates(body);
    const place =
      readPlace(body.location) ||
      (await placeFromCoordinates(coordinates, fetchImpl));
    const location = { place, coordinates };
    const input = {
      image: image.base64,
      mimeType,
      catalogue,
      locale,
      location,
      quickTags,
    };

    for (const provider of providers) {
      const started = now();
      let answer;
      try {
        answer = await provider.ask(input);
      } catch (error) {
        logger.error("Photo classification failed.", {
          provider: provider.name,
          code: String(error?.message || error),
        });
        continue;
      }

      // A photo that is not a civic issue gets its own answer, so the app can
      // say so instead of the generic "could not read" line.
      if (String(answer?.category ?? "").trim().toLowerCase() === "not-civic") {
        return json({
          unclear: true,
          reason: "not-civic",
          provider: provider.name,
          latencyMs: now() - started,
        });
      }

      const normalized = normalizeAnswer(answer, catalogue, quickTags);
      if (!normalized) {
        // The model looked and was not sure: another provider would not see
        // more in the same photo, so the citizen gets manual selection now.
        return json({
          unclear: true,
          reason: "not-sure",
          provider: provider.name,
          latencyMs: now() - started,
        });
      }

      return json({
        ...normalized,
        provider: provider.name,
        latencyMs: now() - started,
      });
    }

    return json({
      unclear: true,
      reason: "unavailable",
      provider: null,
      latencyMs: null,
    });
  }

  async function geminiSummary(env, prompt) {
    const response = await fetchImpl(
      `${GEMINI_ENDPOINT}/${GEMINI_MODEL}:generateContent`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "x-goog-api-key": env.GEMINI_API_KEY,
        },
        body: JSON.stringify({
          contents: [{ role: "user", parts: [{ text: prompt }] }],
          generationConfig: {
            temperature: 0.2,
            maxOutputTokens: 300,
            responseMimeType: "application/json",
            responseSchema: {
              type: "object",
              properties: { summary: { type: "string" } },
              required: ["summary"],
            },
          },
        }),
        signal: AbortSignal.timeout(PROVIDER_TIMEOUT_MS),
      },
    );
    if (!response.ok) throw new Error(`gemini-${response.status}`);
    const payload = await response.json().catch(() => null);
    const parts = payload?.candidates?.[0]?.content?.parts;
    const text = Array.isArray(parts)
      ? parts.map((part) => part?.text || "").join("")
      : "";
    return parseAnswer(text);
  }

  async function groqSummary(env, prompt) {
    const response = await fetchImpl(GROQ_ENDPOINT, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${env.GROQ_API_KEY}`,
      },
      body: JSON.stringify({
        model: GROQ_MODEL,
        temperature: 0.2,
        max_tokens: 300,
        response_format: { type: "json_object" },
        messages: [{ role: "user", content: prompt }],
      }),
      signal: AbortSignal.timeout(PROVIDER_TIMEOUT_MS),
    });
    if (!response.ok) throw new Error(`groq-${response.status}`);
    const payload = await response.json().catch(() => null);
    return parseAnswer(payload?.choices?.[0]?.message?.content || "");
  }

  function summaryProviders(env) {
    const providers = [];
    if (env.GEMINI_API_KEY) {
      providers.push({
        name: "gemini",
        ask: (prompt) => geminiSummary(env, prompt),
      });
    }
    if (env.GROQ_API_KEY) {
      providers.push({ name: "groq", ask: (prompt) => groqSummary(env, prompt) });
    }
    return providers;
  }

  /// A short text briefing for a ward officer on the case detail screen. It
  /// reads the report text only; no photo is sent.
  async function summarizeReport(request, env) {
    const caller = await callerFor(request, env);
    if (caller.response) return caller.response;

    const body = await parseJson(request);
    if (!body) return json({ error: "The request could not be read." }, 400);

    const description = readReportText(body.description);
    if (!description) {
      return json({ error: "Send the report description." }, 400);
    }
    const category = readPlace(body.categoryLabel) || readPlace(body.category);
    if (!category) return json({ error: "Send the report category." }, 400);

    const providers = summaryProviders(env);
    if (!providers.length) {
      return json(
        { error: "AI summaries are not configured.", code: "unconfigured" },
        503,
      );
    }

    const at = now();
    if (
      !(await allowCall(env, caller.uid, at, {
        table: "ai_summary_calls",
        limit: SUMMARY_PER_UID_PER_HOUR,
      }))
    ) {
      return json(
        { error: "Too many summaries. Try again later.", code: "rate-limited" },
        429,
      );
    }

    const locale = body.language === "ne" ? "ne" : "en";
    const prompt = buildSummaryPrompt({
      description,
      category,
      priority: readPlace(body.priority),
      ward: Number.isFinite(Number(body.ward)) && Number(body.ward) > 0
        ? Number(body.ward)
        : null,
      location: readPlace(body.location),
      locale,
    });

    for (const provider of providers) {
      const started = now();
      let answer;
      try {
        answer = await provider.ask(prompt);
      } catch (error) {
        logger.error("Report summary failed.", {
          provider: provider.name,
          code: String(error?.message || error),
        });
        continue;
      }
      const summary = readDescription(answer?.summary);
      if (!summary) continue;
      return json({
        summary,
        provider: provider.name,
        latencyMs: now() - started,
      });
    }

    return json(
      { error: "AI summary is not available right now.", code: "unavailable" },
      503,
    );
  }

  /// A quick thumbs up or down on a suggestion. Stored for quality review; a
  /// database hiccup never fails the citizen's tap.
  async function recordFeedback(request, env) {
    const caller = await callerFor(request, env);
    if (caller.response) return caller.response;

    const body = await parseJson(request);
    if (!body) return json({ error: "The request could not be read." }, 400);

    const vote = String(body.vote ?? "").trim().toLowerCase();
    if (vote !== "up" && vote !== "down") {
      return json({ error: "Send up or down." }, 400);
    }

    if (env.DB) {
      try {
        await ensureFeedbackTable(env);
        const confidence = Number(body.confidence);
        await env.DB.prepare(
          "INSERT INTO ai_feedback (uid, vote, category, confidence, severity, provider, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)",
        )
          .bind(
            caller.uid,
            vote,
            readPlace(body.category),
            Number.isFinite(confidence) ? confidence : null,
            readPlace(body.severity),
            readPlace(body.provider),
            now(),
          )
          .run();
      } catch {
        // Feedback is a nice-to-have; never fail the tap.
      }
    }
    return json({ ok: true });
  }

  return { classifyIssue, summarizeReport, recordFeedback };
}

/// Reads the bearer token of a request. Exported so the worker entry point can
/// build its caller resolver without duplicating the parsing.
export { readBearerToken };
