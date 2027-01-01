import assert from "node:assert/strict";
import test from "node:test";

import { createIssueClassifyHandlers } from "../src/ai_classify.js";

const CATALOGUE = [
  { key: "pothole", label: "Pothole" },
  { key: "waste", label: "Garbage" },
];

const IMAGE = Buffer.from("x".repeat(2048)).toString("base64");

function request(body, { token = "id-token" } = {}) {
  return new Request("https://worker.test/ai/classify-issue", {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: JSON.stringify(body),
  });
}

function body(overrides = {}) {
  return {
    image: IMAGE,
    mimeType: "image/jpeg",
    language: "en",
    categories: CATALOGUE,
    ...overrides,
  };
}

function geminiReply(answer) {
  return new Response(
    JSON.stringify({
      candidates: [
        { content: { parts: [{ text: JSON.stringify(answer) }] } },
      ],
    }),
    { status: 200, headers: { "Content-Type": "application/json" } },
  );
}

function groqReply(answer) {
  return new Response(
    JSON.stringify({
      choices: [{ message: { content: JSON.stringify(answer) } }],
    }),
    { status: 200, headers: { "Content-Type": "application/json" } },
  );
}

function harness(fetchImpl, { caller } = {}) {
  return createIssueClassifyHandlers({
    callerFor: caller || (async () => ({ uid: "citizen-1" })),
    fetch: fetchImpl,
    logger: { error() {} },
  });
}

const env = { GEMINI_API_KEY: "gemini-test", DB: null };

test("a confident answer comes back normalized", async () => {
  let seenUrl = "";
  const handlers = harness(async (url) => {
    seenUrl = String(url);
    return geminiReply({
      category: "pothole",
      confidence: 0.92,
      severity: "high",
    });
  });

  const response = await handlers.classifyIssue(request(body()), env);
  const payload = await response.json();

  assert.equal(response.status, 200);
  assert.equal(payload.category, "pothole");
  assert.equal(payload.confidence, 0.92);
  assert.equal(payload.severity, "high");
  assert.equal(payload.provider, "gemini");
  assert.ok(seenUrl.includes("gemini-3.5-flash-lite"));
});

test("a percentage confidence is read as a fraction", async () => {
  const handlers = harness(async () =>
    geminiReply({ category: "waste", confidence: 88, severity: "medium" }),
  );

  const payload = await (await handlers.classifyIssue(request(body()), env)).json();
  assert.equal(payload.confidence, 0.88);
});

test("the model's summary comes back as one clean paragraph", async () => {
  const handlers = harness(async () =>
    geminiReply({
      category: "pothole",
      confidence: 0.9,
      severity: "high",
      description:
        "  A deep pothole in the middle of the road\nis holding water.  ",
    }),
  );

  const payload = await (await handlers.classifyIssue(request(body()), env)).json();
  assert.equal(
    payload.description,
    "A deep pothole in the middle of the road is holding water.",
  );
});

test("a summary without a sentence end is cut, never halved", async () => {
  const handlers = harness(async () =>
    geminiReply({
      category: "pothole",
      confidence: 0.9,
      severity: "high",
      description: `Deep pothole. ${"and more damage ".repeat(40)}`,
    }),
  );

  const payload = await (await handlers.classifyIssue(request(body()), env)).json();
  assert.ok(payload.description.length <= 241);
  assert.equal(payload.description, "Deep pothole.");
});

test("an answer without a summary leaves the field to the citizen", async () => {
  const handlers = harness(async () =>
    geminiReply({ category: "pothole", confidence: 0.9, severity: "high" }),
  );

  const payload = await (await handlers.classifyIssue(request(body()), env)).json();
  assert.equal("description" in payload, false);
});

test("the exact map pin and place reach the model", async () => {
  let prompt = "";
  const handlers = harness(async (url, init) => {
    prompt = JSON.parse(init.body).contents[0].parts[0].text;
    return geminiReply({ category: "pothole", confidence: 0.9, severity: "high" });
  });

  await handlers.classifyIssue(
    request(
      body({
        location: "Samakhusi, Kathmandu",
        latitude: 27.73211,
        longitude: 85.31234,
      }),
    ),
    env,
  );

  assert.ok(prompt.includes("Samakhusi, Kathmandu"));
  assert.ok(prompt.includes("27.73211, 85.31234"));
});

test("a pin with no name is named from its coordinates", async () => {
  let prompt = "";
  const handlers = harness(async (url, init) => {
    if (String(url).includes("nominatim")) {
      return new Response(
        JSON.stringify({
          name: "Chabahil",
          address: { road: "Chabahil Marg", suburb: "Kathmandu" },
        }),
        { status: 200, headers: { "Content-Type": "application/json" } },
      );
    }
    prompt = JSON.parse(init.body).contents[0].parts[0].text;
    return geminiReply({
      category: "waste",
      confidence: 0.9,
      severity: "medium",
    });
  });

  const payload = await (
    await handlers.classifyIssue(
      request(body({ latitude: 27.71719, longitude: 85.343 })),
      env,
    )
  ).json();

  assert.equal(payload.category, "waste");
  assert.ok(prompt.includes("Chabahil, Chabahil Marg, Kathmandu"));
});

test("a named place needs no lookup", async () => {
  let geocoded = false;
  const handlers = harness(async (url) => {
    if (String(url).includes("nominatim")) {
      geocoded = true;
      return new Response("{}", { status: 200 });
    }
    return geminiReply({ category: "pothole", confidence: 0.9, severity: "high" });
  });

  await handlers.classifyIssue(
    request(body({ location: "Kalanki", latitude: 27.69, longitude: 85.28 })),
    env,
  );

  assert.equal(geocoded, false);
});

test("a failed place lookup still reads the photo", async () => {
  const handlers = harness(async (url) => {
    if (String(url).includes("nominatim")) {
      return new Response("busy", { status: 429 });
    }
    return geminiReply({ category: "pothole", confidence: 0.9, severity: "high" });
  });

  const payload = await (
    await handlers.classifyIssue(
      request(body({ latitude: 27.7, longitude: 85.3 })),
      env,
    )
  ).json();

  assert.equal(payload.category, "pothole");
});

test("a failed provider falls through to the next one", async () => {
  const calls = [];
  const handlers = harness(
    async (url) => {
      calls.push(String(url));
      if (String(url).includes("generativelanguage")) {
        return new Response("upstream down", { status: 500 });
      }
      return groqReply({ category: "waste", confidence: 0.8, severity: "low" });
    },
    { caller: async () => ({ uid: "citizen-2" }) },
  );

  const result = await handlers.classifyIssue(
    request(body()),
    { GEMINI_API_KEY: "g", GROQ_API_KEY: "k", DB: null },
  );
  const payload = await result.json();

  assert.equal(calls.length, 2);
  assert.equal(payload.provider, "groq");
  assert.equal(payload.category, "waste");
});

test("a category outside the catalogue is never returned", async () => {
  const handlers = harness(async () =>
    geminiReply({ category: "alien", confidence: 0.99, severity: "high" }),
  );

  const payload = await (await handlers.classifyIssue(request(body()), env)).json();

  assert.equal(payload.unclear, true);
  assert.equal(payload.category, undefined);
});

test("an unclear photo asks for manual selection", async () => {
  const handlers = harness(async () =>
    geminiReply({ category: "unclear", confidence: 0, severity: "medium" }),
  );

  const payload = await (await handlers.classifyIssue(request(body()), env)).json();
  assert.equal(payload.unclear, true);
  assert.equal(payload.reason, "not-sure");
});

test("a low-confidence guess comes back as a best guess to confirm", async () => {
  const handlers = harness(async () =>
    geminiReply({ category: "waste", confidence: 0.4, severity: "high" }),
  );

  const payload = await (await handlers.classifyIssue(request(body()), env)).json();
  assert.equal(payload.unclear, undefined);
  assert.equal(payload.category, "waste");
  assert.equal(payload.confidence, 0.4);
  assert.equal(payload.uncertain, true);
});

test("a confident answer is not marked uncertain", async () => {
  const handlers = harness(async () =>
    geminiReply({ category: "waste", confidence: 0.9, severity: "high" }),
  );

  const payload = await (await handlers.classifyIssue(request(body()), env)).json();
  assert.equal(payload.uncertain, false);
});

test("a guess below the floor is not shown as a suggestion", async () => {
  const handlers = harness(async () =>
    geminiReply({ category: "waste", confidence: 0.1, severity: "high" }),
  );

  const payload = await (await handlers.classifyIssue(request(body()), env)).json();
  assert.equal(payload.unclear, true);
});

test("quick tags come back only from the list the app sent, at most two", async () => {
  let prompt = "";
  const handlers = harness(async (url, init) => {
    prompt = JSON.parse(init.body).contents[0].parts[0].text;
    return geminiReply({
      category: "pothole",
      confidence: 0.9,
      severity: "high",
      tags: ["vehicle_fall_risk", "made_up_tag", "urgent_hazard", "blocking_traffic"],
    });
  });

  const payload = await (
    await handlers.classifyIssue(
      request(
        body({
          quickTags: [
            { key: "vehicle_fall_risk", label: "Vehicle / Fall Risk" },
            { key: "urgent_hazard", label: "Urgent Hazard" },
            { key: "blocking_traffic", label: "Blocking Traffic" },
          ],
        }),
      ),
      env,
    )
  ).json();

  assert.deepEqual(payload.tags, ["vehicle_fall_risk", "urgent_hazard"]);
  assert.ok(prompt.includes("vehicle_fall_risk"));
});

test("a photo that is not a civic issue says so", async () => {
  const handlers = harness(async () =>
    geminiReply({ category: "not-civic", confidence: 0, severity: "low" }),
  );

  const payload = await (await handlers.classifyIssue(request(body()), env)).json();
  assert.equal(payload.unclear, true);
  assert.equal(payload.reason, "not-civic");
});

test("a report summary comes back as one short text", async () => {
  const handlers = harness(async () =>
    geminiReply({
      summary:
        "Deep pothole on the main road. Send the road team to barricade it.",
    }),
  );

  const response = await handlers.summarizeReport(
    request({
      categoryLabel: "Pothole",
      description: "Big pothole near the chowk.",
      priority: "high",
      ward: 16,
      language: "en",
    }),
    env,
  );
  const payload = await response.json();

  assert.equal(response.status, 200);
  assert.equal(
    payload.summary,
    "Deep pothole on the main road. Send the road team to barricade it.",
  );
  assert.equal(payload.provider, "gemini");
});

test("a summary without a report description is refused", async () => {
  const handlers = harness(async () => geminiReply({}));
  const response = await handlers.summarizeReport(
    request({ categoryLabel: "Pothole", description: "  " }),
    env,
  );
  assert.equal(response.status, 400);
});

test("a failed summary provider answers 503 so the app can retry", async () => {
  const handlers = harness(async () => new Response("nope", { status: 500 }));
  const response = await handlers.summarizeReport(
    request({ categoryLabel: "Pothole", description: "Big pothole near the chowk." }),
    env,
  );
  assert.equal(response.status, 503);
});

test("feedback accepts only up or down", async () => {
  const handlers = harness(async () => geminiReply({}));
  const bad = await handlers.recordFeedback(request({ vote: "maybe" }), env);
  assert.equal(bad.status, 400);
  const good = await handlers.recordFeedback(
    request({
      vote: "up",
      category: "pothole",
      confidence: 0.9,
      severity: "high",
      provider: "gemini",
    }),
    env,
  );
  assert.equal(good.status, 200);
  assert.deepEqual(await good.json(), { ok: true });
});

test("every provider failing still answers so the app can continue", async () => {
  const handlers = harness(async () => new Response("nope", { status: 503 }));

  const response = await handlers.classifyIssue(request(body()), env);
  const payload = await response.json();

  assert.equal(response.status, 200);
  assert.equal(payload.unclear, true);
  assert.equal(payload.reason, "unavailable");
});

test("a signed-out caller is refused before any provider is called", async () => {
  let called = false;
  const handlers = harness(
    async () => {
      called = true;
      return geminiReply({ category: "pothole", confidence: 0.9 });
    },
    {
      caller: async () => ({
        response: new Response(JSON.stringify({ error: "Sign in." }), {
          status: 401,
        }),
      }),
    },
  );

  const response = await handlers.classifyIssue(request(body()), env);
  assert.equal(response.status, 401);
  assert.equal(called, false);
});

test("a request without the catalogue is refused", async () => {
  const handlers = harness(async () => geminiReply({}));
  const response = await handlers.classifyIssue(
    request(body({ categories: [] })),
    env,
  );
  assert.equal(response.status, 400);
});

test("a thumbnail-sized photo never reaches a provider", async () => {
  let called = false;
  const handlers = harness(async () => {
    called = true;
    return geminiReply({ category: "pothole", confidence: 0.9 });
  });

  const response = await handlers.classifyIssue(
    request(body({ image: Buffer.from("tiny").toString("base64") })),
    env,
  );
  const payload = await response.json();

  assert.equal(response.status, 200);
  assert.equal(payload.unclear, true);
  assert.equal(payload.reason, "too-small");
  assert.equal(called, false);
});

test("an unconfigured worker says so instead of guessing", async () => {
  const handlers = harness(async () => geminiReply({}));
  const response = await handlers.classifyIssue(request(body()), { DB: null });
  assert.equal(response.status, 503);
});
