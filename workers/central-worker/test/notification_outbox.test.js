import assert from "node:assert/strict";
import test from "node:test";

import { createReportStatusHandlers } from "../src/report_status.js";

const NOW = Date.UTC(2026, 11, 14, 10, 0, 0);
const PROJECT = "project";

function str(value) {
  return { stringValue: value };
}

function int(value) {
  return { integerValue: String(value) };
}

function ts(millis) {
  return { timestampValue: new Date(millis).toISOString() };
}

function encodeDevice(entry) {
  return {
    mapValue: {
      fields: {
        token: str(entry.token),
        state: str(entry.state || "pending"),
        attempts: int(entry.attempts || 0),
      },
    },
  };
}

function devicesMap(entries) {
  const fields = {};
  for (const [key, entry] of Object.entries(entries)) {
    fields[key] = encodeDevice(entry);
  }
  return { mapValue: { fields } };
}

/// One device per job, so a test can tell which job produced a send.
function singleDevice(token) {
  return devicesMap({ d1: { token } });
}

/// A pending job: `nextAttemptAt` only. No `leaseUntil` by design.
function jobFields(overrides = {}) {
  return {
    type: str("report_status"),
    reportId: str("rep_1"),
    status: str("under_review"),
    phase: str("assigned"),
    trackingCode: str("NS-4K2M9P"),
    ownerUid: str("citizen-1"),
    state: str("pending"),
    attempts: int(0),
    createdAt: ts(NOW - 60 * 1000),
    nextAttemptAt: ts(NOW - 1000),
    devices: devicesMap({
      d1: { token: "token-one" },
      d2: { token: "token-two" },
    }),
    ...overrides,
  };
}

/// Firestore-like fake: the range filter and the document-name ordering happen
/// in the query, not in the code under test. A missing field is excluded.
function fixture({ jobs = [], fcm = {}, leaseFails = false } = {}) {
  const commits = [];
  const sends = [];
  const queries = [];

  const all = jobs.map((job, index) => ({
    id: job.id || `job_${index + 1}`,
    name: `projects/${PROJECT}/databases/(default)/documents/notification_outbox/${job.id || `job_${index + 1}`}`,
    fields: job.rawFields || jobFields(job.fields || {}),
  }));

  const fetchImpl = async (url, init = {}) => {
    if (url.includes("documents:runQuery")) {
      const query = JSON.parse(init.body).structuredQuery;
      const fieldPath = query.where?.fieldFilter?.field?.fieldPath;
      const cutoff = Date.parse(query.where.fieldFilter.value.timestampValue);
      const limit = query.limit || 20;
      queries.push({ fieldPath, cutoff, limit });

      const rows = all
        .filter((job) => {
          const value = job.fields[fieldPath]?.timestampValue;
          if (!value) return false;
          return Date.parse(value) <= cutoff;
        })
        .sort((left, right) => left.name.localeCompare(right.name))
        .slice(0, limit)
        .map((job) => ({
          document: {
            name: job.name,
            updateTime: "2026-12-14T09:59:00.000Z",
            fields: job.fields,
          },
        }));
      return Response.json(rows);
    }
    if (url.includes("documents:commit")) {
      const body = JSON.parse(init.body);
      commits.push(body);
      if (leaseFails && body.writes.length === 1 && body.writes[0].currentDocument) {
        return Response.json(
          { error: { status: "FAILED_PRECONDITION" } },
          { status: 409 },
        );
      }
      return Response.json({
        writeResults: body.writes.map(() => ({
          updateTime: "2026-12-14T10:00:01.000Z",
        })),
      });
    }
    if (url.includes("messages:send")) {
      const body = JSON.parse(init.body);
      sends.push(body.message);
      const rule = fcm[body.message.token] || {};
      if (rule.status && rule.status !== 200) {
        return Response.json(
          { error: { status: rule.errorStatus || "UNAVAILABLE" } },
          { status: rule.status },
        );
      }
      return Response.json({ name: "projects/project/messages/1" });
    }
    return new Response("", { status: 404 });
  };

  const handlers = createReportStatusHandlers({
    projectId: () => PROJECT,
    accessToken: async () => "access-token",
    messagingAccessToken: async () => "fcm-access-token",
    fetch: fetchImpl,
    now: () => NOW,
    logger: { error() {} },
  });

  return { ...handlers, commits, sends, queries };
}

function claimWrite(commits) {
  return commits.find(
    (commit) => commit.writes.length === 1 && commit.writes[0].currentDocument,
  )?.writes[0];
}

function lastJobWrite(commits) {
  const write = commits.at(-1).writes[0];
  return { fields: write.update.fields, mask: write.updateMask.fieldPaths };
}

test("a due pending job is delivered and marked done", async () => {
  const f = fixture({ jobs: [{ state: "pending" }] });
  await f.retryPending({});

  assert.equal(f.sends.length, 2);
  const { fields, mask } = lastJobWrite(f.commits);
  assert.equal(fields.state.stringValue, "done");
  assert.equal(fields.attempts.integerValue, "1");
  assert.equal("nextAttemptAt" in fields, false);
  assert.equal("leaseUntil" in fields, false);
  assert.ok(mask.includes("nextAttemptAt"));
  assert.ok(mask.includes("leaseUntil"));
});

test("a pending job carries only nextAttemptAt; the claim swaps it for a lease", async () => {
  const f = fixture({ jobs: [{ state: "pending" }] });
  await f.retryPending({});

  const claim = claimWrite(f.commits);
  assert.equal(claim.update.fields.state.stringValue, "sending");
  assert.equal(
    claim.update.fields.leaseUntil.timestampValue,
    new Date(NOW + 120 * 1000).toISOString(),
  );
  assert.equal("nextAttemptAt" in claim.update.fields, false);
  assert.deepEqual(claim.updateMask.fieldPaths, [
    "state",
    "leaseUntil",
    "nextAttemptAt",
  ]);
});

test("a retry swaps the lease back for a new nextAttemptAt and deletes the lease", async () => {
  const f = fixture({
    jobs: [{ state: "pending" }],
    fcm: { "token-two": { status: 500 } },
  });
  await f.retryPending({});

  const { fields, mask } = lastJobWrite(f.commits);
  assert.equal(fields.state.stringValue, "pending");
  assert.equal(
    fields.nextAttemptAt.timestampValue,
    new Date(NOW + 5 * 60 * 1000).toISOString(),
  );
  assert.equal("leaseUntil" in fields, false);
  assert.ok(mask.includes("leaseUntil"));
  assert.ok(mask.includes("nextAttemptAt"));
});

test("the sweep asks Firestore for due work instead of filtering a page", async () => {
  const f = fixture({ jobs: [{ state: "pending" }] });
  await f.retryPending({});
  assert.equal(f.queries.length, 2);
  for (const query of f.queries) {
    assert.equal(query.cutoff, NOW);
    assert.equal(query.limit <= 3, true);
  }
  assert.deepEqual(
    f.queries.map((query) => query.fieldPath).sort(),
    ["leaseUntil", "nextAttemptAt"],
  );
});

test("45 jobs that are not due cannot hide the one that is", async () => {
  const later = Array.from({ length: 45 }, (_, index) => ({
    id: `later_${index}`,
    state: "pending",
    fields: { nextAttemptAt: ts(NOW + 60 * 1000) },
  }));
  const due = { id: "due_job", state: "pending" };
  const f = fixture({ jobs: [...later, due] });

  await f.retryPending({});
  assert.equal(f.sends.length, 2);
  assert.equal(lastJobWrite(f.commits).fields.state.stringValue, "done");
});

test("three live-lease sending jobs cannot hide a due pending job", async () => {
  const sending = ["a1", "a2", "a3"].map((id) => ({
    id,
    state: "sending",
    fields: {
      state: str("sending"),
      leaseUntil: ts(NOW + 60 * 1000),
      nextAttemptAt: null,
      devices: singleDevice(`${id}-token`),
    },
  }));
  const pending = {
    id: "z9",
    state: "pending",
    fields: { devices: singleDevice("due-token") },
  };
  const f = fixture({ jobs: [...sending, pending] });

  await f.retryPending({});
  assert.deepEqual(f.sends.map((message) => message.token), ["due-token"]);
});

test("three pending jobs cannot hide an expired sending job", async () => {
  const pending = ["a1", "a2", "a3"].map((id) => ({
    id,
    state: "pending",
    fields: {
      nextAttemptAt: ts(NOW + 60 * 1000),
      devices: singleDevice(`${id}-token`),
    },
  }));
  const expired = {
    id: "z9",
    state: "sending",
    fields: {
      state: str("sending"),
      leaseUntil: ts(NOW - 5000),
      nextAttemptAt: null,
      devices: singleDevice("sending-token"),
    },
  };
  const f = fixture({ jobs: [...pending, expired] });

  await f.retryPending({});
  assert.deepEqual(f.sends.map((message) => message.token), ["sending-token"]);
});

test("a job missing the timestamp its state needs is not processed", async () => {
  const f = fixture({
    jobs: [
      {
        id: "pending_without_time",
        state: "pending",
        fields: { nextAttemptAt: null },
      },
      {
        id: "sending_without_lease",
        state: "sending",
        fields: {
          state: str("sending"),
          nextAttemptAt: null,
          leaseUntil: null,
        },
      },
    ],
  });

  await f.retryPending({});
  assert.equal(f.sends.length, 0);
  assert.equal(f.commits.length, 0);
});

test("a job whose timestamp field is absent is skipped, like Firestore", async () => {
  const absentNext = jobFields();
  delete absentNext.nextAttemptAt;
  const absentLease = jobFields({ state: str("sending") });
  delete absentLease.nextAttemptAt;
  delete absentLease.leaseUntil;

  const f = fixture({
    jobs: [
      { id: "a_pending", state: "pending", rawFields: absentNext },
      { id: "b_sending", state: "sending", rawFields: absentLease },
    ],
  });

  await f.retryPending({});
  assert.equal(f.sends.length, 0);
  assert.equal(f.commits.length, 0);
});

test("a job with an unknown state is not processed", async () => {
  const f = fixture({
    jobs: [
      {
        id: "weird",
        state: "queued",
        fields: { state: str("queued") },
      },
    ],
  });
  await f.retryPending({});
  assert.equal(f.sends.length, 0);
  assert.equal(f.commits.length, 0);
});

test("a job that is not due yet is not sent", async () => {
  const f = fixture({
    jobs: [
      {
        state: "pending",
        fields: { nextAttemptAt: ts(NOW + 60 * 1000) },
      },
    ],
  });
  await f.retryPending({});
  assert.equal(f.sends.length, 0);
  assert.equal(f.commits.length, 0);
});

test("a job whose lease expired is resumed", async () => {
  const f = fixture({
    jobs: [
      {
        state: "sending",
        fields: {
          state: str("sending"),
          leaseUntil: ts(NOW - 5000),
          nextAttemptAt: null,
        },
      },
    ],
  });
  await f.retryPending({});
  assert.equal(f.sends.length, 2);
  assert.equal(lastJobWrite(f.commits).fields.state.stringValue, "done");
});

test("a live lease stops a second run from sending twice", async () => {
  const f = fixture({
    jobs: [
      {
        state: "sending",
        fields: {
          state: str("sending"),
          leaseUntil: ts(NOW + 60 * 1000),
          nextAttemptAt: null,
        },
      },
    ],
  });
  await f.retryPending({});
  assert.equal(f.sends.length, 0);
});

test("a lost lease claim sends nothing", async () => {
  const f = fixture({ jobs: [{ state: "pending" }], leaseFails: true });
  await f.retryPending({});
  assert.equal(f.sends.length, 0);
});

test("partial delivery keeps only the failed device pending", async () => {
  const f = fixture({
    jobs: [{ state: "pending" }],
    fcm: { "token-two": { status: 500 } },
  });
  await f.retryPending({});

  const { fields } = lastJobWrite(f.commits);
  assert.equal(fields.state.stringValue, "pending");
  const devices = fields.devices.mapValue.fields;
  assert.equal(devices.d1.mapValue.fields.state.stringValue, "sent");
  assert.equal(devices.d2.mapValue.fields.state.stringValue, "pending");
  assert.equal(devices.d2.mapValue.fields.attempts.integerValue, "1");
  assert.equal(f.sends.length, 2);
});

test("a device that fails five times is given up, so retries stop", async () => {
  const f = fixture({
    jobs: [
      {
        state: "pending",
        fields: {
          devices: devicesMap({
            d1: { token: "token-one", attempts: 4 },
            d2: { token: "token-two" },
          }),
        },
      },
    ],
    fcm: { "token-one": { status: 500 } },
  });
  await f.retryPending({});

  const { fields } = lastJobWrite(f.commits);
  const devices = fields.devices.mapValue.fields;
  assert.equal(devices.d1.mapValue.fields.state.stringValue, "invalid");
  assert.equal(devices.d2.mapValue.fields.state.stringValue, "sent");
  assert.equal(fields.state.stringValue, "done");
  assert.equal("nextAttemptAt" in fields, false);
  assert.equal("leaseUntil" in fields, false);
});

test("a dead token is deleted by its raw id, colons included", async () => {
  const token = "fcm:token:with:colons";
  const f = fixture({
    jobs: [
      {
        state: "pending",
        fields: {
          devices: devicesMap({
            d1: { token },
            d2: { token: "token-two" },
          }),
        },
      },
    ],
    fcm: { [token]: { status: 404, errorStatus: "UNREGISTERED" } },
  });
  await f.retryPending({});

  const deletes = f.commits.at(-1).writes.filter((write) => write.delete);
  assert.equal(deletes.length, 1);
  assert.equal(deletes[0].delete.endsWith(`/devices/${token}`), true);
  assert.equal(deletes[0].delete.includes("%3A"), false);
});

test("a job older than a day is marked failed and keeps neither timestamp", async () => {
  const f = fixture({
    jobs: [
      {
        state: "pending",
        fields: {
          createdAt: ts(NOW - 25 * 60 * 60 * 1000),
        },
      },
    ],
    fcm: {
      "token-one": { status: 500 },
      "token-two": { status: 500 },
    },
  });
  await f.retryPending({});

  const { fields, mask } = lastJobWrite(f.commits);
  assert.equal(fields.state.stringValue, "failed");
  assert.equal("nextAttemptAt" in fields, false);
  assert.equal("leaseUntil" in fields, false);
  assert.ok(mask.includes("nextAttemptAt"));
  assert.ok(mask.includes("leaseUntil"));
});

test("a job with every device settled is closed, not fetched forever", async () => {
  const f = fixture({
    jobs: [
      {
        state: "pending",
        fields: {
          devices: devicesMap({
            d1: { token: "token-one", state: "sent" },
            d2: { token: "token-two", state: "invalid" },
          }),
        },
      },
    ],
  });
  await f.retryPending({});

  assert.equal(f.sends.length, 0);
  assert.equal(f.commits.length, 1);
  const { fields, mask } = lastJobWrite(f.commits);
  assert.equal(fields.state.stringValue, "done");
  assert.equal("nextAttemptAt" in fields, false);
  assert.equal("leaseUntil" in fields, false);
  assert.deepEqual(mask, ["state", "nextAttemptAt", "leaseUntil"]);
});

test("the retry sweep does nothing when the service account is missing", async () => {
  const handlers = createReportStatusHandlers({
    projectId: () => "",
    accessToken: async () => null,
    messagingAccessToken: async () => null,
    fetch: async () => new Response("", { status: 500 }),
  });
  await handlers.retryPending({});
});

test("an unexpected failure in the sweep is swallowed", async () => {
  const handlers = createReportStatusHandlers({
    projectId: () => PROJECT,
    accessToken: async () => {
      throw new Error("bad-key");
    },
    messagingAccessToken: async () => null,
    fetch: async () => new Response("", { status: 500 }),
    logger: { error() {} },
  });
  await handlers.retryPending({});
});

// ── US-27 Phase 3: official comment jobs on the shared outbox ────────────────

function commentJobFields(overrides = {}) {
  return {
    type: str("report_comment"),
    reportId: str("rep_1"),
    commentId: str("comment_abc123"),
    trackingCode: str("NS-MGK31S"),
    excerpt: str("Our team checked the bin."),
    ownerUid: str("citizen-1"),
    state: str("pending"),
    attempts: int(0),
    createdAt: ts(NOW - 60 * 1000),
    nextAttemptAt: ts(NOW - 1000),
    devices: singleDevice("token-one"),
    ...overrides,
  };
}

test("a due official-comment job sends the comment copy and is marked done", async () => {
  const f = fixture({ jobs: [{ id: "report_comment_rep_1_c1", fields: commentJobFields() }] });
  await f.retryPending({});

  assert.equal(f.sends.length, 1);
  const message = f.sends[0];
  assert.equal(message.data.type, "report_comment");
  assert.equal(message.data.reportId, "rep_1");
  assert.equal(message.data.commentId, "comment_abc123");
  assert.equal(message.data.trackingCode, "NS-MGK31S");
  assert.equal(message.notification.title, "New official comment on report NS-MGK31S");
  assert.equal(message.notification.body, "Official comment: Our team checked the bin.");
  assert.equal("status" in message.data, false);

  const write = lastJobWrite(f.commits);
  assert.equal(write.fields.state.stringValue, "done");
  assert.equal(write.mask.includes("leaseUntil"), true);
});

test("a failed official-comment push stays pending with the next retry time", async () => {
  const f = fixture({
    jobs: [{ id: "report_comment_rep_1_c2", fields: commentJobFields() }],
    fcm: { "token-one": { status: 503 } },
  });
  await f.retryPending({});

  const write = lastJobWrite(f.commits);
  assert.equal(write.fields.state.stringValue, "pending");
  assert.equal("nextAttemptAt" in write.fields, true);
  assert.equal("leaseUntil" in write.fields, false);
  assert.equal(write.fields.attempts.integerValue, "1");
});

