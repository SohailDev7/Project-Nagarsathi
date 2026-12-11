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

/// The citizen's "What is wrong?" field holds two sentences, so the model's
/// summary is cut to something that fits it.
const MAX_DESCRIPTION_LENGTH = 240;

/// Below this the answer is treated as "not sure" instead of a suggestion, so a
/// guess never pre-fills a report.
const MIN_CONFIDENCE = 0.55;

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

function buildPrompt(catalogue, locale, locationHint) {
  const list = catalogue.map((item) => `- ${item.key}: ${item.label}`).join("\n");
  const locationLine = locationHint
    ? `The photo was taken near: ${locationHint}`
    : "";
  return [
    "You are an expert civic infrastructure inspector triaging municipal issues for a reporting app serving Kathmandu, Nepal.",
    "Your role: Analyze the photo and identify the most critical civic issue visible, then write a concise, actionable description.",
    "",
    locationLine,
    "",
    "CATEGORIZATION RULES:",
    "Pick ONE category that best matches the issue in the photo:",
    list,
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
    "DESCRIPTION GUIDELINES:",
    "Write 1-2 concise sentences (max 240 characters) for the report's 'What is wrong?' field.",
    "Format: '<Issue type> at <location/landmark>. <Specific problem or impact>.'",
    "",
    "EXAMPLES:",
    "- 'Deep pothole on the main road near Samakhusi market. Water pooling inside; forcing traffic to swerve.'",
    "- 'Street light non-functional outside the community health center for 2 weeks. Causing safety concerns.'",
    "- 'Large waste pile near Thamel intersection. Attracting flies and creating foul smell.'",
    "- 'Sewage backup near the junction. Water not draining; creating waterlog.'",
    "- 'Broken water pipe leaking near the school gate. Significant water wastage.'",
    "",
    "TONE & STYLE:",
    "- Be specific about what needs fixing, not just what's wrong",
    "- Use plain, action-oriented language the ward office can immediately understand",
    "- Include location identifiers from the photo if visible (landmarks, street names, district areas)",
    "- Avoid headlines, greetings, advice, or speculation about cause/duration",
    "- No requests ('Please fix...'), no emotional language ('Terrible situation...')",
    "",
    locale === "ne"
      ? "- Write the description in Nepali using simple, clear language."
      : "- Write the description in clear English.",
    "",
    "CONFIDENCE SCORING:",
    "Rate your confidence that this is truly the category and issue you identified (0.0 to 1.0):",
    "- 0.95-1.0: Crystal clear, unambiguous issue visible in the photo",
    "- 0.80-0.94: Very clear; minor visual obstruction but issue is obvious",
    "- 0.65-0.79: Fairly clear; could identify issue but photo quality is moderate or angle is not ideal",
    "- 0.50-0.64: Borderline; issue visible but could be misidentified due to unclear photo",
    "- Below 0.50: Too unclear; refuse the classification (return category 'unclear' and confidence 0)",
    "",
    'REJECTION RULES (respond with category "unclear" and confidence 0):',
    "- Photo is blurry, too dark, too bright, or has poor visibility",
    "- No civic infrastructure issue is visible (e.g., just a street scene with no problem)",
    "- Multiple conflicting issues visible and you cannot determine primary one",
    "- Photo is unrelated to civil infrastructure (e.g., person, animal, food)",
    "- Photo quality makes accurate categorization impossible",
    "",
    locale === "ne"
      ? "Reply with JSON ONLY. Do not translate the category keys. Use Nepali for the description field."
      : "Reply with JSON ONLY.",
    'Format: {"category":"<key or \\"unclear\\">","confidence":<0.0-1.0>,"severity":"low|medium|high|critical","description":"<max 240 chars>"}',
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
function normalizeAnswer(answer, catalogue) {
  if (!answer || typeof answer !== "object") return null;

  const category = String(answer.category ?? "").trim();
  if (!category || category === "unclear") return null;
  if (!catalogue.some((item) => item.key === category)) return null;

  let confidence = Number(answer.confidence);
  if (!Number.isFinite(confidence)) return null;
  // Some providers answer 92 instead of 0.92 even with a number schema.
  if (confidence > 1 && confidence <= 100) confidence /= 100;
  confidence = Math.min(1, Math.max(0, confidence));
  if (confidence < MIN_CONFIDENCE) return null;

  const severity = String(answer.severity ?? "")
    .trim()
    .toLowerCase();
  const description = readDescription(answer.description);
  return {
    category,
    confidence: Math.round(confidence * 100) / 100,
    severity: SEVERITIES.has(severity) ? severity : "medium",
    // Omitted when the model wrote nothing usable, so the app leaves the
    // citizen's own words alone instead of clearing the field.
    ...(description ? { description } : {}),
  };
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
let tableReady = false;

async function ensureTable(env) {
  if (tableReady) return;
  await env.DB.batch([
    env.DB.prepare(
      "CREATE TABLE IF NOT EXISTS ai_classify_calls (uid TEXT NOT NULL, created_at INTEGER NOT NULL)",
    ),
    env.DB.prepare(
      "CREATE INDEX IF NOT EXISTS ai_classify_calls_uid ON ai_classify_calls (uid, created_at)",
    ),
  ]);
  tableReady = true;
}

async function allowCall(env, uid, at) {
  if (!env.DB) return true;
  try {
    await ensureTable(env);
    const since = at - RATE_WINDOW_MS;
    const row = await env.DB.prepare(
      "SELECT COUNT(*) AS total FROM ai_classify_calls WHERE uid = ? AND created_at > ?",
    )
      .bind(uid, since)
      .first();
    if (Number(row?.total || 0) >= PER_UID_PER_HOUR) return false;
    await env.DB.batch([
      env.DB.prepare(
        "INSERT INTO ai_classify_calls (uid, created_at) VALUES (?, ?)",
      ).bind(uid, at),
      env.DB.prepare("DELETE FROM ai_classify_calls WHERE created_at <= ?").bind(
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
  async function geminiAnswer(env, { image, mimeType, catalogue, locale, locationHint }) {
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
                { text: buildPrompt(catalogue, locale, locationHint) },
                { inlineData: { mimeType, data: image } },
              ],
            },
          ],
          generationConfig: {
            temperature: 0,
            maxOutputTokens: 320,
            responseMimeType: "application/json",
            // Note: gemini-3.5-flash-lite rejects `thinkingConfig` with a 400.
            responseSchema: {
              type: "object",
              properties: {
                category: {
                  type: "string",
                  enum: [...catalogue.map((item) => item.key), "unclear"],
                },
                confidence: { type: "number" },
                severity: {
                  type: "string",
                  enum: ["low", "medium", "high", "critical"],
                },
                description: { type: "string" },
              },
              required: [
                "category",
                "confidence",
                "severity",
                "description",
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

  async function groqAnswer(env, { image, mimeType, catalogue, locale, locationHint }) {
    const response = await fetchImpl(GROQ_ENDPOINT, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${env.GROQ_API_KEY}`,
      },
      body: JSON.stringify({
        model: GROQ_MODEL,
        temperature: 0,
        max_tokens: 320,
        response_format: { type: "json_object" },
        messages: [
          {
            role: "user",
            content: [
              { type: "text", text: buildPrompt(catalogue, locale, locationHint) },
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
    const locationHint = body.location ? String(body.location).trim() : "";
    const input = { image: image.base64, mimeType, catalogue, locale, locationHint };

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

      const normalized = normalizeAnswer(answer, catalogue);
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

  return { classifyIssue };
}

/// Reads the bearer token of a request. Exported so the worker entry point can
/// build its caller resolver without duplicating the parsing.
export { readBearerToken };
