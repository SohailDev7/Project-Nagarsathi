import assert from "node:assert/strict";
import crypto from "node:crypto";
import test from "node:test";

import worker from "../src/index.js";

const PROJECT_ID = "nagar-sathi-23080";
const FIRESTORE_ROOT = `https://firestore.googleapis.com/v1/projects/${PROJECT_ID}/databases/(default)/documents`;
const JWK_URL =
  "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com";
const MAIL_ENDPOINT = "https://mail.test/exec";

const { publicKey, privateKey } = crypto.generateKeyPairSync("rsa", {
  modulusLength: 2048,
});
const publicJwk = {
  ...publicKey.export({ format: "jwk" }),
  kid: "test-kid",
  alg: "RS256",
  use: "sig",
};
const serviceAccount = {
  client_email: "test@nagar-sathi-23080.iam.gserviceaccount.com",
  private_key: privateKey.export({ type: "pkcs8", format: "pem" }),
  project_id: PROJECT_ID,
};

const ENV = {
  FIREBASE_SERVICE_ACCOUNT: JSON.stringify(serviceAccount),
  GMAIL_MAIL_ENDPOINT: MAIL_ENDPOINT,
  GMAIL_MAIL_SECRET: "shared-key",
  RELEASE_WEBHOOK_SECRET: "release-secret",
};

function base64Url(value) {
  return Buffer.from(value)
    .toString("base64")
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "");
}

function idToken(uid = "citizen-1") {
  const now = Math.floor(Date.now() / 1000);
  const header = base64Url(JSON.stringify({ alg: "RS256", kid: "test-kid", typ: "JWT" }));
  const payload = base64Url(
    JSON.stringify({
      aud: PROJECT_ID,
      iss: `https://securetoken.google.com/${PROJECT_ID}`,
      sub: uid,
      iat: now,
      exp: now + 3600,
    }),
  );
  const unsigned = `${header}.${payload}`;
  const signature = crypto
    .sign("RSA-SHA256", Buffer.from(unsigned), privateKey)
    .toString("base64")
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "");
  return `${unsigned}.${signature}`;
}

function str(value) {
  return { stringValue: value };
}

function userFields({
  email = "citizen@example.com",
  channels = ["push", "email"],
  tokens = ["device-token-1"],
} = {}) {
  const fields = {
    uid: str("citizen-1"),
    fcmTokens: {
      arrayValue: { values: tokens.map((token) => str(token)) },
    },
  };
  if (email !== null) fields.email = str(email);
  if (channels !== null) {
    fields.notificationChannels = {
      arrayValue: { values: channels.map((value) => str(value)) },
    };
  }
  return fields;
}

function reportFields({
  ward = 10,
  updatedAt = "2026-12-20T10:00:00.000Z",
} = {}) {
  return {
    title: str("Overflowing bin"),
    ward: { integerValue: String(ward) },
    status: str("reported"),
    updatedAt: { timestampValue: updatedAt },
  };
}

function createFixture({
  user = userFields(),
  report = reportFields(),
  mailReply = { status: 200, body: { sent: true } },
  officer = null,
  worker = null,
} = {}) {
  const state = {
    docs: new Map(),
    commits: [],
    patches: [],
    mailRequests: [],
    fcmMessages: [],
  };
  if (user) state.docs.set("users/citizen-1", user);
  if (report) state.docs.set("reports/rep_1", report);
  if (officer) state.docs.set("ward_officers/officer-1", officer);
  if (worker) state.docs.set("field_workers/worker-1", worker);

  const fetchImpl = async (url, init = {}) => {
    const method = init.method || "GET";
    if (url === JWK_URL) {
      return Response.json({ keys: [publicJwk] });
    }
    if (url === "https://oauth2.googleapis.com/token") {
      return Response.json({ access_token: "access-token", expires_in: 3600 });
    }
    if (url === MAIL_ENDPOINT) {
      state.mailRequests.push(JSON.parse(init.body));
      return Response.json(mailReply.body, { status: mailReply.status });
    }
    if (url.includes("messages:send")) {
      state.fcmMessages.push(JSON.parse(init.body));
      return Response.json({ name: "projects/nagar-sathi-23080/messages/1" });
    }
    if (url === `${FIRESTORE_ROOT}:commit`) {
      const body = JSON.parse(init.body);
      state.commits.push(body);
      const writeResults = [];
      for (const write of body.writes || []) {
        const name = String(write.update?.name || "");
        const relative = name.split("/documents/")[1] || "";
        if (write.currentDocument?.exists === false && state.docs.has(relative)) {
          return Response.json(
            { error: { status: "ALREADY_EXISTS" } },
            { status: 409 },
          );
        }
        state.docs.set(relative, write.update?.fields || {});
        writeResults.push({ updateTime: "2026-12-21T10:00:00.000Z" });
      }
      return Response.json({
        writeResults,
        commitTime: "2026-12-21T10:00:00.000Z",
      });
    }
    if (method === "PATCH" && url.startsWith(`${FIRESTORE_ROOT}/users/`)) {
      const relative = url.split("/documents/")[1].split("?")[0];
      const body = JSON.parse(init.body);
      state.patches.push({ relative, body });
      const existing = state.docs.get(relative) || {};
      state.docs.set(relative, { ...existing, ...(body.fields || {}) });
      return Response.json({ name: relative, fields: state.docs.get(relative) });
    }
    if (url.startsWith(FIRESTORE_ROOT)) {
      const relative = url.split("/documents/")[1].split("?")[0];
      const fields = state.docs.get(relative);
      if (!fields) return new Response("", { status: 404 });
      return Response.json({
        name: `${FIRESTORE_ROOT}/${relative}`,
        fields,
        updateTime: "2026-12-21T10:00:00.000Z",
      });
    }
    return new Response("", { status: 404 });
  };

  const originalFetch = globalThis.fetch;
  globalThis.fetch = fetchImpl;
  const restore = () => {
    globalThis.fetch = originalFetch;
  };
  return { state, restore };
}

function notifyRequest(body, { token = idToken(), authorized = true } = {}) {
  const headers = { "Content-Type": "application/json" };
  if (authorized) headers.Authorization = `Bearer ${token}`;
  return new Request("https://nagarsathi-push.sohailk2064.workers.dev/notify", {
    method: "POST",
    headers,
    body: JSON.stringify(body),
  });
}

async function notify(fixture, body, options) {
  const response = await worker.fetch(
    notifyRequest(body, options),
    ENV,
  );
  return { response, payload: await response.json() };
}

test("push email: disabled email sends no email but keeps push", async () => {
  const f = createFixture({ user: userFields({ channels: ["push"] }) });
  try {
    const { response, payload } = await notify(f, {
      event: "report_submitted",
      reportId: "rep_1",
    });
    assert.equal(response.status, 200);
    assert.equal(payload.email.state, "disabled");
    assert.equal(payload.email.sent, false);
    assert.equal(payload.emailed, false);
    assert.equal(f.state.mailRequests.length, 0);
    assert.equal(f.state.fcmMessages.length, 1);
    assert.equal(payload.pushed, 1);
  } finally {
    f.restore();
  }
});

test("push email: enabled email sends through the Gmail Apps Script", async () => {
  const f = createFixture();
  try {
    const { response, payload } = await notify(f, {
      event: "report_submitted",
      reportId: "rep_1",
      dedupeKey: "report_submitted_rep_1",
    });
    assert.equal(response.status, 200);
    assert.equal(payload.email.state, "sent");
    assert.equal(payload.email.sent, true);
    assert.equal(payload.emailed, true);
    assert.equal(f.state.mailRequests.length, 1);
    const mail = f.state.mailRequests[0];
    assert.equal(mail.apiKey, "shared-key");
    assert.equal(mail.to, "citizen@example.com");
    assert.match(mail.subject, /NS-MGK31S/);
    assert.match(mail.subject, /Report received/);
    assert.match(mail.text, /NS-MGK31S/);
    assert.match(
      mail.text,
      /https:\/\/nagarsathi-otp\.sohailk2064\.workers\.dev\/r\/rep_1/,
    );
    assert.match(mail.text, /unsubscribe/i);
    assert.match(mail.html, /unsubscribe/i);
  } finally {
    f.restore();
  }
});

test("push email: a missing channel list keeps email on", async () => {
  const f = createFixture({ user: userFields({ channels: null }) });
  try {
    const { response, payload } = await notify(f, {
      event: "report_submitted",
      reportId: "rep_1",
    });
    assert.equal(response.status, 200);
    assert.equal(payload.email.state, "sent");
    assert.equal(f.state.mailRequests.length, 1);
  } finally {
    f.restore();
  }
});

test("push email: a missing recipient is handled safely", async () => {
  const f = createFixture({ user: userFields({ email: "" }) });
  try {
    const { response, payload } = await notify(f, {
      event: "report_submitted",
      reportId: "rep_1",
    });
    assert.equal(response.status, 200);
    assert.equal(payload.email.state, "no-recipient");
    assert.equal(payload.email.sent, false);
    assert.equal(f.state.mailRequests.length, 0);
    assert.equal(payload.pushed, 1);
  } finally {
    f.restore();
  }
});

test("push email: Gmail HTTP failure is reported as failed", async () => {
  const f = createFixture({
    mailReply: { status: 500, body: { error: "Server error" } },
  });
  try {
    const { response, payload } = await notify(f, {
      event: "report_submitted",
      reportId: "rep_1",
    });
    assert.equal(response.status, 200);
    assert.equal(payload.email.state, "failed");
    assert.equal(payload.email.sent, false);
    assert.equal(payload.email.error, "The email could not be sent.");
    assert.equal(payload.pushed, 1);
  } finally {
    f.restore();
  }
});

test("push email: an Apps Script 200 error payload is a failure", async () => {
  const f = createFixture({
    mailReply: { status: 200, body: { error: "Unauthorized." } },
  });
  try {
    const { response, payload } = await notify(f, {
      event: "report_submitted",
      reportId: "rep_1",
    });
    assert.equal(response.status, 200);
    assert.equal(payload.email.state, "failed");
    assert.equal(payload.email.sent, false);
    assert.equal(payload.email.error, "Unauthorized.");
    assert.equal(payload.emailed, false);
  } finally {
    f.restore();
  }
});

test("push email: missing Gmail settings are reported as failed", async () => {
  const f = createFixture();
  try {
    const response = await worker.fetch(
      notifyRequest({ event: "report_submitted", reportId: "rep_1" }),
      { FIREBASE_SERVICE_ACCOUNT: JSON.stringify(serviceAccount) },
    );
    assert.equal(response.status, 200);
    const payload = await response.json();
    assert.equal(payload.email.state, "failed");
    assert.equal(payload.email.sent, false);
    assert.equal(payload.email.error, "Email settings are missing.");
    assert.equal(payload.pushed, 1);
  } finally {
    f.restore();
  }
});

test("push email: duplicate events send no second email or push", async () => {
  const f = createFixture();
  try {
    const body = {
      event: "report_submitted",
      reportId: "rep_1",
      dedupeKey: "report_submitted_rep_1",
    };
    const first = await notify(f, body);
    assert.equal(first.payload.email.state, "sent");
    assert.equal(first.payload.duplicate, false);
    assert.equal(f.state.mailRequests.length, 1);
    assert.equal(f.state.fcmMessages.length, 1);

    const second = await notify(f, body);
    assert.equal(second.response.status, 200);
    assert.equal(second.payload.duplicate, true);
    assert.equal(second.payload.email.state, "duplicate");
    assert.equal(second.payload.emailed, false);
    assert.equal(second.payload.pushed, 0);
    assert.equal(f.state.mailRequests.length, 1);
    assert.equal(f.state.fcmMessages.length, 1);
  } finally {
    f.restore();
  }
});

test("push email: every app notification event sends an email", async () => {
  const events = [
    ["report_submitted", { title: "Report received" }],
    ["report_comment", { title: "New comment on your report" }],
    ["report_rejected", { title: "Report not accepted" }],
    ["report_update", { title: "New update on your report" }],
  ];
  for (const [event, extra] of events) {
    const f = createFixture();
    try {
      const { response, payload } = await notify(f, {
        event,
        reportId: "rep_1",
        dedupeKey: `${event}_rep_1_event`,
        ...extra,
      });
      assert.equal(response.status, 200, event);
      assert.equal(payload.email.state, "sent", event);
      assert.equal(f.state.mailRequests.length, 1, event);
      assert.match(f.state.mailRequests[0].subject, /NS-MGK31S/, event);
    } finally {
      f.restore();
    }
  }
});

test("push email: a comment without a dedupe key still emails every time", async () => {
  const f = createFixture();
  try {
    const first = await notify(f, {
      event: "report_comment",
      reportId: "rep_1",
    });
    const second = await notify(f, {
      event: "report_comment",
      reportId: "rep_1",
    });
    assert.equal(first.payload.email.state, "sent");
    assert.equal(second.payload.email.state, "sent");
    assert.equal(f.state.mailRequests.length, 2);
  } finally {
    f.restore();
  }
});

test("push email: unsubscribe removes email and keeps push notifications", async () => {
  const f = createFixture();
  const originalFetch = globalThis.fetch;
  try {
    const first = await notify(f, {
      event: "report_submitted",
      reportId: "rep_1",
      dedupeKey: "report_submitted_rep_1",
    });
    assert.equal(first.payload.email.state, "sent");
    const mail = f.state.mailRequests[0];
    const match = mail.text.match(/token=([^&\s]+)/);
    assert.ok(match, "unsubscribe link must carry a token");
    const token = decodeURIComponent(match[1]);

    const response = await worker.fetch(
      new Request(
        `https://nagarsathi-push.sohailk2064.workers.dev/email-preferences?token=${encodeURIComponent(token)}`,
      ),
      ENV,
    );
    assert.equal(response.status, 200);
    assert.match(await response.text(), /updated/i);
    const channels =
      f.state.docs.get("users/citizen-1").notificationChannels.arrayValue.values.map(
        (entry) => entry.stringValue,
      );
    assert.equal(channels.includes("email"), false);
    assert.equal(channels.includes("push"), true);

    const second = await notify(f, {
      event: "report_comment",
      reportId: "rep_1",
      dedupeKey: "report_comment_rep_1_second",
    });
    assert.equal(second.payload.email.state, "disabled");
    assert.equal(f.state.mailRequests.length, 1);
    assert.equal(second.payload.pushed, 1);
  } finally {
    globalThis.fetch = originalFetch;
  }
});

test("push email: an invalid unsubscribe token is refused", async () => {
  const f = createFixture();
  try {
    const response = await worker.fetch(
      new Request(
        "https://nagarsathi-push.sohailk2064.workers.dev/email-preferences?token=bad.token",
      ),
      ENV,
    );
    assert.equal(response.status, 400);
    assert.match(await response.text(), /invalid or has expired/i);
  } finally {
    f.restore();
  }
});

test("push email: authentication and ward officer/worker authorization are preserved", async () => {
  const f = createFixture({
    user: userFields(),
  });
  try {
    const noToken = await worker.fetch(
      notifyRequest({ event: "report_submitted" }, { authorized: false }),
      ENV,
    );
    assert.equal(noToken.status, 401);

    const badToken = await worker.fetch(
      notifyRequest({ event: "report_submitted" }, { token: "bad.token.value" }),
      ENV,
    );
    assert.equal(badToken.status, 401);

    const otherCitizen = await notify(f, {
      event: "report_submitted",
      toUid: "someone-else",
      reportId: "rep_1",
    });
    assert.equal(otherCitizen.response.status, 403);
    assert.equal(f.state.mailRequests.length, 0);
    assert.equal(f.state.fcmMessages.length, 0);
  } finally {
    f.restore();
  }
});

test("push email: active ward officers can notify citizens", async () => {
  const officerFixture = createFixture({
    user: userFields(),
    officer: {
      role: str("staff"),
      status: str("active"),
      assignedWard: { integerValue: "10" },
    },
  });
  try {
    const { response } = await notify(
      officerFixture,
      { event: "report_update", toUid: "citizen-1", reportId: "rep_1" },
      { token: idToken("officer-1") },
    );
    assert.equal(response.status, 200);
  } finally {
    officerFixture.restore();
  }

  const workerFixture = createFixture({
    user: userFields(),
    worker: {
      workerId: str("123456"),
      active: { booleanValue: true },
    },
  });
  try {
    const { response } = await notify(
      workerFixture,
      { event: "report_update", toUid: "citizen-1", reportId: "rep_1" },
      { token: idToken("worker-1") },
    );
    assert.equal(response.status, 403);
  } finally {
    workerFixture.restore();
  }
});

function releaseRequest(payload, secret = "release-secret") {
  const raw = JSON.stringify(payload);
  const signature = `sha256=${crypto
    .createHmac("sha256", secret)
    .update(raw)
    .digest("hex")}`;
  return new Request(
    "https://nagarsathi-push.sohailk2064.workers.dev/release-webhook",
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-Hub-Signature-256": signature,
      },
      body: raw,
    },
  );
}

test("release webhook: signed release broadcasts to the updates topic once", async () => {
  const f = createFixture();
  const payload = {
    repository: "SohailDev7/Project-Nagarsathi",
    tag_name: "v1.7.2",
    action: "published",
    draft: false,
    prerelease: false,
    html_url: "https://github.com/SohailDev7/Project-Nagarsathi/releases/tag/v1.7.2",
    body: "NagarSathi v1.7.2 (version code 15)\n\nWhat's new\n- Swipe through What's new in the update sheet.\n\nDownloads\n- app-release.apk",
  };
  try {
    const response = await worker.fetch(releaseRequest(payload), ENV);
    const result = await response.json();
    assert.equal(response.status, 200);
    assert.equal(result.sent, true);
    assert.equal(f.state.fcmMessages.length, 1);
    const message = f.state.fcmMessages[0].message;
    assert.equal(message.topic, "app_updates");
    assert.equal(message.data.type, "github_release");
    assert.equal(message.data.version, "1.7.2");
    assert.match(message.data.body, /Swipe through What's new/);

    const duplicate = await worker.fetch(releaseRequest(payload), ENV);
    const duplicateResult = await duplicate.json();
    assert.equal(duplicate.status, 200);
    assert.equal(duplicateResult.duplicate, true);
    assert.equal(f.state.fcmMessages.length, 1);
  } finally {
    f.restore();
  }
});

test("release webhook: rejects a bad signature and skips drafts", async () => {
  const f = createFixture();
  try {
    const payload = {
      repository: "SohailDev7/Project-Nagarsathi",
      tag_name: "v1.7.3",
      action: "published",
      body: "- Fixes",
    };
    const bad = await worker.fetch(releaseRequest(payload, "wrong"), ENV);
    assert.equal(bad.status, 401);

    const draft = await worker.fetch(
      releaseRequest({ ...payload, draft: true }),
      ENV,
    );
    const draftResult = await draft.json();
    assert.equal(draftResult.skipped, "draft-or-prerelease");
    assert.equal(f.state.fcmMessages.length, 0);
  } finally {
    f.restore();
  }
});

test("emergency_hazard is accepted and sends a citizen confirmation push", async () => {
  const f = createFixture();
  try {
    const { response, payload } = await notify(f, {
      event: "emergency_hazard",
      reportId: "rep_1",
      dedupeKey: "report_submitted_rep_1",
    });
    assert.equal(response.status, 200);
    assert.equal(payload.ok, true);
    assert.equal(payload.pushed, 1);
    assert.equal(f.state.fcmMessages.length, 1);
    const message = f.state.fcmMessages[0].message;
    // The citizen confirmation must not reuse the responder alarm type.
    assert.equal(message.data.type, "report_submitted");
    assert.equal(message.data.emergency, undefined);
    assert.equal(message.data.reportId, "rep_1");
    assert.match(message.data.title, /Emergency/i);
    assert.match(message.data.body, /Responders have been alerted/i);
  } finally {
    f.restore();
  }
});
