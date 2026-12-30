import assert from "node:assert/strict";
import test from "node:test";

import {
  createAvatarCheckHandler,
  createDuplicateSuggestionHandler,
  decodeAvatarImage,
  geminiApiKeys,
  verifyFirebaseIdToken,
} from "../src/ai.js";
import worker from "../src/index.js";

const NOW = Date.UTC(2026, 11, 21, 10, 0, 0);

const TARGET = {
  id: "rep_1",
  category: "sanitation",
  ward: 16,
  place: "Ward office gate",
  createdAt: "2026-12-20T09:00:00.000Z",
  description: "Overflowing dumpster outside the ward office.",
};

const CANDIDATES = [
  {
    id: "rep_2",
    category: "sanitation",
    ward: 16,
    place: "Ward office gate",
    createdAt: "2026-12-19T09:00:00.000Z",
    description: "Garbage bin overflowing by the ward office gate.",
  },
  {
    id: "rep_3",
    category: "streetlight",
    ward: 16,
    place: "Corner",
    createdAt: "2026-12-18T09:00:00.000Z",
    description: "Street light not working on the corner.",
  },
];

function fixture({
  aiMatches = [],
  geminiStatus = 200,
  geminiStatusByKey = {},
  groqStatus = 200,
  envOverrides = {},
  caller = { uid: "admin-1", email: "admin@nagarsathi.app" },
} = {}) {
  const calls = [];
  const fetchImpl = (url, init = {}) => {
    calls.push({ url, init });
    if (url.includes("generativelanguage.googleapis.com")) {
      const apiKey = init.headers?.["x-goog-api-key"];
      const status = geminiStatusByKey[apiKey] ?? geminiStatus;
      if (status !== 200) {
        return Promise.resolve(new Response("", { status }));
      }
      return Promise.resolve(
        Response.json({
          candidates: [
            {
              content: {
                parts: [{ text: JSON.stringify({ matches: aiMatches }) }],
              },
            },
          ],
        }),
      );
    }
    if (url.includes("api.groq.com")) {
      if (groqStatus !== 200) {
        return Promise.resolve(new Response("", { status: groqStatus }));
      }
      return Promise.resolve(
        Response.json({
          choices: [{ message: { content: JSON.stringify({ matches: aiMatches }) } }],
        }),
      );
    }
    return Promise.resolve(new Response("", { status: 404 }));
  };

  const suggest = createDuplicateSuggestionHandler({
    fetch: fetchImpl,
    verifyToken: async () => caller,
    logger: { error() {} },
  });

  const env = {
    GEMINI_API_KEY: "gemini-key",
    ...envOverrides,
  };
  return { suggest, env, calls };
}

function request(body, { token = "staff-token" } = {}) {
  const headers = { "Content-Type": "application/json" };
  if (token) headers.Authorization = `Bearer ${token}`;
  return new Request("https://moderation.test/duplicate-candidates", {
    method: "POST",
    headers,
    body: JSON.stringify(body),
  });
}

const BODY = { target: TARGET, candidates: CANDIDATES };

test("duplicate suggestions asks Gemini and keeps only valid, confident matches", async () => {
  const f = fixture({
    aiMatches: [
      { id: "rep_2", confidence: 0.87, reason: "Same overflowing bin at the ward office." },
      { id: "rep_3", confidence: 0.3, reason: "Different issue." },
      { id: "rep_999", confidence: 0.99, reason: "Not a real candidate." },
      { id: "rep_1", confidence: 0.9, reason: "Target must be ignored." },
    ],
  });

  const response = await f.suggest(request(BODY), f.env);
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.provider, "gemini");
  assert.equal(payload.candidatesChecked, 2);
  assert.deepEqual(payload.matches, [
    {
      id: "rep_2",
      confidence: 0.87,
      reason: "Same overflowing bin at the ward office.",
    },
  ]);

  assert.equal(f.calls.length, 1);
  assert.equal(f.calls[0].init.headers["x-goog-api-key"], "gemini-key");
  const sent = JSON.parse(f.calls[0].init.body);
  const prompt = sent.contents[0].parts[0].text;
  assert.match(prompt, /Overflowing dumpster outside the ward office/);
  assert.match(prompt, /Garbage bin overflowing/);
});

test("duplicate suggestions check only same-category reports under 100 m when the target has coordinates", async () => {
  const target = {
    id: "draft",
    category: "pothole",
    ward: 10,
    place: "School gate",
    createdAt: "2026-12-21T09:00:00.000Z",
    description: "Deep pothole beside the school gate.",
    latitude: 27.7172,
    longitude: 85.324,
  };
  const near = {
    id: "rep_near",
    category: "pothole",
    ward: 10,
    place: "School gate",
    createdAt: "2026-12-20T09:00:00.000Z",
    description: "Pothole in front of the school gate.",
    latitude: 27.7175, // about 33 m north
    longitude: 85.324,
  };
  const far = {
    id: "rep_far",
    category: "pothole",
    ward: 10,
    place: "School gate",
    createdAt: "2026-12-20T08:00:00.000Z",
    description: "Pothole near the school gate.",
    latitude: 27.7188, // about 178 m north
    longitude: 85.324,
  };
  const otherCategory = {
    id: "rep_waste",
    category: "waste",
    ward: 10,
    place: "School gate",
    createdAt: "2026-12-20T07:00:00.000Z",
    description: "Garbage pile beside the school gate.",
    latitude: 27.7173,
    longitude: 85.324,
  };
  const noLocation = {
    id: "rep_plain",
    category: "pothole",
    ward: 10,
    place: "School gate",
    createdAt: "2026-12-20T06:00:00.000Z",
    description: "Pothole by the school gate.",
  };

  const f = fixture({
    aiMatches: [
      { id: "rep_near", confidence: 0.9, reason: "Same pothole at the gate." },
      { id: "rep_far", confidence: 0.9, reason: "Far away." },
      { id: "rep_waste", confidence: 0.9, reason: "Other category." },
      { id: "rep_plain", confidence: 0.9, reason: "No location." },
    ],
  });
  const response = await f.suggest(
    request({
      target,
      candidates: [near, far, otherCategory, noLocation],
      radiusMeters: 100,
    }),
    f.env,
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.candidatesChecked, 1);
  assert.deepEqual(payload.matches, [
    { id: "rep_near", confidence: 0.9, reason: "Same pothole at the gate." },
  ]);
  const sent = JSON.parse(f.calls[0].init.body);
  const prompt = sent.contents[0].parts[0].text;
  assert.match(prompt, /rep_near/);
  assert.doesNotMatch(prompt, /rep_far/);
  assert.doesNotMatch(prompt, /rep_waste/);
  assert.doesNotMatch(prompt, /rep_plain/);
});

test("duplicate suggestions default to a 100 m radius and accept a wider one", async () => {
  const target = {
    id: "draft",
    category: "pothole",
    description: "Pothole beside the school gate.",
    latitude: 27.7172,
    longitude: 85.324,
  };
  const mid = {
    id: "rep_mid",
    category: "pothole",
    description: "Pothole beside the school gate.",
    latitude: 27.7188, // about 178 m north
    longitude: 85.324,
  };
  const f = fixture({
    aiMatches: [{ id: "rep_mid", confidence: 0.8, reason: "Same pothole." }],
  });

  const defaultCheck = await f.suggest(
    request({ target, candidates: [mid] }),
    f.env,
  );
  assert.equal((await defaultCheck.json()).candidatesChecked, 0);
  assert.equal(f.calls.length, 0);

  const wide = await f.suggest(
    request({ target, candidates: [mid], radiusMeters: 300 }),
    f.env,
  );
  const payload = await wide.json();
  assert.equal(payload.candidatesChecked, 1);
  assert.equal(payload.matches[0].id, "rep_mid");
});

test("duplicate suggestions fall back to Groq when Gemini fails", async () => {
  const f = fixture({
    geminiStatus: 500,
    aiMatches: [{ id: "rep_2", confidence: 0.9, reason: "Same bin." }],
    envOverrides: { GROQ_API_KEY: "groq-key" },
  });

  const response = await f.suggest(request(BODY), f.env);
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.provider, "groq");
  assert.equal(payload.matches[0].id, "rep_2");
  assert.equal(f.calls.length, 2);
  assert.match(f.calls[1].url, /api\.groq\.com/);
  assert.equal(f.calls[1].init.headers.Authorization, "Bearer groq-key");
});

test("duplicate suggestions rotate to the next Gemini key after a quota error", async () => {
  const f = fixture({
    geminiStatusByKey: { "key-1": 429 },
    aiMatches: [{ id: "rep_2", confidence: 0.91, reason: "Same bin." }],
    envOverrides: {
      GEMINI_API_KEY: "key-1",
      GEMINI_API_KEY_2: "key-2",
    },
  });

  const response = await f.suggest(request(BODY), f.env);
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.provider, "gemini");
  assert.equal(payload.matches[0].id, "rep_2");
  assert.equal(f.calls.length, 2);
  assert.equal(f.calls[0].init.headers["x-goog-api-key"], "key-1");
  assert.equal(f.calls[1].init.headers["x-goog-api-key"], "key-2");

  // The next request skips the key that hit its quota.
  const second = await f.suggest(request(BODY), f.env);
  assert.equal(second.status, 200);
  assert.equal(f.calls.length, 3);
  assert.equal(f.calls[2].init.headers["x-goog-api-key"], "key-2");
});

test("duplicate suggestions try all 13 Gemini key slots before Groq", async () => {
  const envOverrides = { GEMINI_API_KEY: "key-1" };
  const geminiStatusByKey = { "key-1": 429 };
  for (let slot = 2; slot <= 13; slot += 1) {
    envOverrides[`GEMINI_API_KEY_${slot}`] = `key-${slot}`;
    geminiStatusByKey[`key-${slot}`] = 429;
  }
  geminiStatusByKey[`key-13`] = 200;

  const f = fixture({
    geminiStatusByKey,
    aiMatches: [{ id: "rep_2", confidence: 0.88, reason: "Same bin." }],
    envOverrides,
  });
  assert.equal(geminiApiKeys(f.env).length, 13);

  const response = await f.suggest(request(BODY), f.env);
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.provider, "gemini");
  assert.equal(f.calls.length, 13);
  assert.equal(f.calls[12].init.headers["x-goog-api-key"], "key-13");
});

test("duplicate suggestions use Groq when every Gemini key is out of quota", async () => {
  const f = fixture({
    geminiStatus: 429,
    aiMatches: [{ id: "rep_2", confidence: 0.9, reason: "Same bin." }],
    envOverrides: {
      GEMINI_API_KEY: "key-1",
      GEMINI_API_KEY_2: "key-2",
      GROQ_API_KEY: "groq-key",
    },
  });

  const response = await f.suggest(request(BODY), f.env);
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.provider, "groq");
  assert.equal(f.calls.length, 3);
  assert.match(f.calls[2].url, /api\.groq\.com/);
});

test("duplicate suggestions report missing provider keys as unconfigured", async () => {
  const f = fixture({ envOverrides: { GEMINI_API_KEY: "" } });
  const response = await f.suggest(request(BODY), f.env);
  assert.equal(response.status, 503);
  const payload = await response.json();
  assert.equal(payload.code, "unconfigured");
  assert.equal(f.calls.length, 0);
});

test("duplicate suggestions answer unavailable when every provider fails", async () => {
  const f = fixture({
    geminiStatus: 500,
    groqStatus: 500,
    envOverrides: { GROQ_API_KEY: "groq-key" },
  });
  const response = await f.suggest(request(BODY), f.env);
  assert.equal(response.status, 502);
  assert.equal((await response.json()).code, "unavailable");
});

test("duplicate suggestions refuse callers without a valid session", async () => {
  const f = fixture();

  const missing = await f.suggest(request(BODY, { token: "" }), f.env);
  assert.equal(missing.status, 401);

  const invalid = createDuplicateSuggestionHandler({
    fetch: f.calls === undefined ? undefined : () => Promise.resolve(new Response("", { status: 404 })),
    verifyToken: async () => null,
    logger: { error() {} },
  });
  const expired = await invalid(request(BODY), f.env);
  assert.equal(expired.status, 401);
  assert.equal(f.calls.length, 0);
});

test("duplicate suggestions refuse a malformed body or missing candidates", async () => {
  const f = fixture();
  const badTarget = await f.suggest(request({ target: { id: "x" }, candidates: [] }), f.env);
  assert.equal(badTarget.status, 400);

  const noCandidates = await f.suggest(
    request({ target: TARGET, candidates: [] }),
    f.env,
  );
  assert.equal(noCandidates.status, 200);
  assert.deepEqual((await noCandidates.json()).matches, []);
  assert.equal(f.calls.length, 0);
});

test("the moderation worker exposes only the AI route and health", async () => {
  const health = await worker.fetch(
    new Request("https://moderation.test/health"),
    { GEMINI_API_KEY: "gemini-key" },
  );
  assert.equal(health.status, 200);
  const healthBody = await health.json();
  assert.deepEqual(healthBody.providers, ["gemini"]);
  assert.equal(healthBody.geminiKeys, 1);

  const manyKeys = await worker.fetch(
    new Request("https://moderation.test/health"),
    {
      GEMINI_API_KEY: "key-1",
      GEMINI_API_KEY_2: "key-2",
      GEMINI_API_KEY_13: "key-13",
      GEMINI_API_KEYS: "key-14, key-2",
    },
  );
  assert.equal((await manyKeys.json()).geminiKeys, 4);

  const oldRoute = await worker.fetch(
    new Request("https://moderation.test/moderation/flag-spam", { method: "POST", body: "{}" }),
    {},
  );
  assert.equal(oldRoute.status, 404);
});

test("token check rejects a malformed token without network calls", async () => {
  let fetched = 0;
  const result = await verifyFirebaseIdToken("not-a-jwt", { FIREBASE_PROJECT_ID: "nagar-sathi-23080" }, {
    fetch: async () => {
      fetched += 1;
      return new Response("", { status: 500 });
    },
    now: () => NOW,
  });
  assert.equal(result, null);
  assert.equal(fetched, 0);

  const encode = (value) =>
    Buffer.from(JSON.stringify(value)).toString("base64url");
  const wrongAudience = `${encode({ alg: "RS256", kid: "k1" })}.${encode({
    aud: "another-project",
    iss: "https://securetoken.google.com/another-project",
    sub: "uid-1",
    iat: Math.floor(NOW / 1000),
    exp: Math.floor(NOW / 1000) + 3600,
  })}.sig`;
  const rejected = await verifyFirebaseIdToken(
    wrongAudience,
    { FIREBASE_PROJECT_ID: "nagar-sathi-23080" },
    {
      fetch: async () => {
        fetched += 1;
        return new Response("", { status: 500 });
      },
      now: () => NOW,
    },
  );
  assert.equal(rejected, null);
  assert.equal(fetched, 0);
});

// ─── Profile photo person check ──────────────────────────────────────────────

const PNG_BASE64 = Buffer.from([
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 0,
]).toString("base64");

function avatarFixture({ answer, geminiStatus = 200, envOverrides = {}, caller = { uid: "citizen-1" } } = {}) {
  const calls = [];
  const fetchImpl = (url, init = {}) => {
    calls.push({ url, init });
    if (url.includes("generativelanguage.googleapis.com")) {
      if (geminiStatus !== 200) {
        return Promise.resolve(new Response("", { status: geminiStatus }));
      }
      return Promise.resolve(
        Response.json({
          candidates: [
            {
              content: {
                parts: [{ text: JSON.stringify(answer ?? { person: true, confidence: 0.95 }) }],
              },
            },
          ],
        }),
      );
    }
    return Promise.resolve(new Response("", { status: 404 }));
  };
  const checkAvatar = createAvatarCheckHandler({
    fetch: fetchImpl,
    verifyToken: async () => caller,
    logger: { error() {} },
  });
  const env = { GEMINI_API_KEY: "gemini-key", ...envOverrides };
  return { checkAvatar, env, calls };
}

function avatarRequest(body, { token = "citizen-token" } = {}) {
  const headers = { "Content-Type": "application/json" };
  if (token) headers.Authorization = `Bearer ${token}`;
  return new Request("https://moderation.test/avatar-check", {
    method: "POST",
    headers,
    body: JSON.stringify(body),
  });
}

test("avatar check keeps a photo that clearly shows a person", async () => {
  const f = avatarFixture();
  const response = await f.checkAvatar(
    avatarRequest({ imageBase64: PNG_BASE64 }),
    f.env,
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.person, true);
  assert.equal(payload.provider, "gemini");

  const sent = JSON.parse(f.calls[0].init.body);
  const parts = sent.contents[0].parts;
  assert.match(parts[0].text, /human person/);
  assert.equal(parts[1].inlineData.mimeType, "image/png");
  assert.equal(parts[1].inlineData.data, PNG_BASE64);
});

test("avatar check rejects a photo with no person or low confidence", async () => {
  const noPerson = avatarFixture({ answer: { person: false, confidence: 0.97 } });
  const first = await noPerson.checkAvatar(
    avatarRequest({ imageBase64: `data:image/png;base64,${PNG_BASE64}` }),
    noPerson.env,
  );
  assert.equal(first.status, 200);
  assert.equal((await first.json()).person, false);

  const unsure = avatarFixture({ answer: { person: true, confidence: 0.4 } });
  const second = await unsure.checkAvatar(
    avatarRequest({ imageBase64: PNG_BASE64 }),
    unsure.env,
  );
  assert.equal(second.status, 200);
  assert.equal((await second.json()).person, false);
});

test("avatar check needs a sign-in, a real image and a Gemini key", async () => {
  const f = avatarFixture();
  const signedOut = await f.checkAvatar(
    avatarRequest({ imageBase64: PNG_BASE64 }, { token: "" }),
    f.env,
  );
  assert.equal(signedOut.status, 401);

  const notImage = await f.checkAvatar(
    avatarRequest({ imageBase64: Buffer.from("hello world").toString("base64") }),
    f.env,
  );
  assert.equal(notImage.status, 400);
  assert.equal(f.calls.length, 0);

  const noKey = await f.checkAvatar(
    avatarRequest({ imageBase64: PNG_BASE64 }),
    {},
  );
  assert.equal(noKey.status, 503);
  assert.equal((await noKey.json()).code, "unconfigured");

  assert.equal(decodeAvatarImage("not-base64!!"), null);
  assert.equal(
    decodeAvatarImage(Buffer.from([1, 2, 3, 4]).toString("base64")),
    null,
  );
});

test("avatar check reports an unavailable AI instead of guessing", async () => {
  const f = avatarFixture({ geminiStatus: 500 });
  const response = await f.checkAvatar(
    avatarRequest({ imageBase64: PNG_BASE64 }),
    f.env,
  );
  assert.equal(response.status, 502);
  assert.equal((await response.json()).code, "unavailable");
});
