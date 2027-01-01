import assert from "node:assert/strict";
import test from "node:test";

import { createReportStatusHandlers } from "../src/report_status.js";

// US-38 Stage 3: responder "On My Way", ETA notification and audit trail.

const NOW = Date.UTC(2026, 11, 29, 10, 0, 0);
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
    createdAt: ts(Date.UTC(2026, 11, 28, 9, 0, 0)),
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
    name: str("Ward Officer"),
    ...overrides,
  };
}

function workerFields(overrides = {}) {
  return {
    uid: str("worker-1"),
    name: str("Field Worker"),
    workerId: str("102345"),
    workerIdLower: str("102345"),
    status: str("active"),
    active: bool(true),
    ...overrides,
  };
}

function fixture({
  report = reportFields(),
  docs = {},
  caller = { localId: "officer-1", email: "officer@example.com" },
} = {}) {
  const state = {
    docs: new Map(),
    commits: [],
    sends: [],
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
  state.docs.set("ward_officers/officer-other-ward", {
    name: `${BASE}ward_officers/officer-other-ward`,
    fields: officerFields({ assignedWard: int(11) }),
    updateTime: new Date(NOW).toISOString(),
  });
  state.docs.set("ward_officers/officer-inactive", {
    name: `${BASE}ward_officers/officer-inactive`,
    fields: officerFields({ status: str("suspended"), active: bool(false) }),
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
    fields: workerFields({ active: bool(false), status: str("inactive") }),
    updateTime: new Date(NOW).toISOString(),
  });
  state.docs.set("field_workers/worker-other", {
    name: `${BASE}field_workers/worker-other`,
    fields: workerFields({
      uid: str("worker-other"),
      workerId: str("999999"),
      workerIdLower: str("999999"),
    }),
    updateTime: new Date(NOW).toISOString(),
  });
  state.docs.set("users/citizen-1/devices/token-citizen", {
    name: `${BASE}users/citizen-1/devices/token-citizen`,
    fields: { uid: str("citizen-1"), token: str("token-citizen") },
    updateTime: new Date(NOW).toISOString(),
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
    if (url.includes("accounts:lookup")) {
      return Response.json({
        users: [{ localId: caller.localId, email: caller.email }],
      });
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
      return Response.json({ name: "projects/project/messages/1" });
    }
    if (method === "GET") {
      const rest = String(url.split("/documents/")[1] || "").split("?")[0];
      if (rest === "config/admins") return new Response("", { status: 404 });
      const doc = state.docs.get(rest);
      if (doc) return Response.json(doc);
      if (rest.endsWith("/devices")) {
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
    logger: { error() {}, info() {} },
  });

  return { handlers, state };
}

function request(body, { authorized = true } = {}) {
  const headers = { "Content-Type": "application/json" };
  if (authorized) headers.Authorization = "Bearer id-token";
  return new Request("https://worker.test/reports/emergency/on-my-way", {
    method: "POST",
    headers,
    body: JSON.stringify(body),
  });
}

function audits(state) {
  return [...state.docs.entries()].filter(([relative]) =>
    relative.startsWith("emergency_dispatches/"),
  );
}

test("an authorized ward officer marks On My Way, records audit and notifies the citizen with an estimated ETA", async () => {
  const f = fixture();
  const response = await f.handlers.onMyWay(
    request({
      reportId: "rep_em",
      latitude: 27.7272,
      longitude: 85.324,
    }),
    {},
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.ok, true);
  assert.equal(payload.responderRole, "ward_officer");
  assert.equal(payload.duplicate, false);
  // ~1112 m at ~500 m/min -> ceil = 3 minutes.
  assert.equal(payload.etaMinutes, 3);

  const report = f.state.docs.get("reports/rep_em");
  assert.equal(report.fields.status.stringValue, "reported");
  assert.equal(report.fields.onMyWayBy.stringValue, "officer-1");
  assert.equal(report.fields.onMyWayRole.stringValue, "ward_officer");
  assert.equal(report.fields.onMyWayEtaMinutes.integerValue, "3");
  assert.ok(report.fields.onMyWayAt.timestampValue);

  const rows = audits(f.state);
  assert.equal(rows.length, 1);
  const [auditId, auditDoc] = rows[0];
  assert.match(auditId, /^emergency_dispatches\/dispatch_rep_em_/);
  assert.equal(auditDoc.fields.reportId.stringValue, "rep_em");
  assert.equal(auditDoc.fields.responderUid.stringValue, "officer-1");
  assert.equal(auditDoc.fields.responderRole.stringValue, "ward_officer");
  assert.ok(auditDoc.fields.respondedAt.timestampValue);
  assert.equal(auditDoc.fields.etaMinutes.integerValue, "3");

  // Citizen push and in-app history row.
  assert.equal(f.state.sends.length, 1);
  const message = f.state.sends[0];
  assert.equal(message.token, "token-citizen");
  assert.equal(message.data.type, "emergency_on_way");
  assert.equal(message.data.reportId, "rep_em");
  assert.match(message.notification.title, /Responder on the way/);
  assert.match(message.notification.body, /3 minutes/);
  assert.match(message.notification.body, /estimate/i);
  assert.match(message.notification.body, /not a guaranteed/i);

  const history = [...f.state.docs.entries()].find(([relative]) =>
    relative.startsWith("users/citizen-1/notifications/"),
  );
  assert.ok(history, "expected a citizen notification history row");
  assert.equal(history[1].fields.type.stringValue, "emergency_on_way");
});

test("the assigned active field worker can mark On My Way", async () => {
  const f = fixture({
    caller: { localId: "worker-1", email: "worker@example.com" },
  });
  const response = await f.handlers.onMyWay(
    request({ reportId: "rep_em", latitude: 27.7272, longitude: 85.324 }),
    {},
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.responderRole, "field_worker");
  assert.equal(payload.etaMinutes, 3);
  const [, auditDoc] = audits(f.state)[0];
  assert.equal(auditDoc.fields.responderRole.stringValue, "field_worker");
  assert.equal(auditDoc.fields.responderUid.stringValue, "worker-1");
});

test("a repeated On My Way request does not duplicate the audit or the notification", async () => {
  const f = fixture();
  const body = { reportId: "rep_em", latitude: 27.7272, longitude: 85.324 };
  const first = await f.handlers.onMyWay(request(body), {});
  assert.equal(first.status, 200);
  assert.equal((await first.json()).duplicate, false);
  assert.equal(f.state.sends.length, 1);

  const second = await f.handlers.onMyWay(request(body), {});
  assert.equal(second.status, 200);
  const payload = await second.json();
  assert.equal(payload.ok, true);
  assert.equal(payload.duplicate, true);
  assert.equal(payload.etaMinutes, 3);
  assert.equal(audits(f.state).length, 1);
  assert.equal(f.state.sends.length, 1);
});

test("unavailable GPS still records On My Way and notifies without an ETA", async () => {
  const f = fixture();
  const response = await f.handlers.onMyWay(request({ reportId: "rep_em" }), {});
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.ok, true);
  assert.equal(payload.etaMinutes, null);
  assert.equal(payload.estimated, false);

  const report = f.state.docs.get("reports/rep_em");
  assert.equal(report.fields.onMyWayBy.stringValue, "officer-1");
  assert.equal(report.fields.onMyWayEtaMinutes, undefined);

  const [, auditDoc] = audits(f.state)[0];
  assert.equal(auditDoc.fields.etaMinutes, undefined);
  assert.ok(auditDoc.fields.respondedAt.timestampValue);

  assert.equal(f.state.sends.length, 1);
  const message = f.state.sends[0];
  assert.equal(message.data.type, "emergency_on_way");
  assert.match(message.notification.body, /not available/i);
});

test("invalid GPS coordinates are ignored without an ETA", async () => {
  const f = fixture();
  const response = await f.handlers.onMyWay(
    request({ reportId: "rep_em", latitude: 999, longitude: "bad" }),
    {},
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.ok, true);
  assert.equal(payload.etaMinutes, null);
});

test("a report without coordinates records the response without an ETA", async () => {
  const f = fixture({
    report: reportFields({ latitude: undefined, longitude: undefined }),
  });
  const response = await f.handlers.onMyWay(
    request({ reportId: "rep_em", latitude: 27.7272, longitude: 85.324 }),
    {},
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.ok, true);
  assert.equal(payload.etaMinutes, null);
});

test("unauthorized responders are refused with no audit record and no notification", async () => {
  const cases = [
    {
      name: "stranger",
      caller: { localId: "stranger-1", email: "stranger@example.com" },
    },
    {
      name: "officer of another ward",
      caller: { localId: "officer-other-ward", email: "other@example.com" },
    },
    {
      name: "inactive officer",
      caller: { localId: "officer-inactive", email: "inactive@example.com" },
    },
    {
      name: "officer with admin role",
      caller: { localId: "officer-admin-role", email: "adminrole@example.com" },
    },
    {
      name: "another field worker",
      caller: { localId: "worker-other", email: "otherworker@example.com" },
    },
    {
      name: "inactive field worker",
      caller: { localId: "worker-inactive", email: "inactiveworker@example.com" },
    },
  ];

  for (const entry of cases) {
    const f = fixture({ caller: entry.caller });
    const response = await f.handlers.onMyWay(
      request({ reportId: "rep_em", latitude: 27.7272, longitude: 85.324 }),
      {},
    );
    assert.equal(response.status, 403, `${entry.name} must be refused`);
    assert.equal(audits(f.state).length, 0, `${entry.name} must not create audit`);
    assert.equal(f.state.commits.length, 0);
    assert.equal(f.state.sends.length, 0);
  }
});

test("a worker who is not assigned to the report is refused", async () => {
  const f = fixture({
    report: reportFields({ assignedWorkerId: str("999999") }),
    caller: { localId: "worker-1", email: "worker@example.com" },
  });
  const response = await f.handlers.onMyWay(
    request({ reportId: "rep_em", latitude: 27.7272, longitude: 85.324 }),
    {},
  );
  assert.equal(response.status, 403);
  assert.equal(audits(f.state).length, 0);
});

test("an unauthenticated request is refused", async () => {
  const f = fixture();
  const response = await f.handlers.onMyWay(
    request({ reportId: "rep_em" }, { authorized: false }),
    {},
  );
  assert.equal(response.status, 401);
  assert.equal(audits(f.state).length, 0);
});

test("non-emergency, cancelled and resolved reports cannot start On My Way", async () => {
  const nonEmergency = fixture({
    report: reportFields({ isEmergency: bool(false) }),
  });
  assert.equal(
    (await nonEmergency.handlers.onMyWay(request({ reportId: "rep_em" }), {}))
      .status,
    400,
  );
  assert.equal(audits(nonEmergency.state).length, 0);

  const cancelled = fixture({
    report: reportFields({ status: str("cancelled") }),
  });
  assert.equal(
    (await cancelled.handlers.onMyWay(request({ reportId: "rep_em" }), {}))
      .status,
    409,
  );
  assert.equal(audits(cancelled.state).length, 0);

  const resolved = fixture({
    report: reportFields({ status: str("resolved") }),
  });
  assert.equal(
    (await resolved.handlers.onMyWay(request({ reportId: "rep_em" }), {}))
      .status,
    409,
  );
  assert.equal(audits(resolved.state).length, 0);
});

test("the citizen notification is skipped when the report has no owner devices", async () => {
  const f = fixture({
    docs: {
      "users/citizen-1/devices/token-citizen": {
        fields: { uid: str("citizen-1"), token: str("token-citizen") },
      },
    },
  });
  // Remove the citizen device so no push can be delivered.
  f.state.docs.delete("users/citizen-1/devices/token-citizen");
  const response = await f.handlers.onMyWay(
    request({ reportId: "rep_em", latitude: 27.7272, longitude: 85.324 }),
    {},
  );
  assert.equal(response.status, 200);
  assert.equal(audits(f.state).length, 1);
  assert.equal(f.state.sends.length, 0);
});
