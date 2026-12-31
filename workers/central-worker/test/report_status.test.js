import assert from "node:assert/strict";
import test from "node:test";

import { createReportStatusHandlers } from "../src/report_status.js";

const NOW = Date.UTC(2026, 11, 14, 10, 0, 0);
const PROJECT = "project";
const COMMITTED_AT = "2026-12-14T10:00:05.000Z";
const OFFICER = { localId: "officer-1", email: "officer@nagarsathi.com" };

function str(value) {
  return { stringValue: value };
}

function ts(millis) {
  return { timestampValue: new Date(millis).toISOString() };
}

function int(value) {
  return { integerValue: String(value) };
}

function reportFields(overrides = {}) {
  return {
    title: str("Overflowing bin"),
    status: str("reported"),
    ward: int(10),
    municipality: str("KMC"),
    reporterId: str("citizen-1"),
    createdAt: ts(Date.UTC(2026, 11, 1, 9, 0, 0)),
    ...overrides,
  };
}

function staffFields(overrides = {}) {
  return {
    role: str("staff"),
    active: { booleanValue: true },
    assignedWard: int(10),
    municipality: str("KMC"),
    ...overrides,
  };
}

function deviceDoc(token) {
  return {
    name: `projects/${PROJECT}/databases/(default)/documents/users/citizen-1/devices/${token}`,
    fields: { uid: str("citizen-1"), token: str(token) },
  };
}

function fixture({
  report = reportFields(),
  staff = staffFields(),
  admins = [],
  devices = ["token-one", "token-two"],
  legacyTokens = [],
  timeline = [],
  fcm = {},
  commitStatus = 200,
  callerEmail = OFFICER.email,
  outboxTime = null,
  accessTokenThrows = false,
  commentDoc = null,
} = {}) {
  const commits = [];
  const sends = [];
  const calls = [];
  let oauthRequests = 0;
  const fcmAttempts = new Map();

  const fetchImpl = async (url, init = {}) => {
    const method = init.method || "GET";
    calls.push(`${method} ${url}`);

    if (url.includes("accounts:lookup")) {
      return Response.json({
        users: [{ localId: OFFICER.localId, email: callerEmail }],
      });
    }
    if (url.includes("documents:commit")) {
      const body = JSON.parse(init.body);
      commits.push(body);
      if (commitStatus !== 200) {
        return Response.json(
          { error: { status: "FAILED_PRECONDITION" } },
          { status: commitStatus },
        );
      }
      // One result per write, like Firestore. The outbox may carry its own time.
      const writeResults = (body.writes || []).map((write) => ({
        updateTime:
          outboxTime &&
          String(write.update?.name || "").includes("/notification_outbox/")
            ? outboxTime
            : COMMITTED_AT,
      }));
      return Response.json({
        writeResults,
        commitTime: COMMITTED_AT,
      });
    }
    if (url.includes("messages:send")) {
      const body = JSON.parse(init.body);
      sends.push(body.message);
      const token = body.message.token;
      const attempt = fcmAttempts.get(token) || 0;
      fcmAttempts.set(token, attempt + 1);
      const configured = fcm[token];
      const rule = Array.isArray(configured)
        ? configured[Math.min(attempt, configured.length - 1)]
        : configured || {};
      if (rule.status && rule.status !== 200) {
        return Response.json(
          { error: { status: rule.errorStatus || "UNAVAILABLE" } },
          { status: rule.status },
        );
      }
      return Response.json({ name: "projects/project/messages/1" });
    }
    if (url.includes("documents:runQuery")) {
      return Response.json([]);
    }
    if (url.includes("/documents/config/admins")) {
      if (admins === null) return new Response("", { status: 404 });
      return Response.json({
        name: `projects/${PROJECT}/databases/(default)/documents/config/admins`,
        fields: {
          emails: { arrayValue: { values: admins.map((email) => str(email)) } },
        },
      });
    }
    if (url.includes("/documents/ward_officers/officer-1")) {
      if (!staff) return new Response("", { status: 404 });
      return Response.json({
        name: `projects/${PROJECT}/databases/(default)/documents/ward_officers/officer-1`,
        fields: staff,
        updateTime: "2026-12-14T09:00:00.000Z",
      });
    }
    if (url.includes("/documents/reports/rep_1/timeline")) {
      return Response.json({ documents: timeline });
    }
    if (url.includes("/documents/reports/rep_1/official_comments/")) {
      if (!commentDoc) return new Response("", { status: 404 });
      const id = url.split("/official_comments/")[1];
      return Response.json({
        name: `projects/${PROJECT}/databases/(default)/documents/reports/rep_1/official_comments/${id}`,
        fields: commentDoc,
        updateTime: "2026-12-14T09:45:00.000Z",
      });
    }
    if (url.includes("/documents/reports/missing")) {
      return new Response("", { status: 404 });
    }
    if (url.includes("/documents/reports/rep_1")) {
      return Response.json({
        name: `projects/${PROJECT}/databases/(default)/documents/reports/rep_1`,
        fields: report,
        updateTime: "2026-12-14T09:30:00.000Z",
      });
    }
    if (url.includes("/users/citizen-1/devices")) {
      return Response.json({ documents: devices.map(deviceDoc) });
    }
    if (url.endsWith("/documents/users/citizen-1")) {
      return Response.json({
        name: `projects/${PROJECT}/databases/(default)/documents/users/citizen-1`,
        fields: {
          uid: str("citizen-1"),
          fcmTokens: { arrayValue: { values: legacyTokens.map(str) } },
        },
        updateTime: "2026-12-14T09:00:00.000Z",
      });
    }
    return new Response("", { status: 404 });
  };

  const handlers = createReportStatusHandlers({
    projectId: () => PROJECT,
    accessToken: async () => {
      if (accessTokenThrows) throw new Error("bad-private-key");
      return "access-token";
    },
    messagingAccessToken: async () => {
      oauthRequests += 1;
      return `fcm-access-token-${oauthRequests}`;
    },
    superAdminEmails: new Set(["admin@nagarsathi.app"]),
    fetch: fetchImpl,
    now: () => NOW,
    logger: { error() {} },
  });

  return {
    ...handlers,
    commits,
    sends,
    calls,
    get oauthRequests() {
      return oauthRequests;
    },
  };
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

const approve = { reportId: "rep_1", status: "under_review" };

const COMMENT_ID = "comment_abc123";
const commentBody = {
  reportId: "rep_1",
  commentId: COMMENT_ID,
  text: "  Our team checked the bin and scheduled a pickup tomorrow morning.  ",
};

function commentRequest(body, { authorized = true, path = "/reports/comments" } = {}) {
  const headers = { "Content-Type": "application/json" };
  if (authorized) headers.Authorization = "Bearer id-token";
  return new Request(`https://worker.test${path}`, {
    method: "POST",
    headers,
    body: typeof body === "string" ? body : JSON.stringify(body),
  });
}

function commentWrite(commit, reportId = "rep_1") {
  return commit.writes.find((write) =>
    String(write.update?.name || "").includes(`/reports/${reportId}/official_comments/`),
  );
}

function atomicWrite(commit) {
  return commit.writes[0];
}

function timelineWrite(commit, phase) {
  return commit.writes.find((write) =>
    String(write.update?.name || "").endsWith(`/timeline/${phase}`),
  );
}

function outboxWrite(commit) {
  return commit.writes.find((write) =>
    String(write.update?.name || "").includes("/notification_outbox/"),
  );
}

test("an active ward officer without a manager flag can approve a report", async () => {
  const f = fixture();
  const response = await f.updateStatus(request(approve), {});
  assert.equal(response.status, 200);

  const payload = await response.json();
  assert.equal(payload.report.status, "under_review");
  assert.equal(payload.report.phase, "assigned");
  assert.match(payload.report.trackingCode, /^NS-[0-9A-Z]{6}$/);
  assert.equal(payload.notification.notified, 2);

  const first = f.commits[0];
  const reportWrite = atomicWrite(first);
  assert.equal(reportWrite.update.fields.status.stringValue, "under_review");
  assert.deepEqual(reportWrite.updateMask.fieldPaths, ["status"]);
  assert.deepEqual(reportWrite.updateTransforms, [
    { fieldPath: "updatedAt", setToServerValue: "REQUEST_TIME" },
  ]);
  assert.equal(reportWrite.currentDocument.updateTime, "2026-12-14T09:30:00.000Z");
  // report, assigned milestone, submitted baseline, owner job, owner history
  assert.equal(first.writes.length, 5);
});

test("the milestone, submitted baseline and outbox job go in the same commit", async () => {
  const f = fixture();
  await f.updateStatus(request(approve), {});
  const first = f.commits[0];

  const assigned = timelineWrite(first, "assigned");
  assert.equal(assigned.update.fields.phase.stringValue, "assigned");
  assert.equal(assigned.update.fields.officerDesignation.stringValue, "Ward Officer");
  assert.deepEqual(assigned.currentDocument, { exists: false });

  const submitted = timelineWrite(first, "submitted");
  assert.equal(
    submitted.update.fields.occurredAt.timestampValue,
    "2026-12-01T09:00:00.000Z",
  );
  assert.equal(submitted.update.fields.officerDesignation.stringValue, "Citizen");

  const job = outboxWrite(first);
  assert.match(
    job.update.name,
    /notification_outbox\/report_status_rep_1_under_review_mxn2ne80$/,
  );
  assert.equal(job.update.fields.status.stringValue, "under_review");
  assert.equal(job.update.fields.state.stringValue, "pending");
  assert.equal(job.update.fields.reportId.stringValue, "rep_1");
  assert.deepEqual(job.currentDocument, { exists: false });
  // A pending job carries only its retry time, never a lease.
  assert.equal(
    job.update.fields.nextAttemptAt.timestampValue,
    new Date(NOW).toISOString(),
  );
  assert.equal("leaseUntil" in job.update.fields, false);
});

test("an existing submitted milestone is never overwritten", async () => {
  const f = fixture({
    timeline: [
      {
        name: `projects/${PROJECT}/databases/(default)/documents/reports/rep_1/timeline/submitted`,
        fields: { phase: str("submitted"), occurredAt: ts(NOW) },
      },
    ],
  });
  await f.updateStatus(request(approve), {});
  // report, assigned milestone, owner job, owner history
  assert.equal(f.commits[0].writes.length, 4);
  assert.equal(timelineWrite(f.commits[0], "submitted"), undefined);
});

test("an officer from another ward is refused and nothing is written", async () => {
  const f = fixture({ staff: staffFields({ assignedWard: int(4) }) });
  const response = await f.updateStatus(request(approve), {});
  assert.equal(response.status, 403);
  assert.equal((await response.json()).error, "This report belongs to another ward.");
  assert.equal(f.commits.length, 0);
  assert.equal(f.sends.length, 0);
});

test("a municipality mismatch is refused", async () => {
  const f = fixture({ staff: staffFields({ municipality: str("LMC") }) });
  const response = await f.updateStatus(request(approve), {});
  assert.equal(response.status, 403);
  assert.equal(f.commits.length, 0);
});

test("a suspended officer is refused even with a valid token", async () => {
  const f = fixture({ staff: staffFields({ active: { booleanValue: false } }) });
  const response = await f.updateStatus(request(approve), {});
  assert.equal(response.status, 403);
  assert.equal((await response.json()).error, "This staff account is not active.");
  assert.equal(f.commits.length, 0);
});

test("a citizen account without a staff record is refused", async () => {
  const f = fixture({ staff: null });
  const response = await f.updateStatus(request(approve), {});
  assert.equal(response.status, 403);
  assert.equal(f.commits.length, 0);
});

test("a super admin may act on another ward, chosen by the stored config", async () => {
  const f = fixture({
    staff: null,
    admins: ["admin@nagarsathi.app"],
    callerEmail: "admin@nagarsathi.app",
  });
  const response = await f.updateStatus(request(approve), {});
  assert.equal(response.status, 200);
  assert.equal(f.commits.length >= 1, true);
});

test("an email that is not in config/admins is not a super admin", async () => {
  const f = fixture({
    staff: staffFields({ assignedWard: int(2) }),
    admins: ["someone-else@nagarsathi.app"],
  });
  const response = await f.updateStatus(request(approve), {});
  assert.equal(response.status, 403);
  assert.equal(f.commits.length, 0);
});

test("requests without a Firebase session are refused before any read", async () => {
  const f = fixture();
  const response = await f.updateStatus(request(approve, { authorized: false }), {});
  assert.equal(response.status, 401);
  assert.equal(f.calls.some((call) => call.includes("accounts:lookup")), false);
  assert.equal(f.commits.length, 0);
});

test("a cancelled report cannot change", async () => {
  const f = fixture({ report: reportFields({ status: str("cancelled") }) });
  const response = await f.updateStatus(
    request({
      reportId: "rep_1",
      status: "resolved",
      resolutionNote: "Pothole filled and road cleaned.",
      resolutionPhotos: ["https://example.com/proof.jpg"],
    }),
    {},
  );
  assert.equal(response.status, 409);
  assert.equal((await response.json()).code, "cancelled");
  assert.equal(f.commits.length, 0);
});

test("a skipped or backwards transition is refused", async () => {
  const cases = [
    ["reported", "in_progress"],
    ["reported", "assigned"],
    ["accepted", "under_review"],
    ["assigned", "under_review"],
  ];
  for (const [current, target] of cases) {
    const f = fixture({ report: reportFields({ status: str(current) }) });
    const response = await f.updateStatus(
      request({ reportId: "rep_1", status: target }),
      {},
    );
    assert.equal(response.status, 409, `${current}->${target}`);
    assert.equal((await response.json()).code, "invalid_transition");
    assert.equal(f.commits.length, 0);
  }
});

test("the same status twice is an idempotent request with no push", async () => {
  const f = fixture({ report: reportFields({ status: str("under_review") }) });
  const response = await f.updateStatus(request(approve), {});
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.notification.state, "unchanged");
  assert.equal(f.commits.length, 0);
  assert.equal(f.sends.length, 0);
});

test("an unknown or invalid target status is refused", async () => {
  for (const status of ["pending", "cancelled", "reported", "", "RESOLVED"]) {
    const f = fixture();
    const response = await f.updateStatus(request({ reportId: "rep_1", status }), {});
    assert.equal(response.status, 400);
    assert.equal(f.commits.length, 0);
  }
});

test("a missing report answers not found", async () => {
  const f = fixture();
  const response = await f.updateStatus(request({ reportId: "missing", status: "under_review" }), {});
  assert.equal(response.status, 404);
});

test("a concurrent change is a conflict, not an overwrite", async () => {
  const f = fixture({ commitStatus: 409 });
  const response = await f.updateStatus(request(approve), {});
  assert.equal(response.status, 409);
  assert.equal((await response.json()).code, "conflict");
  assert.equal(f.sends.length, 0);
});

test("a failed push keeps the job for the cron and still saves the status", async () => {
  const f = fixture({
    fcm: {
      "token-one": { status: 500 },
      "token-two": { status: 503 },
    },
  });
  const response = await f.updateStatus(request(approve), {});
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.report.status, "under_review");
  assert.equal(payload.notification.state, "pending");
  assert.equal(payload.notification.notified, 0);
  assert.equal(payload.notification.failed, 2);

  const finalWrite = f.commits.at(-1).writes[0];
  assert.equal(finalWrite.update.fields.state.stringValue, "pending");
  assert.equal(finalWrite.update.fields.attempts.integerValue, "1");
});

test("a dead token is deleted and the other device still gets the push", async () => {
  const f = fixture({
    fcm: { "token-one": { status: 404, errorStatus: "UNREGISTERED" } },
  });
  const response = await f.updateStatus(request(approve), {});
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.notification.notified, 1);

  const deletes = f.commits.at(-1).writes.filter((write) => write.delete);
  assert.equal(deletes.length, 1);
  assert.match(deletes[0].delete, /users\/citizen-1\/devices\/token-one$/);
});

test("legacy users.fcmTokens tokens receive a status push when device rows are absent", async () => {
  const f = fixture({ devices: [], legacyTokens: ["legacy-token"] });
  const response = await f.updateStatus(request(approve), {});
  assert.equal(response.status, 200);
  assert.equal(f.sends.length, 1);
  assert.equal(f.sends[0].token, "legacy-token");
  assert.equal(f.sends[0].data.status, "under_review");
});

test("a report with no registered devices still changes and finishes the job", async () => {
  const f = fixture({ devices: [] });
  const response = await f.updateStatus(request(approve), {});
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.notification.state, "done");
  assert.equal(payload.notification.notified, 0);
  const fields = outboxWrite(f.commits[0]).update.fields;
  assert.equal(fields.state.stringValue, "done");
  // A done job carries neither timestamp, so no range query picks it up.
  assert.equal("nextAttemptAt" in fields, false);
  assert.equal("leaseUntil" in fields, false);
});

test("the notification carries the tracking code and the report id, and no secret", async () => {
  const f = fixture();
  const response = await f.updateStatus(request(approve), {});
  const body = JSON.stringify(await response.json());

  assert.equal(f.sends.length, 2);
  const message = f.sends[0];
  assert.equal(message.data.type, "report_status");
  assert.equal(message.data.reportId, "rep_1");
  assert.equal(message.data.status, "under_review");
  assert.equal(message.data.phase, "assigned");
  assert.match(message.data.trackingCode, /^NS-/);
  assert.match(message.notification.title, /NS-/);
  assert.equal(message.notification.body, "Your report is now under review.");
  assert.equal(message.android.notification.channel_id, "app_updates");

  assert.equal(body.includes("token-one"), false);
  assert.equal(body.includes("fcm-access-token"), false);
  assert.equal(body.includes("access-token"), false);
});

test("a dead token that contains colons is deleted by its raw id", async () => {
  const token = "dGhpc0lzYTp0b2tlbjpBUEk5MWI";
  const f = fixture({ devices: [token], fcm: { [token]: { status: 404 } } });
  const response = await f.updateStatus(request(approve), {});
  assert.equal(response.status, 200);

  const deletes = f.commits.at(-1).writes.filter((write) => write.delete);
  assert.equal(deletes.length, 1);
  assert.equal(deletes[0].delete.endsWith(`/devices/${token}`), true);
  assert.equal(deletes[0].delete.includes("%3A"), false);
});

test("the immediate lease uses the outbox updateTime, not the report's", async () => {
  const outboxTime = "2026-12-14T10:00:09.000Z";
  const f = fixture({ outboxTime });
  await f.updateStatus(request(approve), {});

  const lease = f.commits.find(
    (commit) =>
      commit.writes.length === 1 && commit.writes[0].currentDocument?.updateTime,
  );
  assert.ok(lease, "the lease claim must exist");
  assert.equal(lease.writes[0].currentDocument.updateTime, outboxTime);
  assert.notEqual(lease.writes[0].currentDocument.updateTime, COMMITTED_AT);
  assert.equal(f.sends.length, 2);
});

test("a malformed JSON body answers JSON, not an HTML error", async () => {
  const f = fixture();
  const bad = new Request("https://worker.test/reports/status", {
    method: "POST",
    headers: { "Content-Type": "application/json", Authorization: "Bearer id-token" },
    body: "{not json",
  });
  const response = await f.updateStatus(bad, {});
  assert.equal(response.status, 400);
  assert.match(response.headers.get("Content-Type") || "", /application\/json/);
  assert.match((await response.json()).error, /could not be read/i);
});

test("a non-object JSON body is refused without writing", async () => {
  for (const body of ["[]", "\"text\"", "null", "5"]) {
    const f = fixture();
    const response = await f.updateStatus(
      new Request("https://worker.test/reports/status", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: "Bearer id-token",
        },
        body,
      }),
      {},
    );
    assert.equal(response.status, 400);
    assert.equal(f.commits.length, 0);
  }
});

test("an unexpected access-token failure answers JSON 500", async () => {
  const f = fixture({ accessTokenThrows: true });
  const response = await f.updateStatus(request(approve), {});
  assert.equal(response.status, 500);
  assert.match(response.headers.get("Content-Type") || "", /application\/json/);
  assert.deepEqual(await response.json(), {
    error: "Something went wrong. Try again.",
    code: "server_error",
  });
});

test("a municipality full name and its code are treated as the same place", async () => {
  const f = fixture({
    report: reportFields({ municipality: str("Kathmandu Metropolitan City") }),
    staff: staffFields({ municipality: str("KMC") }),
  });
  const response = await f.updateStatus(request(approve), {});
  assert.equal(response.status, 200);

  const wrong = fixture({
    report: reportFields({ municipality: str("Kathmandu Metropolitan City") }),
    staff: staffFields({ municipality: str("LMC") }),
  });
  const refused = await wrong.updateStatus(request(approve), {});
  assert.equal(refused.status, 403);
});

test("a staff record with role admin is refused on purpose", async () => {
  const f = fixture({ staff: staffFields({ role: str("admin") }) });
  const response = await f.updateStatus(request(approve), {});
  assert.equal(response.status, 403);
  assert.equal((await response.json()).error, "Your account cannot change reports.");
  assert.equal(f.commits.length, 0);
});

test("the tracking code matches the Dart ReportTrackingCode helper", async () => {
  const f = fixture();
  // Same fixed values are asserted by test/tracking_code_test.dart.
  assert.equal(f.trackingCodeFor("rep_1"), "NS-MGK31S");
  assert.equal(f.trackingCodeFor("report-42"), "NS-0T3BK9");
  assert.notEqual(f.trackingCodeFor("rep_1"), f.trackingCodeFor("rep_2"));
});

test("a 401 from FCM refreshes the OAuth token once and retries", async () => {
  const f = fixture({
    fcm: { "token-one": [{ status: 401, errorStatus: "UNAUTHENTICATED" }, { status: 200 }] },
  });
  const response = await f.updateStatus(request(approve), {});
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.notification.notified, 2);
  assert.equal(
    f.sends.filter((message) => message.token === "token-one").length,
    2,
  );
  assert.equal(f.oauthRequests >= 2, true);
});

test("a repeated 401 is retried only once, then left for the cron", async () => {
  const f = fixture({
    fcm: { "token-one": { status: 401, errorStatus: "UNAUTHENTICATED" } },
  });
  const response = await f.updateStatus(request(approve), {});
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.notification.state, "pending");
  assert.equal(
    f.sends.filter((message) => message.token === "token-one").length,
    2,
  );
  assert.equal(f.sends.length, 3);
});

test("resolving writes the resolved milestone", async () => {
  const f = fixture({ report: reportFields({ status: str("assigned") }) });
  const response = await f.updateStatus(
    request({
      reportId: "rep_1",
      status: "resolved",
      resolutionNote: "Pothole filled and road cleaned.",
      resolutionPhotos: ["https://example.com/proof.jpg"],
    }),
    {},
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.report.phase, "resolved");
  assert.equal(
    timelineWrite(f.commits[0], "resolved").update.fields.phase.stringValue,
    "resolved",
  );
});

test("resolving a re-opened report writes a second resolved milestone", async () => {
  const f = fixture({
    report: reportFields({
      status: str("disputed"),
      reopenCount: int(1),
      firstResolvedAt: ts(Date.UTC(2026, 11, 2, 9, 0, 0)),
    }),
  });
  const response = await f.updateStatus(
    request({
      reportId: "rep_1",
      status: "resolved",
      resolutionNote: "Pothole filled and road cleaned.",
      resolutionPhotos: ["https://example.com/proof.jpg"],
    }),
    {},
  );
  assert.equal(response.status, 200);
  const second = timelineWrite(f.commits[0], "resolved_reopened");
  assert.ok(second);
  assert.equal(second.update.fields.phase.stringValue, "resolved");
  assert.equal(second.update.fields.cycle.integerValue, "2");
  assert.equal(timelineWrite(f.commits[0], "resolved"), undefined);
  const reportWrite = atomicWrite(f.commits[0]);
  assert.equal(reportWrite.updateMask.fieldPaths.includes("firstResolvedAt"), false);
});

// ── US-27 Phase 3: official staff comments ────────────────────────────────

test("an active ward officer adds an official comment and one job is queued", async () => {
  const f = fixture();
  const response = await f.addComment(commentRequest(commentBody), {});
  assert.equal(response.status, 200);

  const payload = await response.json();
  assert.equal(payload.comment.id, COMMENT_ID);
  assert.equal(payload.comment.reportId, "rep_1");
  assert.equal(payload.notification.state, "done");
  assert.equal(payload.notification.notified, 2);

  const first = f.commits[0];
  // comment, owner job, owner history
  assert.equal(first.writes.length, 3);
  const stored = commentWrite(first);
  assert.match(
    stored.update.name,
    /reports\/rep_1\/official_comments\/comment_abc123$/,
  );
  assert.equal(stored.update.fields.reportId.stringValue, "rep_1");
  assert.equal(stored.update.fields.authorUid.stringValue, "officer-1");
  assert.equal(stored.update.fields.authorName.stringValue, "Ward Officer");
  assert.equal(
    stored.update.fields.text.stringValue,
    "Our team checked the bin and scheduled a pickup tomorrow morning.",
  );
  assert.equal(
    stored.update.fields.createdAt.timestampValue,
    new Date(NOW).toISOString(),
  );
  assert.deepEqual(stored.currentDocument, { exists: false });

  const job = outboxWrite(first);
  assert.match(
    job.update.name,
    /notification_outbox\/report_comment_rep_1_comment_abc123$/,
  );
  assert.equal(job.update.fields.type.stringValue, "report_comment");
  assert.equal(job.update.fields.reportId.stringValue, "rep_1");
  assert.equal(job.update.fields.commentId.stringValue, COMMENT_ID);
  assert.equal(job.update.fields.ownerUid.stringValue, "citizen-1");
  assert.equal(job.update.fields.state.stringValue, "pending");
  assert.equal(
    job.update.fields.excerpt.stringValue,
    "Our team checked the bin and scheduled a pickup tomorrow morning.",
  );
  assert.deepEqual(job.currentDocument, { exists: false });
});

test("the comment push carries the tracking code and a short safe excerpt", async () => {
  const f = fixture();
  const longText = `Line one\n\n${"and more detail ".repeat(20)}`;
  const response = await f.addComment(
    commentRequest({ ...commentBody, text: longText }),
    {},
  );
  assert.equal(response.status, 200);

  const message = f.sends[0];
  assert.equal(message.data.type, "report_comment");
  assert.equal(message.data.reportId, "rep_1");
  assert.equal(message.data.commentId, COMMENT_ID);
  assert.equal(message.data.trackingCode, "NS-MGK31S");
  assert.equal("status" in message.data, false);
  assert.equal("phase" in message.data, false);
  assert.match(message.notification.title, /New official comment on report NS-MGK31S/);
  assert.match(message.notification.body, /^Official comment: Line one and more detail/);
  assert.equal(message.notification.body.includes("\n"), false);
  assert.equal(message.notification.body.length <= "Official comment: ".length + 120, true);
  assert.equal(message.notification.body.endsWith("…"), true);
  assert.equal(message.android.notification.channel_id, "app_updates");

  // The stored comment keeps the full text; only the push is shortened.
  const stored = commentWrite(f.commits[0]);
  assert.equal(stored.update.fields.text.stringValue.length, longText.trim().length);
});

test("the comment response never leaks the device token or access token", async () => {
  const f = fixture();
  const response = await f.addComment(commentRequest(commentBody), {});
  const body = JSON.stringify(await response.json());
  assert.equal(body.includes("token-one"), false);
  assert.equal(body.includes("fcm-access-token"), false);
  assert.equal(body.includes("access-token\""), false);
});

test("a missing Firebase session is refused before any read", async () => {
  const f = fixture();
  const response = await f.addComment(
    commentRequest(commentBody, { authorized: false }),
    {},
  );
  assert.equal(response.status, 401);
  assert.equal(f.calls.some((call) => call.includes("accounts:lookup")), false);
  assert.equal(f.commits.length, 0);
});

test("a body-supplied uid, role and ward are ignored", async () => {
  const f = fixture({ staff: staffFields({ assignedWard: int(4) }) });
  const response = await f.addComment(
    commentRequest({
      ...commentBody,
      uid: "officer-1",
      role: "staff",
      active: true,
      ward: 10,
      authorUid: "someone-else",
      staff: { role: "staff", active: true, assignedWard: 10 },
    }),
    {},
  );
  assert.equal(response.status, 403);
  assert.equal((await response.json()).error, "This report belongs to another ward.");
  assert.equal(f.commits.length, 0);
});

test("staff from another ward, inactive staff and citizens are refused", async () => {
  const cases = [
    staffFields({ assignedWard: int(4) }),
    staffFields({ active: { booleanValue: false } }),
    staffFields({ municipality: str("LMC") }),
    staffFields({ role: str("admin") }),
    null,
  ];
  for (const staff of cases) {
    const f = fixture({ staff });
    const response = await f.addComment(commentRequest(commentBody), {});
    assert.equal(response.status, 403);
    assert.equal(f.commits.length, 0);
    assert.equal(f.sends.length, 0);
  }
});

test("a super admin listed in config/admins may comment on another ward", async () => {
  const f = fixture({
    staff: null,
    admins: ["admin@nagarsathi.app"],
    callerEmail: "admin@nagarsathi.app",
  });
  const response = await f.addComment(commentRequest(commentBody), {});
  assert.equal(response.status, 200);
  const stored = commentWrite(f.commits[0]);
  assert.equal(stored.update.fields.authorUid.stringValue, "officer-1");
  assert.equal(stored.update.fields.authorName.stringValue, "admin@nagarsathi.app");
});

test("an email outside config/admins is not a super admin", async () => {
  const f = fixture({
    staff: staffFields({ assignedWard: int(2) }),
    admins: ["someone-else@nagarsathi.app"],
  });
  const response = await f.addComment(commentRequest(commentBody), {});
  assert.equal(response.status, 403);
  assert.equal(f.commits.length, 0);
});

test("invalid comment input is refused with no write and no push", async () => {
  const bad = [
    { reportId: "", commentId: COMMENT_ID, text: "Hi" },
    { reportId: "x", commentId: COMMENT_ID, text: "Hi" },
    { reportId: "rep_1", commentId: "short", text: "Hi" },
    { reportId: "rep_1", commentId: "bad id with spaces", text: "Hi" },
    { reportId: "rep_1", commentId: COMMENT_ID, text: "" },
    { reportId: "rep_1", commentId: COMMENT_ID, text: "   \n  " },
    { reportId: "rep_1", commentId: COMMENT_ID, text: 42 },
    { reportId: "rep_1", commentId: COMMENT_ID },
    { reportId: "rep_1", commentId: COMMENT_ID, text: "x".repeat(1001) },
  ];
  for (const body of bad) {
    const f = fixture();
    const response = await f.addComment(commentRequest(body), {});
    assert.equal(response.status, 400);
    assert.equal(f.commits.length, 0);
    assert.equal(f.sends.length, 0);
  }
});

test("a comment of exactly 1000 characters is accepted", async () => {
  const f = fixture();
  const response = await f.addComment(
    commentRequest({ ...commentBody, text: "a".repeat(1000) }),
    {},
  );
  assert.equal(response.status, 200);
});

test("a malformed or non-object body answers JSON 400", async () => {
  for (const body of ["{not json", "[]", "\"text\"", "null", "5"]) {
    const f = fixture();
    const response = await f.addComment(commentRequest(body), {});
    assert.equal(response.status, 400);
    assert.match(response.headers.get("Content-Type") || "", /application\/json/);
    assert.equal(f.commits.length, 0);
  }
});

test("a missing report answers not found and a withdrawn report is refused", async () => {
  const missing = fixture();
  const notFound = await missing.addComment(
    commentRequest({ ...commentBody, reportId: "missing" }),
    {},
  );
  assert.equal(notFound.status, 404);
  assert.equal(missing.commits.length, 0);

  const cancelled = fixture({
    report: reportFields({ status: str("cancelled") }),
  });
  const refused = await cancelled.addComment(commentRequest(commentBody), {});
  assert.equal(refused.status, 409);
  assert.equal((await refused.json()).code, "cancelled");
  assert.equal(cancelled.commits.length, 0);
});

test("the same comment request twice returns the first comment and sends nothing new", async () => {
  const f = fixture({
    commentDoc: {
      reportId: str("rep_1"),
      authorUid: str("officer-1"),
      authorName: str("Ward Officer"),
      text: str(
        "Our team checked the bin and scheduled a pickup tomorrow morning.",
      ),
      createdAt: ts(NOW - 60 * 1000),
    },
  });
  const response = await f.addComment(commentRequest(commentBody), {});
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.comment.id, COMMENT_ID);
  assert.equal(payload.notification.state, "unchanged");
  assert.equal(f.commits.length, 0);
  assert.equal(f.sends.length, 0);
});

test("a reused comment id with different text or author is a conflict", async () => {
  const storedText =
    "Our team checked the bin and scheduled a pickup tomorrow morning.";
  const differentText = fixture({
    commentDoc: {
      reportId: str("rep_1"),
      authorUid: str("officer-1"),
      text: str("An older, different comment."),
      createdAt: ts(NOW - 60 * 1000),
    },
  });
  const textConflict = await differentText.addComment(commentRequest(commentBody), {});
  assert.equal(textConflict.status, 409);
  assert.equal(differentText.commits.length, 0);

  const otherAuthor = fixture({
    commentDoc: {
      reportId: str("rep_1"),
      authorUid: str("officer-2"),
      text: str(storedText),
      createdAt: ts(NOW - 60 * 1000),
    },
  });
  const authorConflict = await otherAuthor.addComment(commentRequest(commentBody), {});
  assert.equal(authorConflict.status, 409);
  assert.equal(otherAuthor.commits.length, 0);
});

test("a concurrent commit conflict answers 409 and sends nothing", async () => {
  const f = fixture({ commitStatus: 409 });
  const response = await f.addComment(commentRequest(commentBody), {});
  assert.equal(response.status, 409);
  assert.equal((await response.json()).code, "conflict");
  assert.equal(f.sends.length, 0);
});

test("a failed comment push keeps the job pending for the cron", async () => {
  const f = fixture({
    fcm: {
      "token-one": { status: 500 },
      "token-two": { status: 503 },
    },
  });
  const response = await f.addComment(commentRequest(commentBody), {});
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.notification.state, "pending");
  assert.equal(payload.notification.notified, 0);
  assert.equal(payload.notification.failed, 2);

  const finalWrite = f.commits.at(-1).writes[0];
  assert.equal(finalWrite.update.fields.state.stringValue, "pending");
  assert.equal(finalWrite.update.fields.attempts.integerValue, "1");
  assert.equal("nextAttemptAt" in finalWrite.update.fields, true);
  assert.equal("leaseUntil" in finalWrite.update.fields, false);
});

test("a comment to a report with no devices is saved and closes the job", async () => {
  const f = fixture({ devices: [] });
  const response = await f.addComment(commentRequest(commentBody), {});
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.notification.state, "done");
  assert.equal(payload.notification.notified, 0);
  const fields = outboxWrite(f.commits[0]).update.fields;
  assert.equal(fields.state.stringValue, "done");
  assert.equal("nextAttemptAt" in fields, false);
  assert.equal("leaseUntil" in fields, false);
});

test("an unexpected failure in the comment handler answers JSON 500", async () => {
  const f = fixture({ accessTokenThrows: true });
  const response = await f.addComment(commentRequest(commentBody), {});
  assert.equal(response.status, 500);
  assert.match(response.headers.get("Content-Type") || "", /application\/json/);
  assert.deepEqual(await response.json(), {
    error: "Something went wrong. Try again.",
    code: "server_error",
  });
});
