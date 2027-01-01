import assert from "node:assert/strict";
import test from "node:test";

import { createReportStatusHandlers } from "../src/report_status.js";

// Field worker authorization for POST /reports/status.
//
// An active `field_workers/{uid}` account may start work or mark its own
// assigned report resolved. Ward officers and super admins keep the existing
// authorization path.

const NOW = Date.UTC(2026, 11, 20, 10, 0, 0);
const PROJECT = "project";
const COMMITTED_AT = "2026-12-20T10:00:05.000Z";
const WORKER = { localId: "worker-1", email: "worker@nagarsathi.com" };
const OFFICER = { localId: "officer-1", email: "officer@nagarsathi.com" };

function str(value) {
  return { stringValue: value };
}

function int(value) {
  return { integerValue: String(value) };
}

function ts(millis) {
  return { timestampValue: new Date(millis).toISOString() };
}

function reportFields(overrides = {}) {
  return {
    title: str("Broken street light"),
    status: str("assigned"),
    ward: int(10),
    municipality: str("KMC"),
    reporterId: str("citizen-1"),
    assignedWorkerId: str("102345"),
    createdAt: ts(Date.UTC(2026, 11, 1, 9, 0, 0)),
    ...overrides,
  };
}

function workerFields(overrides = {}) {
  return {
    uid: str(WORKER.localId),
    workerId: str("102345"),
    workerIdLower: str("102345"),
    fullName: str("Ram Bahadur"),
    email: str(WORKER.email),
    status: str("active"),
    active: { booleanValue: true },
    ...overrides,
  };
}

function officerFields(overrides = {}) {
  return {
    role: str("staff"),
    active: { booleanValue: true },
    assignedWard: int(10),
    municipality: str("KMC"),
    ...overrides,
  };
}

function fixture({
  report = reportFields(),
  worker = workerFields(),
  officer = null,
  admins = [],
  caller = WORKER,
  devices = ["token-one"],
} = {}) {
  const commits = [];
  const sends = [];
  const calls = [];

  const fetchImpl = async (url, init = {}) => {
    const method = init.method || "GET";
    calls.push(`${method} ${url}`);

    if (url.includes("accounts:lookup")) {
      return Response.json({
        users: [{ localId: caller.localId, email: caller.email }],
      });
    }
    if (url.includes("documents:commit")) {
      const body = JSON.parse(init.body);
      commits.push(body);
      const writeResults = (body.writes || []).map(() => ({
        updateTime: COMMITTED_AT,
      }));
      return Response.json({
        writeResults,
        commitTime: COMMITTED_AT,
      });
    }
    if (url.includes("messages:send")) {
      sends.push(JSON.parse(init.body).message);
      return Response.json({ name: "projects/project/messages/1" });
    }
    if (url.includes("/documents/config/admins")) {
      if (!admins.length) return new Response("", { status: 404 });
      return Response.json({
        name: `projects/${PROJECT}/databases/(default)/documents/config/admins`,
        fields: {
          emails: { arrayValue: { values: admins.map((email) => str(email)) } },
        },
      });
    }
    if (url.includes(`/documents/field_workers/${caller.localId}`)) {
      if (!worker) return new Response("", { status: 404 });
      return Response.json({
        name: `projects/${PROJECT}/databases/(default)/documents/field_workers/${caller.localId}`,
        fields: worker,
        updateTime: "2026-12-20T09:00:00.000Z",
      });
    }
    if (url.includes(`/documents/ward_officers/${caller.localId}`)) {
      if (!officer) return new Response("", { status: 404 });
      return Response.json({
        name: `projects/${PROJECT}/databases/(default)/documents/ward_officers/${caller.localId}`,
        fields: officer,
        updateTime: "2026-12-20T09:00:00.000Z",
      });
    }
    if (url.includes("/documents/reports/rep_1/timeline")) {
      return Response.json({ documents: [] });
    }
    if (url.includes("/documents/reports/rep_1")) {
      return Response.json({
        name: `projects/${PROJECT}/databases/(default)/documents/reports/rep_1`,
        fields: report,
        updateTime: "2026-12-20T09:30:00.000Z",
      });
    }
    if (url.includes("/users/citizen-1/devices")) {
      return Response.json({
        documents: devices.map((token) => ({
          name: `projects/${PROJECT}/databases/(default)/documents/users/citizen-1/devices/${token}`,
          fields: { uid: str("citizen-1"), token: str(token) },
        })),
      });
    }
    return new Response("", { status: 404 });
  };

  const handlers = createReportStatusHandlers({
    projectId: () => PROJECT,
    accessToken: async () => "access-token",
    messagingAccessToken: async () => "fcm-access-token",
    superAdminEmails: new Set(["admin@nagarsathi.app"]),
    fetch: fetchImpl,
    now: () => NOW,
    logger: { error() {}, info() {} },
  });

  return { handlers, commits, sends, calls };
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

function statusWrite(commit) {
  return commit.writes.find(
    (write) =>
      String(write.update?.name || "").endsWith("/reports/rep_1") &&
      write.update?.fields?.status,
  );
}

test("Start Work: the assigned active field worker moves the report to in_progress", async () => {
  const f = fixture();
  const response = await f.handlers.updateStatus(
    request({ reportId: "rep_1", status: "in_progress" }),
    {},
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.report.status, "in_progress");
  assert.equal(payload.report.phase, "in_progress");

  const write = statusWrite(f.commits[0]);
  assert.equal(write.update.fields.status.stringValue, "in_progress");
  assert.equal(f.sends.length, 1);
  assert.equal(f.sends[0].data.status, "in_progress");
});

test("Mark Resolved: the assigned active field worker resolves the report", async () => {
  const f = fixture({
    report: reportFields({ status: str("in_progress") }),
  });
  const response = await f.handlers.updateStatus(
    request({ reportId: "rep_1", status: "resolved" }),
    {},
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.report.status, "resolved");
  assert.equal(payload.report.phase, "resolved");

  const write = statusWrite(f.commits[0]);
  assert.equal(write.update.fields.status.stringValue, "resolved");
  assert.equal(f.sends.length, 1);
  assert.equal(f.sends[0].data.status, "resolved");
});

test("an unrelated field worker cannot update the report", async () => {
  const f = fixture({
    worker: workerFields({ workerId: str("999999") }),
  });
  const response = await f.handlers.updateStatus(
    request({ reportId: "rep_1", status: "in_progress" }),
    {},
  );
  assert.equal(response.status, 403);
  assert.equal(
    (await response.json()).error,
    "This report is not assigned to you.",
  );
  assert.equal(f.commits.length, 0);
  assert.equal(f.sends.length, 0);
});

test("a report with no assigned worker is refused to a field worker", async () => {
  const f = fixture({
    report: reportFields({ assignedWorkerId: str("") }),
  });
  const response = await f.handlers.updateStatus(
    request({ reportId: "rep_1", status: "resolved" }),
    {},
  );
  assert.equal(response.status, 403);
  assert.equal(f.commits.length, 0);
  assert.equal(f.sends.length, 0);
});

test("an inactive field worker cannot update the report", async () => {
  const noActiveField = workerFields({ status: str("suspended") });
  delete noActiveField.active;
  const inactiveCases = [
    workerFields({ active: { booleanValue: false }, status: str("suspended") }),
    workerFields({ active: { booleanValue: false } }),
    noActiveField,
  ];
  for (const worker of inactiveCases) {
    const f = fixture({ worker });
    const response = await f.handlers.updateStatus(
      request({ reportId: "rep_1", status: "in_progress" }),
      {},
    );
    assert.equal(response.status, 403);
    assert.equal(
      (await response.json()).error,
      "This worker account is not active.",
    );
    assert.equal(f.commits.length, 0);
    assert.equal(f.sends.length, 0);
  }
});

test("a field worker may not assign, accept, reject or review a report", async () => {
  for (const [current, target] of [
    ["reported", "under_review"],
    ["reported", "accepted"],
    ["reported", "rejected"],
    ["under_review", "assigned"],
  ]) {
    const f = fixture({
      report: reportFields({ status: str(current) }),
    });
    const response = await f.handlers.updateStatus(
      request({ reportId: "rep_1", status: target }),
      {},
    );
    assert.equal(response.status, 403, `${current} -> ${target}`);
    assert.equal(
      (await response.json()).error,
      "Your account cannot change reports to this status.",
    );
    assert.equal(f.commits.length, 0);
    assert.equal(f.sends.length, 0);
  }
});

test("a citizen with no staff or worker record is refused", async () => {
  const f = fixture({ worker: null });
  const response = await f.handlers.updateStatus(
    request({ reportId: "rep_1", status: "in_progress" }),
    {},
  );
  assert.equal(response.status, 403);
  assert.equal((await response.json()).error, "Your staff record was not found.");
  assert.equal(f.commits.length, 0);
});

test("body-supplied worker identity does not grant access", async () => {
  const f = fixture({
    worker: workerFields({ workerId: str("999999") }),
  });
  const response = await f.handlers.updateStatus(
    request({
      reportId: "rep_1",
      status: "in_progress",
      uid: "worker-1",
      workerId: "102345",
      role: "worker",
      active: true,
    }),
    {},
  );
  assert.equal(response.status, 403);
  assert.equal(f.commits.length, 0);
  assert.equal(f.sends.length, 0);
});

test("a request without a Firebase session is refused before any read", async () => {
  const f = fixture();
  const response = await f.handlers.updateStatus(
    request({ reportId: "rep_1", status: "in_progress" }, { authorized: false }),
    {},
  );
  assert.equal(response.status, 401);
  assert.equal(f.calls.some((call) => call.includes("accounts:lookup")), false);
  assert.equal(f.commits.length, 0);
});

test("an active ward officer in the report ward still updates the report", async () => {
  const f = fixture({
    worker: null,
    officer: officerFields(),
    caller: OFFICER,
    report: reportFields({ status: str("reported") }),
  });
  const response = await f.handlers.updateStatus(
    request({ reportId: "rep_1", status: "under_review" }),
    {},
  );
  assert.equal(response.status, 200);
  assert.equal(f.commits.length >= 1, true);
});

test("a super admin still updates a report in another ward", async () => {
  const f = fixture({
    worker: null,
    report: reportFields({ status: str("reported"), ward: int(2) }),
    admins: ["admin@nagarsathi.app"],
    caller: { localId: "admin-1", email: "admin@nagarsathi.app" },
  });
  const response = await f.handlers.updateStatus(
    request({ reportId: "rep_1", status: "under_review" }),
    {},
  );
  assert.equal(response.status, 200);
  assert.equal(f.commits.length >= 1, true);
});
