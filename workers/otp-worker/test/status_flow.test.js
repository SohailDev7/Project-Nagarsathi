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

function fixture({
  caller = { localId: "officer-1", email: "officer@nagarsathi.com" },
  report = null,
  fieldWorker = null,
} = {}) {
  const docs = new Map();
  let clock = NOW;
  const commits = [];
  const sends = [];
  const fetchImpl = async (url, init = {}) => {
    const method = init.method || "GET";

    if (url.includes("accounts:lookup")) {
      return Response.json({ users: [caller] });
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
    fields: report || {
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
      active: { booleanValue: true },
      assignedWard: int(10),
      municipality: str("KMC"),
    },
  });
  if (fieldWorker) {
    docs.set(`${BASE}field_workers/${caller.localId}`, {
      name: `${BASE}field_workers/${caller.localId}`,
      updateTime: new Date(NOW).toISOString(),
      fields: fieldWorker,
    });
  }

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
    { reportId: "rep_1", status: "accepted" },
    {
      reportId: "rep_1",
      status: "assigned",
      assignedTeam: "roads",
      assignedWorkerId: "102345",
      assignedStaff: "Ram Bahadur",
      progressNote: "Roads crew starts tomorrow morning.",
    },
    {
      reportId: "rep_1",
      status: "in_progress",
      progressNote: "Crew reached the site.",
    },
    { reportId: "rep_1", status: "resolved" },
  ];
  const expectedStatuses = [
    "under_review",
    "accepted",
    "assigned",
    "in_progress",
    "resolved",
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
  assert.equal(report.fields.assignedWorkerId.stringValue, "102345");
  assert.equal(report.fields.assignedStaff.stringValue, "Ram Bahadur");
  assert.ok(report.fields.assignedAt.timestampValue);
  assert.ok(report.fields.inProgressAt.timestampValue);
  assert.ok(report.fields.resolvedAt.timestampValue);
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
  assert.equal(outboxIds.length, 5);
  assert.equal(new Set(outboxIds).size, 5);
  for (const status of expectedStatuses) {
    assert.ok(
      outboxIds.some((id) => id.includes(`_${status}_`)),
      `missing notification id for ${status}`,
    );
  }
  const outboxStatuses = outboxIds
    .map((id) => f.docs.get(`${BASE}notification_outbox/${id}`))
    .map((doc) => doc.fields.status.stringValue)
    .sort();
  assert.deepEqual(outboxStatuses, [...expectedStatuses].sort());

  const historyIds = idsWith(f.docs, "/users/citizen-1/notifications/");
  assert.equal(historyIds.length, 5);
  assert.equal(new Set(historyIds).size, 5);
  const historyStatuses = historyIds
    .map((id) => f.docs.get(`${BASE}users/citizen-1/notifications/${id}`))
    .map((doc) => doc.fields.status.stringValue)
    .sort();
  assert.deepEqual(historyStatuses, [...expectedStatuses].sort());

  assert.deepEqual(
    f.sends.map((message) => message.data.status),
    expectedStatuses,
  );
  assert.deepEqual(
    f.sends.map((message) => message.data.phase),
    ["assigned", "assigned", "assigned", "in_progress", "resolved"],
  );
  for (const message of f.sends) {
    assert.equal(message.data.type, "report_status");
    assert.equal(message.token, "token-one");
    assert.ok(message.notification.title.includes("NS-MGK31S"));
    assert.ok(message.notification.body.length > 0);
    // The push id matches the server history row id, so the phone can merge
    // the local bell row with the history row.
    assert.ok(
      historyIds.includes(message.data.notificationId),
      `notificationId ${message.data.notificationId} has no history row`,
    );
  }
});

test("the field worker starts and resolves through the worker with push and history", async () => {
  const f = fixture({
    caller: { localId: "worker-1", email: "kmcworker01@nagarsathi.com" },
    report: {
      status: str("assigned"),
      ward: int(10),
      municipality: str("KMC"),
      reporterId: str("citizen-1"),
      assignedTeam: str("roads"),
      assignedWorkerId: str("250668"),
      createdAt: ts(Date.UTC(2026, 11, 1, 9, 0, 0)),
    },
    fieldWorker: {
      active: { booleanValue: true },
      workerId: str("250668"),
      fullName: str("Sohail Khan"),
    },
  });

  const started = await f.handlers.updateStatus(
    request({ reportId: "rep_1", status: "in_progress" }),
    {},
  );
  assert.equal(started.status, 200);
  const startedBody = await started.json();
  assert.equal(startedBody.report.status, "in_progress");
  assert.equal(startedBody.notification.notified, 1);

  // Resolving requires at least one proof photo.
  const noPhotos = await f.handlers.updateStatus(
    request({ reportId: "rep_1", status: "resolved" }),
    {},
  );
  assert.equal(noPhotos.status, 400);

  const resolved = await f.handlers.updateStatus(
    request({
      reportId: "rep_1",
      status: "resolved",
      resolutionPhotos: ["https://res.cloudinary.com/demo/image/upload/done.jpg"],
      resolutionNote: "The road is fixed.",
    }),
    {},
  );
  assert.equal(resolved.status, 200);
  const resolvedBody = await resolved.json();
  assert.equal(resolvedBody.report.status, "resolved");
  assert.equal(resolvedBody.notification.notified, 1);

  const report = f.docs.get(`${BASE}reports/rep_1`);
  assert.equal(report.fields.status.stringValue, "resolved");
  assert.equal(report.fields.resolvedByWorkerId.stringValue, "250668");
  assert.equal(report.fields.resolutionNote.stringValue, "The road is fixed.");
  assert.equal(
    report.fields.resolutionPhotos.arrayValue.values[0].stringValue,
    "https://res.cloudinary.com/demo/image/upload/done.jpg",
  );
  assert.ok(report.fields.inProgressAt.timestampValue);
  assert.ok(report.fields.resolvedAt.timestampValue);

  assert.deepEqual(
    f.sends.map((message) => message.data.status),
    ["in_progress", "resolved"],
  );
  assert.deepEqual(
    f.sends.map((message) => message.data.phase),
    ["in_progress", "resolved"],
  );
  const historyIds = idsWith(f.docs, "/users/citizen-1/notifications/");
  assert.equal(historyIds.length, 2);
  assert.equal(new Set(historyIds).size, 2);
  assert.deepEqual(
    new Set(f.sends.map((message) => message.data.notificationId)),
    new Set(historyIds),
  );

  // The same resolution request twice changes nothing and sends no duplicate.
  const sendsBefore = f.sends.length;
  const repeated = await f.handlers.updateStatus(
    request({
      reportId: "rep_1",
      status: "resolved",
      resolutionPhotos: ["https://res.cloudinary.com/demo/image/upload/done.jpg"],
    }),
    {},
  );
  assert.equal(repeated.status, 200);
  assert.equal((await repeated.json()).notification.state, "unchanged");
  assert.equal(f.sends.length, sendsBefore);
  assert.equal(idsWith(f.docs, "/users/citizen-1/notifications/").length, 2);
});

test("a field worker cannot resolve another worker's report or assign work", async () => {
  const report = {
    status: str("assigned"),
    ward: int(10),
    municipality: str("KMC"),
    reporterId: str("citizen-1"),
    assignedTeam: str("roads"),
    assignedWorkerId: str("250668"),
  };
  const other = fixture({
    caller: { localId: "worker-2", email: "kmcworker02@nagarsathi.com" },
    report,
    fieldWorker: {
      active: { booleanValue: true },
      workerId: str("999999"),
      fullName: str("Other Worker"),
    },
  });
  const refused = await other.handlers.updateStatus(
    request({ reportId: "rep_1", status: "in_progress" }),
    {},
  );
  assert.equal(refused.status, 403);
  assert.equal(other.commits.length, 0);
  assert.equal(other.sends.length, 0);

  const owner = fixture({
    caller: { localId: "worker-1", email: "kmcworker01@nagarsathi.com" },
    report,
    fieldWorker: {
      active: { booleanValue: true },
      workerId: str("250668"),
      fullName: str("Sohail Khan"),
    },
  });
  const assign = await owner.handlers.updateStatus(
    request({
      reportId: "rep_1",
      status: "assigned",
      assignedTeam: "sanitation",
      assignedWorkerId: "250669",
      assignedStaff: "Someone Else",
    }),
    {},
  );
  assert.equal(assign.status, 403);
  assert.equal(owner.commits.length, 0);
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
    const response = await f.handlers.updateStatus(
      request({ reportId: "rep_1", status }),
      {},
    );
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
    {
      reportId: "rep_1",
      status: "assigned",
      assignedTeam: "roads",
      progressNote: "no",
    },
    {
      reportId: "rep_1",
      status: "assigned",
      assignedWorkerId: "12ab",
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

test("an existing assignment can change worker without a status transition", async () => {
  const f = fixture();
  const steps = [
    { reportId: "rep_1", status: "under_review" },
    {
      reportId: "rep_1",
      status: "assigned",
      assignedTeam: "roads",
      assignedWorkerId: "102345",
      assignedStaff: "Ram Bahadur",
      progressNote: "Roads crew starts tomorrow morning.",
    },
    {
      reportId: "rep_1",
      status: "assigned",
      assignedTeam: "sanitation",
      assignedWorkerId: "102346",
      assignedStaff: "Sita Rai",
      progressNote: "Sanitation crew takes over.",
    },
  ];

  for (const body of steps) {
    const response = await f.handlers.updateStatus(request(body), {});
    assert.equal(response.status, 200, JSON.stringify(body));
  }

  const report = f.docs.get(`${BASE}reports/rep_1`);
  assert.equal(report.fields.status.stringValue, "assigned");
  assert.equal(report.fields.assignedTeam.stringValue, "sanitation");
  assert.equal(report.fields.assignedWorkerId.stringValue, "102346");
  assert.equal(report.fields.assignedStaff.stringValue, "Sita Rai");
  const notes = report.fields.progressNotes.arrayValue.values.map(
    (value) => value.mapValue.fields.body.stringValue,
  );
  assert.deepEqual(notes, [
    "Roads crew starts tomorrow morning.",
    "Sanitation crew takes over.",
  ]);
  const timelineIds = idsWith(f.docs, "/reports/rep_1/timeline/").sort();
  assert.deepEqual(timelineIds, ["assigned", "submitted"]);
  assert.equal(f.sends.length, 3);

  const commitsBefore = f.commits.length;
  const sendsBefore = f.sends.length;
  const repeated = await f.handlers.updateStatus(
    request({
      reportId: "rep_1",
      status: "assigned",
      assignedTeam: "sanitation",
      assignedWorkerId: "102346",
      assignedStaff: "Sita Rai",
    }),
    {},
  );
  assert.equal(repeated.status, 200);
  assert.equal((await repeated.json()).notification.state, "unchanged");
  assert.equal(f.commits.length, commitsBefore);
  assert.equal(f.sends.length, sendsBefore);
});
