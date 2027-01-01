import assert from "node:assert/strict";
import test from "node:test";

import { createReportStatusHandlers } from "../src/report_status.js";

// US-38: an emergency report assigned to a field worker must also dispatch
// the loud responder alert to that worker. Ward officers were alerted at
// submission; this adds only the newly assigned worker.

const NOW = Date.UTC(2026, 11, 22, 10, 0, 0);
const PROJECT = "project";
const BASE = `projects/${PROJECT}/databases/(default)/documents/`;

function str(value) {
  return { stringValue: value };
}
function int(value) {
  return { integerValue: String(value) };
}
function bool(value) {
  return { booleanValue: value };
}
function ts(millis) {
  return { timestampValue: new Date(millis).toISOString() };
}
function dbl(value) {
  return { doubleValue: value };
}

function reportFields(overrides = {}) {
  return {
    status: str("accepted"),
    ward: int(10),
    municipality: str("KMC"),
    reporterId: str("citizen-1"),
    category: str("emergency"),
    subcategory: str("emergency_live_wire"),
    priority: str("critical"),
    isEmergency: bool(true),
    latitude: dbl(27.7172),
    longitude: dbl(85.324),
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
    uid: str("worker-1"),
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

function fixture({ report = reportFields(), worker = workerFields() } = {}) {
  const state = {
    docs: new Map(),
    commits: [],
    sends: [],
    calls: [],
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
  state.docs.set("field_workers/worker-1", {
    name: `${BASE}field_workers/worker-1`,
    fields: worker,
    updateTime: new Date(NOW).toISOString(),
  });
  state.docs.set("responder_devices/worker-1/devices/token-worker", {
    ...deviceDoc("responder_devices/worker-1/devices/token-worker"),
  });
  state.docs.set("responder_devices/officer-1/devices/token-officer", {
    ...deviceDoc("responder_devices/officer-1/devices/token-officer"),
  });

  const fetchImpl = async (url, init = {}) => {
    const method = init.method || "GET";
    state.calls.push(`${method} ${url}`);

    if (url.includes("accounts:lookup")) {
      return Response.json({
        users: [{ localId: "officer-1", email: "officer@example.com" }],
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
  return new Request("https://worker.test/reports/status", {
    method: "POST",
    headers,
    body: JSON.stringify(body),
  });
}

test("assigning an emergency report dispatches the alert to the assigned worker", async () => {
  const f = fixture();
  const response = await f.handlers.updateStatus(
    request({
      reportId: "rep_em",
      status: "assigned",
      assignedTeam: "maintenance",
      assignedWorkerId: "102345",
      assignedStaff: "Ram Bahadur",
    }),
    {},
  );
  assert.equal(response.status, 200);

  // An emergency outbox job must have been created for the worker.
  const workerJobs = [...f.state.docs.values()].filter(
    (doc) =>
      doc.name.includes("/notification_outbox/") &&
      doc.fields?.ownerUid?.stringValue === "worker-1" &&
      doc.fields?.type?.stringValue === "emergency_hazard",
  );
  assert.equal(workerJobs.length, 1, "expected one worker emergency job");

  // The worker's device token must have been sent.
  const workerSends = f.state.sends.filter(
    (m) => m.token === "token-worker",
  );
  assert.equal(workerSends.length, 1, "expected one push to worker token");
  assert.equal(workerSends[0].data.emergency, "1");
});

test("re-assigning the same worker does not duplicate the emergency job", async () => {
  const f = fixture();
  await f.handlers.updateStatus(
    request({
      reportId: "rep_em",
      status: "assigned",
      assignedTeam: "maintenance",
      assignedWorkerId: "102345",
      assignedStaff: "Ram Bahadur",
    }),
    {},
  );
  const before = f.state.sends.length;
  // move to in_progress then back to assigned with same worker
  await f.handlers.updateStatus(
    request({ reportId: "rep_em", status: "in_progress" }),
    {},
  );
  await f.handlers.updateStatus(
    request({
      reportId: "rep_em",
      status: "assigned",
      assignedTeam: "maintenance",
      assignedWorkerId: "102345",
      assignedStaff: "Ram Bahadur",
    }),
    {},
  );
  const workerSends = f.state.sends.filter((m) => m.token === "token-worker");
  assert.equal(workerSends.length, 1, "worker should receive only one push");
});

test("assigning a non-emergency report does not trigger emergency dispatch", async () => {
  const f = fixture({ report: reportFields({ isEmergency: bool(false) }) });
  // isEmergency false -> report.isEmergency !== true, no emergency dispatch
  const response = await f.handlers.updateStatus(
    request({
      reportId: "rep_em",
      status: "assigned",
      assignedTeam: "maintenance",
      assignedWorkerId: "102345",
      assignedStaff: "Ram Bahadur",
    }),
    {},
  );
  assert.equal(response.status, 200);
  const emergencyJobs = [...f.state.docs.values()].filter(
    (doc) =>
      doc.name.includes("/notification_outbox/") &&
      doc.fields?.type?.stringValue === "emergency_hazard",
  );
  assert.equal(emergencyJobs.length, 0);
});
