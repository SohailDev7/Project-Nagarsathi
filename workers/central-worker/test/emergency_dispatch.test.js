import assert from "node:assert/strict";
import test from "node:test";

import { createReportStatusHandlers } from "../src/report_status.js";
import { identityTagForUid } from "../src/anonymous_identity.js";

// US-38: emergency dispatch to responder devices through the shared outbox.

const NOW = Date.UTC(2026, 11, 22, 10, 0, 0);
const PROJECT = "project";
const BASE = `projects/${PROJECT}/databases/(default)/documents/`;

function str(value) {
  return { stringValue: value };
}

function int(value) {
  return { integerValue: String(value) };
}

function dbl(value) {
  return { doubleValue: value };
}

function bool(value) {
  return { booleanValue: value };
}

function ts(millis) {
  return { timestampValue: new Date(millis).toISOString() };
}

function reportFields(overrides = {}) {
  return {
    status: str("reported"),
    ward: int(10),
    municipality: str("KMC"),
    reporterId: str("citizen-1"),
    category: str("emergency"),
    subcategory: str("emergency_live_wire"),
    priority: str("critical"),
    isEmergency: bool(true),
    latitude: dbl(27.7172),
    longitude: dbl(85.324),
    assignedWorkerId: str("102345"),
    createdAt: ts(Date.UTC(2026, 11, 20, 9, 0, 0)),
    ...overrides,
  };
}

function officerFields(overrides = {}) {
  return {
    role: str("staff"),
    status: str("active"),
    active: bool(true),
    assignedWard: int(10),
    municipality: str("KMC"),
    ...overrides,
  };
}

function workerFields(overrides = {}) {
  return {
    workerId: str("102345"),
    workerIdLower: str("102345"),
    status: str("active"),
    active: bool(true),
    ...overrides,
  };
}

function deviceDoc(relative) {
  const token = relative.split("/").pop();
  return {
    name: `${BASE}${relative}`,
    fields: { uid: str(relative.split("/")[1]), token: str(token) },
    updateTime: new Date(NOW).toISOString(),
  };
}

function fixture({
  report = reportFields(),
  docs = {},
  caller = { localId: "citizen-1", email: "citizen@example.com" },
  fcmFailures = {},
  devicesReadFailure = false,
} = {}) {
  const state = {
    docs: new Map(),
    commits: [],
    sends: [],
    calls: [],
    logs: [],
    clock: NOW,
  };

  state.docs.set("reports/rep_em", {
    name: `${BASE}reports/rep_em`,
    fields: report,
    updateTime: new Date(NOW).toISOString(),
  });
  state.docs.set("ward_officers/officer-1", {
    name: `${BASE}ward_officers/officer-1`,
    fields: officerFields(),
    updateTime: new Date(NOW).toISOString(),
  });
  state.docs.set("ward_officers/officer-inactive", {
    name: `${BASE}ward_officers/officer-inactive`,
    fields: officerFields({ status: str("suspended"), active: bool(false) }),
    updateTime: new Date(NOW).toISOString(),
  });
  state.docs.set("ward_officers/officer-other-muni", {
    name: `${BASE}ward_officers/officer-other-muni`,
    fields: officerFields({ municipality: str("LMC") }),
    updateTime: new Date(NOW).toISOString(),
  });
  state.docs.set("ward_officers/officer-admin-role", {
    name: `${BASE}ward_officers/officer-admin-role`,
    fields: officerFields({ role: str("admin") }),
    updateTime: new Date(NOW).toISOString(),
  });
  state.docs.set("field_workers/worker-1", {
    name: `${BASE}field_workers/worker-1`,
    fields: workerFields(),
    updateTime: new Date(NOW).toISOString(),
  });
  state.docs.set("field_workers/worker-inactive", {
    name: `${BASE}field_workers/worker-inactive`,
    fields: workerFields({ active: bool(false) }),
    updateTime: new Date(NOW).toISOString(),
  });
  state.docs.set("responder_devices/officer-1/devices/token-officer", {
    ...deviceDoc("responder_devices/officer-1/devices/token-officer"),
  });
  state.docs.set("responder_devices/worker-1/devices/token-worker", {
    ...deviceDoc("responder_devices/worker-1/devices/token-worker"),
  });
  for (const [relative, entry] of Object.entries(docs)) {
    state.docs.set(relative, {
      name: `${BASE}${relative}`,
      updateTime: new Date(NOW).toISOString(),
      ...entry,
    });
  }

  const fetchImpl = async (url, init = {}) => {
    const method = init.method || "GET";
    state.calls.push(`${method} ${url}`);

    if (url.includes("accounts:lookup")) {
      return Response.json({
        users: [{ localId: caller.localId, email: caller.email }],
      });
    }
    if (url.includes("documents:runQuery")) {
      const query = JSON.parse(init.body).structuredQuery;
      const collectionId = query.from?.[0]?.collectionId;
      const filter = query.where?.fieldFilter;
      const fieldPath = filter?.field?.fieldPath;
      const value = filter?.value;
      const limit = query.limit || 20;
      const rows = [...state.docs.values()]
        .filter((doc) => doc.name.startsWith(`${BASE}${collectionId}/`))
        .filter((doc) => {
          const rest = doc.name.slice(`${BASE}${collectionId}/`.length);
          if (rest.includes("/")) return false;
          if (!filter) return true;
          const current = doc.fields?.[fieldPath];
          if (filter.op === "LESS_THAN_OR_EQUAL") {
            return (
              current?.timestampValue &&
              Date.parse(current.timestampValue) <=
                Date.parse(value?.timestampValue)
            );
          }
          if (value?.integerValue !== undefined) {
            return current?.integerValue === value.integerValue;
          }
          if (value?.stringValue !== undefined) {
            return current?.stringValue === value.stringValue;
          }
          return false;
        })
        .slice(0, limit)
        .map((doc) => ({ document: doc }));
      return Response.json(rows);
    }
    if (url.includes("documents:commit")) {
      const body = JSON.parse(init.body);
      state.commits.push(body);
      state.clock += 1000;
      const updateTime = new Date(state.clock).toISOString();
      const writeResults = [];
      for (const write of body.writes || []) {
        if (write.delete) {
          const relative = write.delete.split("/documents/")[1] || "";
          state.docs.delete(relative);
          writeResults.push({ updateTime });
          continue;
        }
        const relative = write.update.name.split("/documents/")[1] || "";
        const existing = state.docs.get(relative);
        if (write.currentDocument?.exists === false && existing) {
          return Response.json(
            { error: { status: "ALREADY_EXISTS" } },
            { status: 409 },
          );
        }
        const mask = write.updateMask?.fieldPaths;
        let fields = existing && mask ? { ...existing.fields } : {};
        if (mask) {
          for (const path of mask) delete fields[path];
        }
        for (const [key, value] of Object.entries(write.update.fields || {})) {
          fields[key] = value;
        }
        for (const transform of write.updateTransforms || []) {
          if (transform.setToServerValue === "REQUEST_TIME") {
            fields[transform.fieldPath] = ts(state.clock);
          }
        }
        state.docs.set(relative, {
          name: write.update.name,
          fields,
          updateTime,
        });
        writeResults.push({ updateTime });
      }
      return Response.json({ writeResults, commitTime: updateTime });
    }
    if (url.includes("messages:send")) {
      const message = JSON.parse(init.body).message;
      state.sends.push(message);
      if (fcmFailures[message.token]) {
        return Response.json(
          { error: { status: fcmFailures[message.token] } },
          { status: 404 },
        );
      }
      return Response.json({ name: "projects/project/messages/1" });
    }
    if (method === "GET") {
      const rest = String(url.split("/documents/")[1] || "").split("?")[0];
      if (rest === "config/admins") return new Response("", { status: 404 });
      const doc = state.docs.get(rest);
      if (doc) return Response.json(doc);
      if (rest.endsWith("/devices")) {
        if (devicesReadFailure) {
          return new Response("", { status: 500 });
        }
        const documents = [...state.docs.values()].filter((entry) =>
          entry.name.startsWith(`${BASE}${rest}/`),
        );
        return Response.json({ documents });
      }
      return new Response("", { status: 404 });
    }
    return new Response("", { status: 404 });
  };

  const handlers = createReportStatusHandlers({
    projectId: () => PROJECT,
    accessToken: async () => "access-token",
    messagingAccessToken: async () => "fcm-token",
    superAdminEmails: new Set(["admin@nagarsathi.app"]),
    fetch: fetchImpl,
    now: () => NOW,
    logger: {
      error(message, detail) {
        state.logs.push({ level: "error", message, detail });
      },
      info(message, detail) {
        state.logs.push({ level: "info", message, detail });
      },
    },
  });

  return { handlers, state };
}

function request(body, { authorized = true } = {}) {
  const headers = { "Content-Type": "application/json" };
  if (authorized) headers.Authorization = "Bearer id-token";
  return new Request("https://worker.test/reports/emergency", {
    method: "POST",
    headers,
    body: JSON.stringify(body),
  });
}

test("emergency dispatch alerts active ward officers and the assigned worker", async () => {
  const f = fixture();
  const response = await f.handlers.dispatchEmergency(
    request({ reportId: "rep_em" }),
    {},
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.ok, true);
  assert.equal(payload.dispatched, 2);

  const jobs = [...f.state.docs.values()]
    .filter((doc) => doc.name.includes("/notification_outbox/"))
    .map((doc) => doc.fields);
  assert.equal(jobs.length, 2);
  const owners = jobs.map((job) => job.ownerUid.stringValue).sort();
  assert.deepEqual(owners, ["officer-1", "worker-1"]);
  for (const job of jobs) {
    assert.equal(job.type.stringValue, "emergency_hazard");
    assert.equal(job.deviceRoot.stringValue, "responder_devices");
    assert.equal(job.category.stringValue, "emergency_live_wire");
    assert.equal(job.severity.stringValue, "critical");
    assert.equal(job.state.stringValue, "done");
  }

  assert.equal(f.state.sends.length, 2);
  const tokens = f.state.sends.map((message) => message.token).sort();
  assert.deepEqual(tokens, ["token-officer", "token-worker"]);
  for (const message of f.state.sends) {
    assert.equal(message.data.type, "emergency_hazard");
    assert.equal(message.data.emergency, "1");
    assert.equal(message.data.reportId, "rep_em");
    assert.equal(message.data.category, "emergency_live_wire");
    assert.equal(message.data.severity, "critical");
    assert.equal(message.data.latitude, "27.7172");
    assert.equal(message.data.longitude, "85.324");
    assert.equal(message.android.priority, "high");
    assert.equal(message.notification, undefined);
    assert.equal(message.android.notification, undefined);
    assert.match(message.data.title, /EMERGENCY/);
    assert.match(message.data.body, /Severity: critical/);
  }
});

test("an initial emergency submission alerts only registered ward officers", async () => {
  const f = fixture();
  // Simulate a fresh submission: no field worker assigned yet.
  delete f.state.docs.get("reports/rep_em").fields.assignedWorkerId;
  // Keep only the ward officer device; the worker is not a recipient initially.
  f.state.docs.delete("responder_devices/worker-1/devices/token-worker");
  const response = await f.handlers.dispatchEmergency(
    request({ reportId: "rep_em" }),
    {},
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.ok, true);
  assert.equal(payload.dispatched, 1);
  assert.equal(payload.notified, 1);
  const owners = [...f.state.docs.values()]
    .filter((doc) => doc.name.includes("/notification_outbox/"))
    .map((doc) => doc.fields.ownerUid.stringValue);
  assert.deepEqual(owners, ["officer-1"]);
  assert.equal(f.state.sends.length, 1);
  assert.equal(f.state.sends[0].token, "token-officer");
});

test("a repeated emergency dispatch creates no second job or push", async () => {
  const f = fixture();
  await f.handlers.dispatchEmergency(request({ reportId: "rep_em" }), {});
  assert.equal(f.state.sends.length, 2);

  const response = await f.handlers.dispatchEmergency(
    request({ reportId: "rep_em" }),
    {},
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.duplicate, true);
  assert.equal(payload.dispatched, 0);
  assert.equal(f.state.sends.length, 2);
  const jobs = [...f.state.docs.values()].filter((doc) =>
    doc.name.includes("/notification_outbox/"),
  );
  assert.equal(jobs.length, 2);
});

test("an unrelated caller cannot dispatch responders", async () => {
  const f = fixture({
    caller: { localId: "stranger-1", email: "stranger@example.com" },
  });
  const response = await f.handlers.dispatchEmergency(
    request({ reportId: "rep_em" }),
    {},
  );
  assert.equal(response.status, 403);
  assert.equal(f.state.commits.length, 0);
  assert.equal(f.state.sends.length, 0);
});

test("a non-emergency report is refused", async () => {
  const f = fixture({
    report: reportFields({ isEmergency: bool(false) }),
  });
  const response = await f.handlers.dispatchEmergency(
    request({ reportId: "rep_em" }),
    {},
  );
  assert.equal(response.status, 400);
  assert.equal(f.state.commits.length, 0);
});

test("an unauthenticated dispatch request is refused", async () => {
  const f = fixture();
  const response = await f.handlers.dispatchEmergency(
    request({ reportId: "rep_em" }, { authorized: false }),
    {},
  );
  assert.equal(response.status, 401);
  assert.equal(f.state.commits.length, 0);
});

test("a responder device read failure fails the dispatch instead of reporting success", async () => {
  const f = fixture({ devicesReadFailure: true });
  const response = await f.handlers.dispatchEmergency(
    request({ reportId: "rep_em" }),
    {},
  );
  assert.equal(response.status, 502);
  const payload = await response.json();
  assert.equal(payload.error, "Could not load responder devices.");
  assert.equal(f.state.commits.length, 0);
  assert.equal(f.state.sends.length, 0);
  assert.ok(
    f.state.logs.some(
      (entry) => entry.message === "Emergency responder device read failed",
    ),
  );
});

test("a responder without devices is logged and the other responder still gets the alert", async () => {
  const f = fixture();
  f.state.docs.delete("responder_devices/officer-1/devices/token-officer");
  const response = await f.handlers.dispatchEmergency(
    request({ reportId: "rep_em" }),
    {},
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.dispatched, 1);
  assert.equal(f.state.sends.length, 1);
  assert.equal(f.state.sends[0].token, "token-worker");
  assert.ok(
    f.state.logs.some(
      (entry) => entry.message === "Emergency responder has no registered devices",
    ),
  );
});

test("a dispatch with no responder devices logs the miss and is not marked duplicate", async () => {
  const f = fixture();
  f.state.docs.delete("responder_devices/officer-1/devices/token-officer");
  f.state.docs.delete("responder_devices/worker-1/devices/token-worker");
  const response = await f.handlers.dispatchEmergency(
    request({ reportId: "rep_em" }),
    {},
  );
  assert.equal(response.status, 502);
  const payload = await response.json();
  assert.equal(payload.duplicate, false);
  assert.equal(payload.dispatched, 0);
  assert.ok(
    f.state.logs.some(
      (entry) => entry.message === "Emergency dispatch found no responder devices",
    ),
  );
});

test("the cron retry delivers an emergency job and deletes a dead responder token", async () => {
  const f = fixture({
    fcmFailures: { "token-officer": "UNREGISTERED" },
  });
  await f.handlers.dispatchEmergency(request({ reportId: "rep_em" }), {});
  // Put the officer job back into a pending, due state so the sweep picks it.
  const jobEntry = [...f.state.docs.entries()].find(
    ([, doc]) =>
      doc.name.includes("/notification_outbox/") &&
      doc.fields.ownerUid.stringValue === "officer-1",
  );
  assert.ok(jobEntry);
  const [jobRelative, jobDoc] = jobEntry;
  const fields = {
    ...jobDoc.fields,
    state: str("pending"),
    attempts: int(0),
    nextAttemptAt: ts(NOW - 1000),
    devices: {
      mapValue: {
        fields: {
          d1: {
            mapValue: {
              fields: {
                token: str("token-officer"),
                state: str("pending"),
                attempts: int(0),
              },
            },
          },
        },
      },
    },
  };
  delete fields.leaseUntil;
  f.state.docs.set(jobRelative, { ...jobDoc, fields });
  // Restore the token row removed by the first failed send.
  f.state.docs.set("responder_devices/officer-1/devices/token-officer", {
    ...deviceDoc("responder_devices/officer-1/devices/token-officer"),
  });
  f.state.sends.length = 0;
  f.state.commits.length = 0;

  await f.handlers.retryPending({});
  assert.equal(f.state.sends.length, 1);
  assert.equal(f.state.sends[0].data.type, "emergency_hazard");
  assert.equal(f.state.sends[0].data.emergency, "1");
  const deleteWrite = f.state.commits
    .flatMap((commit) => commit.writes || [])
    .find((write) => write.delete);
  assert.ok(deleteWrite);
  assert.match(
    deleteWrite.delete,
    /responder_devices\/officer-1\/devices\/token-officer$/,
  );
});


test("an anonymous report owner can dispatch responders by identity tag", async () => {
  const SECRET = "test-anonymous-secret";
  const tag = await identityTagForUid(SECRET, "citizen-1");
  const f = fixture({
    report: reportFields({
      reporterId: undefined,
      isAnonymous: bool(true),
      identityTag: str(tag),
    }),
  });
  // Remove reporterId field to simulate an anonymous document.
  delete f.state.docs.get("reports/rep_em").fields.reporterId;

  const response = await f.handlers.dispatchEmergency(
    request({ reportId: "rep_em" }),
    { ANONYMOUS_IDENTITY_KEY: SECRET },
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.ok, true);
});

test("a different citizen cannot dispatch an anonymous report", async () => {
  const SECRET = "test-anonymous-secret";
  const tag = await identityTagForUid(SECRET, "citizen-1");
  const f = fixture({
    caller: { localId: "stranger-1", email: "stranger@example.com" },
    report: reportFields({
      reporterId: undefined,
      isAnonymous: bool(true),
      identityTag: str(tag),
    }),
  });
  delete f.state.docs.get("reports/rep_em").fields.reporterId;

  const response = await f.handlers.dispatchEmergency(
    request({ reportId: "rep_em" }),
    { ANONYMOUS_IDENTITY_KEY: SECRET },
  );
  assert.equal(response.status, 403);
});
