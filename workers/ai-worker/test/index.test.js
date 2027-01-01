import { test } from "node:test";
import assert from "node:assert/strict";
import worker from "../src/index.js";

const env = {
  FIREBASE_PROJECT_ID: "nagar-sathi-23080",
  GEMINI_API_KEY: "test-gemini",
};

function post(path, headers = {}) {
  return new Request(`https://ai.test${path}`, {
    method: "POST",
    headers,
    body: JSON.stringify({}),
  });
}

test("health says which providers are configured, never their values", async () => {
  const response = await worker.fetch(
    new Request("https://ai.test/health"),
    env,
  );
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.deepEqual(body.providers, ["gemini"]);
  assert.equal(JSON.stringify(body).includes("test-gemini"), false);
});

test("a scan without a sign-in is refused", async () => {
  const response = await worker.fetch(post("/ai/classify-issue"), env);
  assert.equal(response.status, 401);
  assert.match((await response.json()).error, /sign in/i);
});

test("a scan with a bogus token is refused", async () => {
  const response = await worker.fetch(
    post("/ai/classify-issue", { Authorization: "Bearer nope" }),
    env,
  );
  assert.equal(response.status, 401);
});

test("the preflight is answered so a web build can call it", async () => {
  const response = await worker.fetch(
    new Request("https://ai.test/ai/classify-issue", { method: "OPTIONS" }),
    env,
  );
  assert.equal(response.status, 200);
  assert.equal(response.headers.get("Access-Control-Allow-Origin"), "*");
});

test("an unknown path is a JSON 404", async () => {
  const response = await worker.fetch(
    new Request("https://ai.test/whatever"),
    env,
  );
  assert.equal(response.status, 404);
  assert.deepEqual(await response.json(), { error: "Not found." });
});

test("a GET on the scan route is refused", async () => {
  const response = await worker.fetch(
    new Request("https://ai.test/ai/classify-issue"),
    env,
  );
  assert.equal(response.status, 405);
});

test("the summary and feedback routes need a sign-in", async () => {
  for (const path of ["/ai/summarize-report", "/ai/feedback"]) {
    const response = await worker.fetch(post(path), env);
    assert.equal(response.status, 401);
  }
});

test("a GET on the summary route is refused", async () => {
  const response = await worker.fetch(
    new Request("https://ai.test/ai/summarize-report"),
    env,
  );
  assert.equal(response.status, 405);
});
