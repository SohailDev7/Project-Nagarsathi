import assert from "node:assert/strict";
import test from "node:test";

import { createReportStatusHandlers } from "../src/report_status.js";

// US-27/US-32: walk a report through all five phases against a Firestore-like
// fake that enforces `exists: false` and `updateTime` preconditions. This
// catches the job, history and timeline id collisions that a stateless fake
// cannot see.

const NOW = Date.UTC(2026, 11, 20, 10, 0, 0);
const PROJECT = "project";
const BASE = `projects/${PROJECT}/databases/(default)/documents/`;

function str(value) {
  return { stringValue: value };
}

function int(value) {
  return { integerValue: String(value) };
}

function ts(millis) {
  return { timestampValue: new Date(millis).toISOString() };
}

function fixture() {
  const docs = new Map();
  let clock = NOW;
  const commits = [];
  const sends = [];
  const fetchImpl = async (url, init = {}) => {
    const method = init.method || "GET";

    if (url.includes("accounts:lookup")) {
      return Response.json({
        users: [{ localId: "officer-1", email: "officer@nagarsathi.com" }],
      });
    }

    if (url.includes("documents:commit")) {
      const body = JSON.parse(init.body);
      commits.push(body);
      for (const write of body.writes || []) {
        if (write.delete) continue;
        const name = write.update?.name;
        const existing = docs.get(name);
        const guard = write.currentDocument;
        if (guard?.exists === false && existing) {
          return Response.json(
            { error: { status: "ALREADY_EXISTS" } },
            { status: 409 },
          );
        }
        if (guard?.updateTime && existing?.updateTime !== guard.updateTime) {
          return Response.json(
            { error: { status: "FAILED_PRECONDITION" } },
            { status: 409 },
          );
        }
      }

      clock += 1000;
      const updateTime = new Date(clock).toISOString();
      const results = (body.writes || []).map((write) => {
        if (write.delete) {
          docs.delete(write.delete);
          return { updateTime };
        }
        const name = write.update.name;
        const existing = docs.get(name);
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
            fields[transform.fieldPath] = ts(clock);
          }
          if (transform.appendMissingElements) {
            const added = transform.appendMissingElements.values || [];
            const current = fields[transform.fieldPath]?.arrayValue?.values || [];
            fields[transform.fieldPath] = {
              arrayValue: { values: [...current, ...added] },
            };
          }
        }
        docs.set(name, { name, fields, updateTime });
        return { updateTime };
      });
      return Response.json({
        writeResults: results,
        commitTime: updateTime,
      });
    }

    if (url.includes("messages:send")) {
      sends.push(JSON.parse(init.body).message);
      return Response.json({ name: "projects/project/messages/1" });
    }

    if (method === "GET") {
      const rest = String(url.split("/documents/")[1] || "").split("?")[0];
      if (rest === "config/admins") return new Response("", { status: 404 });
      if (rest === "reports/rep_1/timeline") {
        return Response.json({
          documents: [...docs.values()].filter((doc) =>
            doc.name.includes("/reports/rep_1/timeline/"),
          ),
        });
      }
      if (rest === "users/citizen-1/devices") {
        return Response.json({
          documents: [
            {
              name: `${BASE}users/citizen-1/devices/token-one`,
              fields: { uid: str("citizen-1"), token: str("token-one") },
              updateTime: new Date(NOW).toISOString(),
            },
          ],
        });
      }
      const doc = docs.get(`${BASE}${rest}`);
      if (doc) return Response.json(doc);
      return new Response("", { status: 404 });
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
    logger: { error() {} },
  });

  docs.set(`${BASE}reports/rep_1`, {
    name: `${BASE}reports/rep_1`,
    updateTime: new Date(NOW).toISOString(),
    fields: {
      status: str("reported"),
      ward: int(10),
      municipality: str("KMC"),
      reporterId: str("citizen-1"),
      createdAt: ts(Date.UTC(2026, 11, 1, 9, 0, 0)),
    },
  });
  docs.set(`${BASE}ward_officers/officer-1`, {
    name: `${BASE}ward_officers/officer-1`,
    updateTime: new Date(NOW).toISOString(),
    fields: {
      role: str("staff"),
      status: str("active"),
      active: { booleanValue: true },
      assignedWard: int(10),
      municipality: str("KMC"),
    },
  });

  return { handlers, docs, commits, sends };
}

function request(body) {
  return new Request("https://worker.test/reports/status", {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: "Bearer id-token",
    },
    body: JSON.stringify(body),
  });
}

function idsWith(docs, marker) {
  return [...docs.keys()]
    .filter((name) => name.includes(marker))
    .map((name) => name.split("/").pop());
}

test("all five phases transition, notify and persist without id collisions", async () => {
  const f = fixture();
  const steps = [
    { reportId: "rep_1", status: "under_review" },
    {
      reportId: "rep_1",
      status: "assigned",
      assignedTeam: "roads",
      progressNote: "Roads crew starts tomorrow morning.",
    },
    {
      reportId: "rep_1",
      status: "in_progress",
      progressNote: "Crew reached the site.",
    },
    {
      reportId: "rep_1",
      status: "resolved",
      resolutionNote: "The road is fixed.",
      resolutionPhotos: ["https://example.com/done.jpg"],
    },
  ];

  for (const body of steps) {
    const response = await f.handlers.updateStatus(request(body), {});
    assert.equal(response.status, 200, `transition to ${body.status} failed`);
    const payload = await response.json();
    assert.equal(payload.report.status, body.status);
    assert.equal(payload.notification.notified, 1);
  }

  const report = f.docs.get(`${BASE}reports/rep_1`);
  assert.equal(report.fields.status.stringValue, "resolved");
  assert.equal(report.fields.assignedTeam.stringValue, "roads");
  assert.equal(report.fields.resolutionNote.stringValue, "The road is fixed.");
  assert.ok(report.fields.assignedAt.timestampValue);
  assert.ok(report.fields.inProgressAt.timestampValue);
  const notes = report.fields.progressNotes.arrayValue.values.map(
    (value) => value.mapValue.fields.body.stringValue,
  );
  assert.deepEqual(notes, [
    "Roads crew starts tomorrow morning.",
    "Crew reached the site.",
  ]);

  const timelineIds = idsWith(f.docs, "/reports/rep_1/timeline/").sort();
  assert.deepEqual(timelineIds, [
    "assigned",
    "in_progress",
    "resolved",
    "submitted",
  ]);

  const outboxIds = idsWith(f.docs, "/notification_outbox/");
  assert.equal(outboxIds.length, 4);
  assert.equal(new Set(outboxIds).size, 4);
  const outboxStatuses = outboxIds
    .map((id) => f.docs.get(`${BASE}notification_outbox/${id}`))
    .map((doc) => doc.fields.status.stringValue)
    .sort();
  assert.deepEqual(outboxStatuses, [
    "assigned",
    "in_progress",
    "resolved",
    "under_review",
  ]);

  const historyIds = idsWith(f.docs, "/users/citizen-1/notifications/");
  assert.equal(historyIds.length, 4);
  assert.equal(new Set(historyIds).size, 4);
  const historyStatuses = historyIds
    .map((id) => f.docs.get(`${BASE}users/citizen-1/notifications/${id}`))
    .map((doc) => doc.fields.status.stringValue)
    .sort();
  assert.deepEqual(historyStatuses, [
    "assigned",
    "in_progress",
    "resolved",
    "under_review",
  ]);

  assert.deepEqual(
    f.sends.map((message) => message.data.status),
    ["under_review", "assigned", "in_progress", "resolved"],
  );
  assert.deepEqual(
    f.sends.map((message) => message.data.phase),
    ["assigned", "assigned", "in_progress", "resolved"],
  );
  for (const message of f.sends) {
    assert.equal(message.data.type, "report_status");
    assert.equal(message.token, "token-one");
    assert.ok(message.notification.title.includes("NS-MGK31S"));
    assert.ok(message.notification.body.length > 0);
  }
});

test("re-entering a phase updates its milestone and queues a fresh event", async () => {
  const f = fixture();
  const statuses = [
    "under_review",
    "assigned",
    "in_progress",
    "resolved",
    "in_progress",
    "resolved",
  ];
  for (const status of statuses) {
    const body = { reportId: "rep_1", status };
    if (status === "resolved") {
      body.resolutionNote = "The road is fixed.";
      body.resolutionPhotos = ["https://example.com/done.jpg"];
    }
    const response = await f.handlers.updateStatus(request(body), {});
    assert.equal(response.status, 200, `transition to ${status} failed`);
  }

  const timelineIds = idsWith(f.docs, "/reports/rep_1/timeline/").sort();
  assert.deepEqual(timelineIds, [
    "assigned",
    "in_progress",
    "resolved",
    "submitted",
  ]);
  const outboxIds = idsWith(f.docs, "/notification_outbox/");
  assert.equal(outboxIds.length, 6);
  assert.equal(new Set(outboxIds).size, 6);
  const historyIds = idsWith(f.docs, "/users/citizen-1/notifications/");
  assert.equal(historyIds.length, 6);
  assert.equal(new Set(historyIds).size, 6);
  assert.equal(f.sends.length, 6);
  assert.equal(
    f.docs.get(`${BASE}reports/rep_1`).fields.status.stringValue,
    "resolved",
  );
});

test("assignment metadata is validated before any write", async () => {
  const cases = [
    { reportId: "rep_1", status: "in_progress", assignedTeam: "roads" },
    { reportId: "rep_1", status: "assigned", assignedTeam: "bad team!" },
    { reportId: "rep_1", status: "under_review", progressNote: "Too early" },
    { reportId: "rep_1", status: "resolved" },
    {
      reportId: "rep_1",
      status: "resolved",
      resolutionNote: "The road is fixed.",
    },
    {
      reportId: "rep_1",
      status: "assigned",
      assignedTeam: "roads",
      progressNote: "no",
    },
  ];
  for (const body of cases) {
    const f = fixture();
    const response = await f.handlers.updateStatus(request(body), {});
    assert.equal(response.status, 400, JSON.stringify(body));
    assert.equal(f.commits.length, 0);
    assert.equal(f.sends.length, 0);
  }
});
