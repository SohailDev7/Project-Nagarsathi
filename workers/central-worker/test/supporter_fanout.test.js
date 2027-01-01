import assert from "node:assert/strict";
import test from "node:test";

import { createReportStatusHandlers } from "../src/report_status.js";

// US-27 Phase 4: supporter/upvoter progress notifications.
//
// This fake keeps outbox documents in memory and applies commits with the same
// rules as Firestore (update masks, `exists: false` and `updateTime` checks),
// so the cron sweep, the lease, the fan-out cursor and the child-job
// idempotency are exercised the same way the real worker uses them.

const NOW = Date.UTC(2026, 11, 15, 10, 0, 0);
const PROJECT = "project";
const OFFICER = { localId: "officer-1", email: "officer@nagarsathi.com" };
const COMMENT_ID = "comment_abc123";
const OUTBOX_PREFIX = `projects/${PROJECT}/databases/(default)/documents/notification_outbox/`;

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
    title: str("Overflowing bin"),
    status: str("reported"),
    ward: int(10),
    municipality: str("KMC"),
    reporterId: str("citizen-1"),
    createdAt: ts(Date.UTC(2026, 11, 1, 9, 0, 0)),
    ...overrides,
  };
}

function likedBy(uids) {
  return { arrayValue: { values: uids.map((uid) => str(uid)) } };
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

function fixture({
  report = reportFields(),
  staff = staffFields(),
  admins = [],
  ownerDevices = ["token-one"],
  users = {},
  fcm = {},
  failChildCommitOnce = false,
} = {}) {
  const state = {
    now: NOW,
    calls: [],
    commits: [],
    sends: [],
    deltas: [],
    failReportReads: false,
    failSnapshotReads: false,
    failChildCommitOnce,
  };

  // Outbox documents live here: full document name -> { fields, updateTime }.
  const docs = new Map();
  let updateClock = NOW;

  function nextUpdateTime() {
    updateClock += 1000;
    return new Date(updateClock).toISOString();
  }

  const attempts = new Map();

  function deviceList(uid, tokens) {
    return {
      documents: tokens.map((token) => ({
        name: `projects/${PROJECT}/databases/(default)/documents/users/${uid}/devices/${token}`,
        fields: { uid: str(uid), token: str(token), deviceId: str(`dev-${uid}`) },
      })),
    };
  }

  function tokensFor(uid) {
    if (uid === "citizen-1") return ownerDevices;
    const config = users[uid];
    return Array.isArray(config?.devices) ? config.devices : [];
  }

  async function fetchImpl(url, init = {}) {
    const method = init.method || "GET";
    state.calls.push(`${method} ${url}`);

    if (url.includes("accounts:lookup")) {
      return Response.json({
        users: [{ localId: OFFICER.localId, email: OFFICER.email }],
      });
    }

    if (url.includes("documents:runQuery")) {
      const query = JSON.parse(init.body).structuredQuery;
      const fieldPath = query.where?.fieldFilter?.field?.fieldPath;
      const cutoff = Date.parse(query.where.fieldFilter.value.timestampValue);
      const limit = query.limit || 20;
      const rows = [...docs.values()]
        .filter((doc) => doc.name.includes("/notification_outbox/"))
        .filter((doc) => {
          const value = doc.fields[fieldPath]?.timestampValue;
          if (!value) return false;
          return Date.parse(value) <= cutoff;
        })
        .sort((left, right) => left.name.localeCompare(right.name))
        .slice(0, limit)
        .map((doc) => ({
          document: {
            name: doc.name,
            updateTime: doc.updateTime,
            fields: doc.fields,
          },
        }));
      return Response.json(rows);
    }

    if (url.includes("documents:commit")) {
      const body = JSON.parse(init.body);
      state.commits.push(body);
      if (
        state.failChildCommitOnce &&
        body.writes.some(
          (write) =>
            String(write.update?.name || "").includes("_fanout_s_") &&
            write.currentDocument?.exists === false,
        )
      ) {
        state.failChildCommitOnce = false;
        return Response.json(
          { error: { status: "ALREADY_EXISTS" } },
          { status: 409 },
        );
      }
      // Check every precondition before applying any write (atomic commit).
      // Only outbox documents live in this fake; other documents are not
      // tracked, so their guards always pass.
      for (const write of body.writes) {
        if (!write.update) continue;
        const inOutbox = String(write.update.name || "").includes("/notification_outbox/");
        if (!inOutbox) continue;
        const existing = docs.get(write.update.name);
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
      const results = body.writes.map((write) => {
        const updateTime = nextUpdateTime();
        if (write.delete) {
          const relative = write.delete.split("/documents/")[1];
          docs.delete(`projects/${PROJECT}/databases/(default)/documents/${relative}`);
          return { updateTime };
        }
        const existing = docs.get(write.update.name);
        const mask = write.updateMask?.fieldPaths;
        let fields = existing && mask ? { ...existing.fields } : {};
        if (mask) {
          for (const path of mask) delete fields[path];
        }
        for (const [key, value] of Object.entries(write.update.fields || {})) {
          fields[key] = value;
        }
        docs.set(write.update.name, {
          name: write.update.name,
          fields,
          updateTime,
        });
        return { updateTime };
      });
      return Response.json({
        writeResults: results,
        commitTime: results.at(-1)?.updateTime || nextUpdateTime(),
      });
    }

    if (url.includes("messages:send")) {
      const body = JSON.parse(init.body);
      state.sends.push(body.message);
      const token = body.message.token;
      const attempt = attempts.get(token) || 0;
      attempts.set(token, attempt + 1);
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

    if (method === "GET") {
      const rest = String(url.split("/databases/(default)/documents/")[1] || "").split("?")[0];

      if (rest === "config/admins") {
        return Response.json({
          name: `projects/${PROJECT}/databases/(default)/documents/config/admins`,
          fields: {
            emails: { arrayValue: { values: admins.map((email) => str(email)) } },
          },
        });
      }
      if (rest === "ward_officers/officer-1") {
        if (!staff) return new Response("", { status: 404 });
        return Response.json({
          name: `projects/${PROJECT}/databases/(default)/documents/ward_officers/officer-1`,
          fields: staff,
          updateTime: "2026-12-14T09:00:00.000Z",
        });
      }
      if (rest === "reports/rep_1/timeline") {
        return Response.json({ documents: [] });
      }
      if (rest.startsWith("reports/rep_1/official_comments/")) {
        const name = `projects/${PROJECT}/databases/(default)/documents/${rest}`;
        const doc = docs.get(name);
        if (!doc) return new Response("", { status: 404 });
        return Response.json({
          name: doc.name,
          fields: doc.fields,
          updateTime: doc.updateTime,
        });
      }
      if (rest === "reports/missing") {
        return new Response("", { status: 404 });
      }
      if (rest === "reports/rep_1") {
        if (state.failReportReads) {
          return new Response("", { status: 500 });
        }
        return Response.json({
          name: `projects/${PROJECT}/databases/(default)/documents/reports/rep_1`,
          fields: report,
          updateTime: "2026-12-14T09:30:00.000Z",
        });
      }
      if (rest.startsWith("notification_outbox/")) {
        const name = `projects/${PROJECT}/databases/(default)/documents/${rest}`;
        const doc = docs.get(name);
        if (!doc) return new Response("", { status: 404 });
        return Response.json({
          name: doc.name,
          fields: doc.fields,
          updateTime: doc.updateTime,
        });
      }
      if (rest.startsWith("notification_snapshots/")) {
        if (state.failSnapshotReads) return new Response("", { status: 500 });
        const name = `projects/${PROJECT}/databases/(default)/documents/${rest}`;
        const doc = docs.get(name);
        if (!doc) return new Response("", { status: 404 });
        return Response.json({
          name: doc.name,
          fields: doc.fields,
          updateTime: doc.updateTime,
        });
      }
      const devicesMatch = /^users\/([^/]+)\/devices$/.exec(rest);
      if (devicesMatch) {
        return Response.json(deviceList(devicesMatch[1], tokensFor(devicesMatch[1])));
      }
      const userMatch = /^users\/([^/]+)$/.exec(rest);
      if (userMatch) {
        const uid = userMatch[1];
        const config = users[uid];
        if (!config || config.missing) return new Response("", { status: 404 });
        const fields = { uid: str(uid), name: str("Citizen") };
        if (config.channels !== undefined) {
          fields.notificationChannels = {
            arrayValue: { values: config.channels.map((entry) => str(entry)) },
          };
        }
        return Response.json({
          name: `projects/${PROJECT}/databases/(default)/documents/users/${uid}`,
          fields,
          updateTime: "2026-12-14T09:00:00.000Z",
        });
      }
    }

    return new Response("", { status: 404 });
  }

  const handlers = createReportStatusHandlers({
    projectId: () => PROJECT,
    accessToken: async () => "access-token",
    messagingAccessToken: async () => "fcm-access-token",
    superAdminEmails: new Set(["admin@nagarsathi.app"]),
    fetch: fetchImpl,
    now: () => state.now,
    logger: { error() {} },
  });

  function job(id) {
    return docs.get(`${OUTBOX_PREFIX}${id}`);
  }

  return {
    ...handlers,
    state,
    docs,
    get calls() {
      return state.calls;
    },
    get commits() {
      return state.commits;
    },
    get sends() {
      return state.sends;
    },
    job,
    jobFields(id) {
      return job(id)?.fields;
    },
    /// Any stored document, by its path below `documents/`.
    doc(relativePath) {
      return docs.get(
        `projects/${PROJECT}/databases/(default)/documents/${relativePath}`,
      );
    },
    docFields(relativePath) {
      return this.doc(relativePath)?.fields;
    },
    historyIds(uid) {
      const prefix = `/users/${uid}/notifications/`;
      return [...docs.keys()]
        .filter((name) => name.includes(prefix))
        .map((name) => name.split("/").pop())
        .sort();
    },
    outboxIds() {
      return [...docs.keys()]
        .filter((name) => name.includes("/notification_outbox/"))
        .map((name) => name.split("/").pop())
        .sort();
    },
    setNow(value) {
      state.now = value;
    },
    /// Runs one cron sweep and returns how many subrequests it used.
    async sweep() {
      const before = state.calls.length;
      await handlers.retryPending({});
      return state.calls.length - before;
    },
  };
}

function postRequest(path, body) {
  return new Request(`https://worker.test${path}`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: "Bearer id-token",
    },
    body: JSON.stringify(body),
  });
}

const approve = { reportId: "rep_1", status: "under_review" };
const commentBody = {
  reportId: "rep_1",
  commentId: COMMENT_ID,
  text: "Our team checked the bin and scheduled a pickup tomorrow morning.",
};

function sendsFor(f, token) {
  return f.sends.filter((message) => message.token === token);
}

test("downvoters never receive US-27 supporter notifications", async () => {
  const f = fixture({
    report: reportFields({
      likedBy: likedBy(["sup_a"]),
      downvotedBy: likedBy(["sup_b"]),
      downvoteCount: int(1),
    }),
    users: {
      sup_a: { devices: ["tok-a1"] },
      sup_b: { devices: ["tok-b1"] },
    },
  });

  const response = await f.updateStatus(postRequest("/reports/status", approve), {});
  assert.equal(response.status, 200);
  const fanout = f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout");
  assert.equal(fanout.totalSupporters.integerValue, "1");
  assert.equal(fanout.cursor.integerValue, "1");
  assert.deepEqual(f.outboxIds(), [
    "report_status_rep_1_under_review_mxn2ne80",
    "report_status_rep_1_under_review_mxn2ne80_fanout",
    "report_status_rep_1_under_review_mxn2ne80_fanout_s_0",
  ]);

  await f.sweep();
  assert.equal(sendsFor(f, "tok-a1").length, 1);
  assert.equal(sendsFor(f, "tok-b1").length, 0);
  assert.equal(f.historyIds("sup_a").length, 1);
  assert.deepEqual(f.historyIds("sup_b"), []);
});

test("a status change notifies every supporter once and the owner only once", async () => {
  const f = fixture({
    report: reportFields({
      likedBy: likedBy(["citizen-1", "sup_a", "sup_b"]),
    }),
    users: {
      sup_a: { devices: ["tok-a1"] },
      sup_b: { devices: ["tok-b1", "tok-b2"] },
    },
  });

  const response = await f.updateStatus(postRequest("/reports/status", approve), {});
  assert.equal(response.status, 200);

  // Owner job, fan-out job with a fixed id, and one pending child per supporter.
  assert.equal(f.jobFields("report_status_rep_1_under_review_mxn2ne80")?.state.stringValue, "done");
  const fanout = f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout");
  assert.equal(fanout.type.stringValue, "report_fanout");
  assert.equal(fanout.eventType.stringValue, "report_status_supporter");
  assert.equal(fanout.totalSupporters.integerValue, "2");
  assert.equal(fanout.cursor.integerValue, "2");
  assert.equal(fanout.state.stringValue, "done");
  assert.deepEqual(f.outboxIds(), [
    "report_status_rep_1_under_review_mxn2ne80",
    "report_status_rep_1_under_review_mxn2ne80_fanout",
    "report_status_rep_1_under_review_mxn2ne80_fanout_s_0",
    "report_status_rep_1_under_review_mxn2ne80_fanout_s_1",
  ]);
  assert.equal(
    f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout_s_0").ownerUid.stringValue,
    "sup_a",
  );
  assert.equal(
    f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout_s_0").type.stringValue,
    "report_status_supporter",
  );
  // Immediately after the request only the owner push went out.
  assert.deepEqual(f.sends.map((message) => message.token), ["token-one"]);
  assert.equal(f.sends[0].data.type, "report_status");
  assert.equal(f.sends[0].notification.body, "Your report is now under review.");

  const used = await f.sweep();
  assert.equal(used <= 50, true);

  // The owner's token never receives a second copy.
  assert.equal(sendsFor(f, "token-one").length, 1);
  assert.equal(sendsFor(f, "tok-a1").length, 1);
  assert.equal(sendsFor(f, "tok-b1").length, 1);
  assert.equal(sendsFor(f, "tok-b2").length, 1);

  for (const token of ["tok-a1", "tok-b1", "tok-b2"]) {
    const message = sendsFor(f, token)[0];
    assert.equal(message.data.type, "report_status_supporter");
    assert.equal(message.data.reportId, "rep_1");
    assert.equal(message.data.trackingCode, "NS-MGK31S");
    assert.deepEqual(Object.keys(message.data).sort(), [
      "phase",
      "reportId",
      "status",
      "trackingCode",
      "type",
    ]);
    assert.equal(message.notification.title, "Report NS-MGK31S update");
    assert.equal(
      message.notification.body,
      "A report you supported is now under review.",
    );
    assert.equal(message.android.notification.channel_id, "app_updates");
  }

  // No supporter uid or owner uid reaches a push payload.
  for (const message of f.sends) {
    const text = JSON.stringify(message);
    assert.equal(text.includes("sup_a"), false);
    assert.equal(text.includes("sup_b"), false);
    assert.equal(text.includes("citizen-1"), false);
    assert.equal(text.includes("fcm-access-token"), false);
  }

  // All child jobs are done and another sweep sends nothing.
  assert.equal(f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout_s_0").state.stringValue, "done");
  assert.equal(f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout_s_1").state.stringValue, "done");
  const sentBefore = f.sends.length;
  await f.sweep();
  assert.equal(f.sends.length, sentBefore);
});

test("the report owner who also upvoted gets no supporter copy", async () => {
  const f = fixture({
    report: reportFields({ likedBy: likedBy(["citizen-1", "sup_a", "sup_a"]) }),
    users: { sup_a: { devices: ["tok-a"] } },
  });

  await f.updateStatus(postRequest("/reports/status", approve), {});
  const fanout = f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout");
  // Duplicate entry collapsed and the owner is left out.
  assert.equal(fanout.totalSupporters.integerValue, "1");
  assert.deepEqual(f.outboxIds(), [
    "report_status_rep_1_under_review_mxn2ne80",
    "report_status_rep_1_under_review_mxn2ne80_fanout",
    "report_status_rep_1_under_review_mxn2ne80_fanout_s_0",
  ]);

  await f.sweep();
  assert.equal(sendsFor(f, "token-one").length, 1);
  assert.equal(sendsFor(f, "tok-a").length, 1);
  assert.equal(f.sends.length, 2);
});

test("a report with only the owner in likedBy creates no fan-out job", async () => {
  const f = fixture({
    report: reportFields({ likedBy: likedBy(["citizen-1"]) }),
  });
  await f.updateStatus(postRequest("/reports/status", approve), {});
  assert.deepEqual(f.outboxIds(), ["report_status_rep_1_under_review_mxn2ne80"]);
  assert.equal(f.commits.some((commit) =>
    commit.writes.some((write) => String(write.update?.name || "").includes("_fanout")),
  ), false);
});

test("a report with no supporters creates no fan-out job", async () => {
  const f = fixture();
  await f.updateStatus(postRequest("/reports/status", approve), {});
  assert.deepEqual(f.outboxIds(), ["report_status_rep_1_under_review_mxn2ne80"]);
});

test("a supporter with push disabled receives nothing; the default is push on", async () => {
  const f = fixture({
    report: reportFields({
      likedBy: likedBy(["citizen-1", "sup_off", "sup_on", "sup_default"]),
    }),
    users: {
      sup_off: { channels: ["email"], devices: ["tok-off"] },
      sup_on: { channels: ["push", "email"], devices: ["tok-on"] },
      sup_default: { devices: ["tok-default"] },
    },
  });

  await f.updateStatus(postRequest("/reports/status", approve), {});
  // sup_off is index 0 and skipped; the other two keep their own index ids.
  assert.deepEqual(f.outboxIds(), [
    "report_status_rep_1_under_review_mxn2ne80",
    "report_status_rep_1_under_review_mxn2ne80_fanout",
    "report_status_rep_1_under_review_mxn2ne80_fanout_s_1",
    "report_status_rep_1_under_review_mxn2ne80_fanout_s_2",
  ]);

  await f.sweep();
  assert.equal(sendsFor(f, "tok-off").length, 0);
  assert.equal(sendsFor(f, "tok-on").length, 1);
  assert.equal(sendsFor(f, "tok-default").length, 1);
});

test("an empty notificationChannels list keeps push on, like the app default", async () => {
  const f = fixture({
    report: reportFields({ likedBy: likedBy(["citizen-1", "sup_a"]) }),
    users: { sup_a: { channels: [], devices: ["tok-a"] } },
  });
  await f.updateStatus(postRequest("/reports/status", approve), {});
  await f.sweep();
  assert.equal(sendsFor(f, "tok-a").length, 1);
});

test("supporters with no devices or no profile are skipped without blocking others", async () => {
  const f = fixture({
    report: reportFields({
      likedBy: likedBy(["citizen-1", "sup_empty", "sup_missing", "sup_ok"]),
    }),
    users: {
      sup_empty: { devices: [] },
      sup_missing: { missing: true, devices: ["tok-missing"] },
      sup_ok: { devices: ["tok-ok"] },
    },
  });

  await f.updateStatus(postRequest("/reports/status", approve), {});
  assert.deepEqual(f.outboxIds(), [
    "report_status_rep_1_under_review_mxn2ne80",
    "report_status_rep_1_under_review_mxn2ne80_fanout",
    "report_status_rep_1_under_review_mxn2ne80_fanout_s_2",
  ]);

  await f.sweep();
  assert.equal(sendsFor(f, "tok-ok").length, 1);
  assert.equal(sendsFor(f, "tok-missing").length, 0);
  assert.equal(f.sends.length, 2);
});

test("a dead token for one supporter is removed and other supporters still get the push", async () => {
  const f = fixture({
    report: reportFields({ likedBy: likedBy(["citizen-1", "sup_a", "sup_b"]) }),
    users: {
      sup_a: { devices: ["tok-dead"] },
      sup_b: { devices: ["tok-b"] },
    },
    fcm: { "tok-dead": { status: 404, errorStatus: "UNREGISTERED" } },
  });

  await f.updateStatus(postRequest("/reports/status", approve), {});
  await f.sweep();
  // The dead one may be in the second sweep if the two child jobs do not both
  // fit; run once more to make sure both are attempted.
  await f.sweep();

  assert.equal(sendsFor(f, "tok-b").length, 1);
  const deadJob = f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout_s_0");
  assert.equal(deadJob.state.stringValue, "done");
  const deleted = f.commits
    .flatMap((commit) => commit.writes)
    .filter((write) => write.delete);
  assert.equal(
    deleted.some((write) => write.delete.endsWith("/users/sup_a/devices/tok-dead")),
    true,
  );
  assert.equal(
    deleted.some((write) => write.delete.endsWith("/users/sup_b/devices/tok-b")),
    false,
  );
});

test("repeating the same status request queues no second fan-out and sends nothing", async () => {
  const f = fixture({
    report: reportFields({
      status: str("under_review"),
      likedBy: likedBy(["citizen-1", "sup_a"]),
    }),
    users: { sup_a: { devices: ["tok-a"] } },
  });

  const response = await f.updateStatus(postRequest("/reports/status", approve), {});
  assert.equal(response.status, 200);
  assert.equal((await response.json()).notification.state, "unchanged");
  assert.equal(f.outboxIds().length, 0);
  assert.equal(f.sends.length, 0);
});

test("a comment is not duplicated and its second request queues no second fan-out", async () => {
  const f = fixture({
    report: reportFields({ likedBy: likedBy(["citizen-1", "sup_a"]) }),
    users: { sup_a: { devices: ["tok-a"] } },
  });

  const first = await f.addComment(postRequest("/reports/comments", commentBody), {});
  assert.equal(first.status, 200);
  assert.equal(
    f.jobFields(`report_comment_rep_1_${COMMENT_ID}_fanout`).type.stringValue,
    "report_fanout",
  );
  const fanoutIdsAfterFirst = f.outboxIds();
  const sendsAfterFirst = f.sends.length;

  // A retried request for the same comment is answered by the saved comment.
  const second = await f.addComment(postRequest("/reports/comments", commentBody), {});
  assert.equal(second.status, 200);
  assert.equal((await second.json()).notification.state, "unchanged");
  assert.deepEqual(f.outboxIds(), fanoutIdsAfterFirst);
  assert.equal(f.sends.length, sendsAfterFirst);
  assert.equal(f.sends.filter((message) => message.token === "token-one").length, 1);
});

test("a retried batch neither duplicates a child job nor loses a supporter", async () => {
  // The first attempt to write the child jobs hits a conflict, like a retry
  // after a lost response. The worker checks what exists and commits the rest.
  const f = fixture({
    report: reportFields({ likedBy: likedBy(["citizen-1", "sup_a", "sup_b"]) }),
    users: {
      sup_a: { devices: ["tok-a"] },
      sup_b: { devices: ["tok-b"] },
    },
    failChildCommitOnce: true,
  });

  const response = await f.updateStatus(postRequest("/reports/status", approve), {});
  assert.equal(response.status, 200);
  const fanout = f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout");
  assert.equal(fanout.state.stringValue, "done");
  assert.equal(fanout.cursor.integerValue, "2");
  assert.deepEqual(f.outboxIds(), [
    "report_status_rep_1_under_review_mxn2ne80",
    "report_status_rep_1_under_review_mxn2ne80_fanout",
    "report_status_rep_1_under_review_mxn2ne80_fanout_s_0",
    "report_status_rep_1_under_review_mxn2ne80_fanout_s_1",
  ]);
  // Exactly one child per supporter index, even after the conflicting commit.
  const childNames = new Set(
    f.commits
      .flatMap((commit) => commit.writes)
      .filter((write) => String(write.update?.name || "").includes("_fanout_s_"))
      .map((write) => write.update.name),
  );
  assert.equal(childNames.size, 2);
});

test("a fan-out whose snapshot read fails stays pending and finishes on a later sweep", async () => {
  const supporters = Array.from({ length: 8 }, (_, index) => `sup_${index}`);
  const users = {};
  for (const uid of supporters) users[uid] = { devices: [`tok-${uid}`] };
  const f = fixture({
    report: reportFields({ likedBy: likedBy(["citizen-1", ...supporters]) }),
    users,
  });

  await f.updateStatus(postRequest("/reports/status", approve), {});
  let fanout = f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout");
  assert.equal(fanout.cursor.integerValue, "6");
  assert.equal(fanout.state.stringValue, "pending");

  f.state.failSnapshotReads = true;
  await f.sweep();
  fanout = f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout");
  assert.equal(fanout.state.stringValue, "pending");
  assert.equal(fanout.cursor.integerValue, "6");
  // The first batch was attempt 1; the failed read is attempt 2, so the retry
  // delay waits 900 seconds (the existing retry ladder).
  assert.equal(fanout.attempts.integerValue, "2");
  assert.equal(
    fanout.nextAttemptAt.timestampValue,
    new Date(NOW + 900 * 1000).toISOString(),
  );

  f.state.failSnapshotReads = false;
  f.setNow(NOW + 901 * 1000);
  await f.sweep();
  fanout = f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout");
  assert.equal(fanout.state.stringValue, "done");
  assert.equal(fanout.cursor.integerValue, "8");
});

test("large supporter lists page in bounded batches under the subrequest limit", async () => {
  const supporters = Array.from({ length: 14 }, (_, index) => `sup_${index}`);
  const users = {};
  for (const uid of supporters) users[uid] = { devices: [`tok-${uid}`] };
  const f = fixture({
    report: reportFields({ likedBy: likedBy(["citizen-1", ...supporters]) }),
    users,
  });

  const callsBefore = f.calls.length;
  const response = await f.updateStatus(postRequest("/reports/status", approve), {});
  assert.equal(response.status, 200);
  assert.equal(f.calls.length - callsBefore <= 50, true);

  // First batch only: 6 of 14 supporters, cursor advanced, job still pending.
  let fanout = f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout");
  assert.equal(fanout.cursor.integerValue, "6");
  assert.equal(fanout.totalSupporters.integerValue, "14");
  assert.equal(fanout.state.stringValue, "pending");
  assert.equal(f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout_s_5") !== undefined, true);
  assert.equal(f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout_s_6") === undefined, true);

  const cursors = ["6"];
  for (let round = 0; round < 12; round += 1) {
    const used = await f.sweep();
    assert.equal(used <= 50, true, `sweep ${round} used ${used} subrequests`);
    fanout = f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout");
    const cursor = fanout.cursor.integerValue;
    if (cursor !== cursors.at(-1)) cursors.push(cursor);
    if (fanout.state.stringValue === "done" && cursor === "14") {
      const allDone = supporters.every(
        (_, index) =>
          f.jobFields(`report_status_rep_1_under_review_mxn2ne80_fanout_s_${index}`)?.state
            .stringValue === "done",
      );
      if (allDone) break;
    }
  }

  assert.deepEqual(cursors, ["6", "12", "14"]);
  assert.equal(f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout").state.stringValue, "done");
  for (const [index, uid] of supporters.entries()) {
    const child = f.jobFields(`report_status_rep_1_under_review_mxn2ne80_fanout_s_${index}`);
    assert.equal(child.ownerUid.stringValue, uid);
    assert.equal(child.state.stringValue, "done");
    assert.equal(sendsFor(f, `tok-${uid}`).length, 1);
  }
  // Exactly 14 children plus the owner job and the fan-out job.
  const childIds = f.outboxIds().filter((id) => id.includes("_fanout_s_"));
  assert.equal(childIds.length, 14);
  assert.equal(sendsFor(f, "token-one").length, 1);
  assert.equal(f.sends.length, 15);
});

test("an official comment notifies supporters with the tracking code and a short excerpt", async () => {
  const f = fixture({
    report: reportFields({ likedBy: likedBy(["citizen-1", "sup_a", "sup_b"]) }),
    users: {
      sup_a: { devices: ["tok-a"] },
      sup_b: { devices: ["tok-b"] },
    },
  });

  const text = `Line one\n\n${"and more detail ".repeat(20)}`;
  const response = await f.addComment(
    postRequest("/reports/comments", { ...commentBody, text }),
    {},
  );
  assert.equal(response.status, 200);

  const fanout = f.jobFields(`report_comment_rep_1_${COMMENT_ID}_fanout`);
  assert.equal(fanout.type.stringValue, "report_fanout");
  assert.equal(fanout.eventType.stringValue, "report_comment_supporter");
  assert.equal(fanout.commentId.stringValue, COMMENT_ID);
  assert.equal(fanout.excerpt.stringValue.endsWith("…"), true);
  assert.equal(fanout.excerpt.stringValue.includes("\n"), false);
  assert.equal(fanout.excerpt.stringValue.length <= 120, true);

  // Owner copy went out immediately; supporters wait for the sweep.
  assert.equal(sendsFor(f, "token-one").length, 1);
  assert.equal(f.sends[0].data.type, "report_comment");

  await f.sweep();

  for (const token of ["tok-a", "tok-b"]) {
    const message = sendsFor(f, token)[0];
    assert.equal(message.data.type, "report_comment_supporter");
    assert.equal(message.data.reportId, "rep_1");
    assert.equal(message.data.commentId, COMMENT_ID);
    assert.equal(message.data.trackingCode, "NS-MGK31S");
    assert.equal(message.notification.title, "New official comment on report NS-MGK31S");
    assert.match(
      message.notification.body,
      /^A report you supported got an official comment: Line one and more detail /,
    );
    assert.equal(message.notification.body.endsWith("…"), true);
    assert.equal(JSON.stringify(message).includes("sup_a"), false);
  }
  // Owner gets only the owner comment copy, never a supporter copy.
  assert.equal(sendsFor(f, "token-one").length, 1);
  assert.equal(f.sends.length, 3);
});

test("a failed supporter push stays pending and is delivered on the next retry", async () => {
  const f = fixture({
    report: reportFields({ likedBy: likedBy(["citizen-1", "sup_a"]) }),
    users: { sup_a: { devices: ["tok-a"] } },
    fcm: {
      "tok-a": [{ status: 503 }, { status: 200 }],
    },
  });

  await f.updateStatus(postRequest("/reports/status", approve), {});
  await f.sweep();

  let child = f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout_s_0");
  assert.equal(child.state.stringValue, "pending");
  assert.equal(child.attempts.integerValue, "1");
  assert.equal(
    child.nextAttemptAt.timestampValue,
    new Date(NOW + 300 * 1000).toISOString(),
  );
  assert.equal(sendsFor(f, "tok-a").length, 1);

  // Not due at the same instant.
  await f.sweep();
  assert.equal(sendsFor(f, "tok-a").length, 1);

  f.setNow(NOW + 301 * 1000);
  await f.sweep();
  child = f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout_s_0");
  assert.equal(child.state.stringValue, "done");
  assert.equal(sendsFor(f, "tok-a").length, 2);
});

test("a withdrawn report still queues no supporter fan-out", async () => {
  const f = fixture({
    report: reportFields({
      status: str("cancelled"),
      likedBy: likedBy(["citizen-1", "sup_a"]),
    }),
    users: { sup_a: { devices: ["tok-a"] } },
  });
  const response = await f.updateStatus(
    postRequest("/reports/status", {
      reportId: "rep_1",
      status: "resolved",
      resolutionNote: "Pothole filled and road cleaned.",
      resolutionPhotos: ["https://example.com/proof.jpg"],
    }),
    {},
  );
  assert.equal(response.status, 409);
  assert.equal(f.outboxIds().length, 0);
  assert.equal(f.sends.length, 0);
  assert.deepEqual(f.historyIds("citizen-1"), []);
});

// ── US-27 Phase 5: notification history ──────────────────────────────────

test("a status change writes one history row for the owner only", async () => {
  const f = fixture();
  await f.updateStatus(postRequest("/reports/status", approve), {});

  assert.deepEqual(f.historyIds("citizen-1"), ["report_status_rep_1_under_review_mxn2ne80"]);
  assert.deepEqual(f.historyIds("sup_a"), []);
  const fields = f.docFields(
    "users/citizen-1/notifications/report_status_rep_1_under_review_mxn2ne80",
  );
  assert.equal(fields.title.stringValue, "Report NS-MGK31S update");
  assert.equal(fields.body.stringValue, "Your report is now under review.");
  assert.equal(fields.type.stringValue, "report_status");
  assert.equal(fields.reportId.stringValue, "rep_1");
  assert.equal(fields.trackingCode.stringValue, "NS-MGK31S");
  assert.equal(fields.status.stringValue, "under_review");
  assert.equal(fields.phase.stringValue, "assigned");
  assert.equal(fields.read.booleanValue, false);
  assert.equal(fields.createdAt.timestampValue, new Date(NOW).toISOString());
  assert.deepEqual(Object.keys(fields).sort(), [
    "body",
    "createdAt",
    "phase",
    "read",
    "reportId",
    "status",
    "title",
    "trackingCode",
    "type",
  ]);
  // The commit could not overwrite an existing row.
  const write = f.commits[0].writes.find((entry) =>
    String(entry.update?.name || "").endsWith(
      "/users/citizen-1/notifications/report_status_rep_1_under_review_mxn2ne80",
    ),
  );
  assert.deepEqual(write.currentDocument, { exists: false });
});

test("a comment writes owner history with the tracking code and excerpt", async () => {
  const f = fixture();
  await f.addComment(postRequest("/reports/comments", commentBody), {});

  assert.deepEqual(f.historyIds("citizen-1"), [
    `report_comment_rep_1_${COMMENT_ID}`,
  ]);
  const fields = f.docFields(
    `users/citizen-1/notifications/report_comment_rep_1_${COMMENT_ID}`,
  );
  assert.equal(fields.type.stringValue, "report_comment");
  assert.equal(fields.commentId.stringValue, COMMENT_ID);
  assert.equal(
    fields.title.stringValue,
    "New official comment on report NS-MGK31S",
  );
  assert.equal(
    fields.body.stringValue,
    "Official comment: Our team checked the bin and scheduled a pickup tomorrow morning.",
  );
  assert.equal(fields.read.booleanValue, false);
  assert.equal(fields.reportId.stringValue, "rep_1");
  assert.equal(fields.trackingCode.stringValue, "NS-MGK31S");
  assert.equal("uid" in fields, false);
  assert.equal("token" in fields, false);
});

test("every supporter gets history even without push or a device; only allowed devices get pushes", async () => {
  const f = fixture({
    report: reportFields({
      likedBy: likedBy(["citizen-1", "sup_a", "sup_off", "sup_empty", "sup_missing"]),
    }),
    users: {
      sup_a: { devices: ["tok-a"] },
      sup_off: { channels: ["email"], devices: ["tok-off"] },
      sup_empty: { devices: [] },
      sup_missing: { missing: true, devices: ["tok-missing"] },
    },
  });

  await f.updateStatus(postRequest("/reports/status", approve), {});

  // History rows exist for every supporter in likedBy, in snapshot order.
  assert.deepEqual(f.historyIds("citizen-1"), ["report_status_rep_1_under_review_mxn2ne80"]);
  assert.deepEqual(f.historyIds("sup_a"), ["report_status_rep_1_under_review_mxn2ne80_s_0"]);
  assert.deepEqual(f.historyIds("sup_off"), ["report_status_rep_1_under_review_mxn2ne80_s_1"]);
  assert.deepEqual(f.historyIds("sup_empty"), ["report_status_rep_1_under_review_mxn2ne80_s_2"]);
  assert.deepEqual(f.historyIds("sup_missing"), ["report_status_rep_1_under_review_mxn2ne80_s_3"]);

  // Push jobs exist only for the supporter who allows push and has a device.
  assert.deepEqual(f.outboxIds(), [
    "report_status_rep_1_under_review_mxn2ne80",
    "report_status_rep_1_under_review_mxn2ne80_fanout",
    "report_status_rep_1_under_review_mxn2ne80_fanout_s_0",
  ]);
  await f.sweep();
  assert.equal(sendsFor(f, "tok-a").length, 1);
  assert.equal(sendsFor(f, "tok-off").length, 0);
  assert.equal(sendsFor(f, "tok-missing").length, 0);
  assert.equal(f.sends.length, 2);

  const fields = f.docFields(
    "users/sup_a/notifications/report_status_rep_1_under_review_mxn2ne80_s_0",
  );
  assert.equal(fields.type.stringValue, "report_status_supporter");
  assert.equal(fields.reportId.stringValue, "rep_1");
  assert.equal(fields.trackingCode.stringValue, "NS-MGK31S");
  assert.equal(
    fields.title.stringValue,
    "Report NS-MGK31S update",
  );
  assert.equal(
    fields.body.stringValue,
    "A report you supported is now under review.",
  );
  assert.equal(fields.read.booleanValue, false);
  assert.equal("uid" in fields, false);
  assert.equal("token" in fields, false);
  assert.equal("ownerUid" in fields, false);
});

test("the owner gets history even with no push or devices", async () => {
  const f = fixture({ ownerDevices: [] });
  await f.updateStatus(postRequest("/reports/status", approve), {});
  assert.deepEqual(f.historyIds("citizen-1"), ["report_status_rep_1_under_review_mxn2ne80"]);
  assert.equal(f.jobFields("report_status_rep_1_under_review_mxn2ne80").state.stringValue, "done");
  await f.sweep();
  assert.equal(f.sends.length, 0);
});

test("supporter snapshot is stable when likedBy changes between batches", async () => {
  const original = Array.from({ length: 8 }, (_, index) => `sup_${index}`);
  const users = {};
  for (const uid of original) users[uid] = { devices: [`tok-${uid}`] };
  users.sup_new = { devices: ["tok-new"] };
  const report = reportFields({ likedBy: likedBy(["citizen-1", ...original]) });
  const f = fixture({ report, users });

  await f.updateStatus(postRequest("/reports/status", approve), {});
  let fanout = f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout");
  assert.equal(fanout.cursor.integerValue, "6");
  assert.equal(fanout.snapshotChunks.integerValue, "1");
  assert.equal(fanout.state.stringValue, "pending");

  // Someone unlikes and a new supporter likes before the next batch.
  report.likedBy = likedBy(["citizen-1", "sup_7", "sup_new", "sup_0"]);
  await f.sweep();

  fanout = f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout");
  assert.equal(fanout.cursor.integerValue, "8");
  assert.equal(fanout.state.stringValue, "done");

  // The last two snapshot supporters (indexes 6 and 7) get their own ids,
  // and the late supporter is not part of this event at all.
  assert.equal(f.docFields("users/sup_6/notifications/report_status_rep_1_under_review_mxn2ne80_s_6") !== undefined, true);
  assert.equal(f.docFields("users/sup_7/notifications/report_status_rep_1_under_review_mxn2ne80_s_7") !== undefined, true);
  assert.deepEqual(f.historyIds("sup_new"), []);
  assert.equal(f.jobFields("notification_outbox/report_status_rep_1_under_review_mxn2ne80_fanout_s_7") === undefined, true);
  for (let round = 0; round < 8; round += 1) await f.sweep();
  assert.equal(sendsFor(f, "tok-new").length, 0);
  assert.equal(sendsFor(f, "tok-sup_6").length, 1);
  assert.equal(sendsFor(f, "tok-sup_7").length, 1);
});

test("large snapshots split into bounded chunks and still notify every supporter", async () => {
  const supporters = Array.from({ length: 505 }, (_, index) => `sup_${index}`);
  const users = {};
  for (const uid of supporters) users[uid] = { devices: [`tok-${uid}`] };
  const f = fixture({
    report: reportFields({ likedBy: likedBy(["citizen-1", ...supporters]) }),
    users,
  });

  await f.updateStatus(postRequest("/reports/status", approve), {});
  const fanout = f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout");
  assert.equal(fanout.snapshotChunks.integerValue, "2");
  assert.equal(fanout.totalSupporters.integerValue, "505");
  assert.equal(fanout.cursor.integerValue, "6");
  const chunk0 = f.docFields("notification_snapshots/report_status_rep_1_under_review_mxn2ne80_c_0");
  const chunk1 = f.docFields("notification_snapshots/report_status_rep_1_under_review_mxn2ne80_c_1");
  assert.equal(chunk0.uids.arrayValue.values.length, 500);
  assert.equal(chunk1.uids.arrayValue.values.length, 5);

  // Finish the remaining 499 supporters through bounded sweeps.
  let fanoutNow = fanout;
  let rounds = 0;
  while (fanoutNow.state.stringValue !== "done" && rounds < 500) {
    await f.sweep();
    fanoutNow = f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout");
    rounds += 1;
  }
  assert.equal(fanoutNow.state.stringValue, "done");
  assert.equal(fanoutNow.cursor.integerValue, "505");
  // The batch that crosses the chunk boundary still gets both supporters.
  assert.equal(f.historyIds("sup_0").length, 1);
  assert.equal(f.historyIds("sup_499").length, 1);
  assert.equal(f.historyIds("sup_504").length, 1);
  assert.equal(f.historyIds("sup_504")[0], "report_status_rep_1_under_review_mxn2ne80_s_504");
  assert.equal(f.historyIds("sup_500")[0], "report_status_rep_1_under_review_mxn2ne80_s_500");
  assert.equal(
    f.jobFields("report_status_rep_1_under_review_mxn2ne80_fanout_s_500")?.ownerUid
      .stringValue,
    "sup_500",
  );
  assert.equal(f.docFields("notification_snapshots/report_status_rep_1_under_review_mxn2ne80_c_1") !== undefined, true);
});

test("comment supporter history has the comment context and a short excerpt", async () => {
  const f = fixture({
    report: reportFields({ likedBy: likedBy(["citizen-1", "sup_a"]) }),
    users: { sup_a: { devices: ["tok-a"] } },
  });
  const text = `Line one\n\n${"and more detail ".repeat(20)}`;
  await f.addComment(
    postRequest("/reports/comments", { ...commentBody, text }),
    {},
  );

  const historyId = `report_comment_rep_1_${COMMENT_ID}_s_0`;
  assert.deepEqual(f.historyIds("sup_a"), [historyId]);
  const fields = f.docFields(`users/sup_a/notifications/${historyId}`);
  assert.equal(fields.type.stringValue, "report_comment_supporter");
  assert.equal(fields.commentId.stringValue, COMMENT_ID);
  assert.equal(fields.reportId.stringValue, "rep_1");
  assert.equal(fields.trackingCode.stringValue, "NS-MGK31S");
  assert.equal(
    fields.title.stringValue,
    "New official comment on report NS-MGK31S",
  );
  assert.match(
    fields.body.stringValue,
    /^A report you supported got an official comment: Line one and more detail /,
  );
  assert.equal(fields.body.stringValue.endsWith("…"), true);
  assert.equal(fields.body.stringValue.length <= "A report you supported got an official comment: ".length + 120, true);
});

test("the owner who also supports keeps a single history row", async () => {
  const f = fixture({
    report: reportFields({ likedBy: likedBy(["citizen-1", "sup_a"]) }),
    users: { sup_a: { devices: ["tok-a"] } },
  });
  await f.updateStatus(postRequest("/reports/status", approve), {});
  await f.sweep();
  assert.deepEqual(f.historyIds("citizen-1"), ["report_status_rep_1_under_review_mxn2ne80"]);
  // No owner copy under a supporter id.
  assert.equal(
    f.historyIds("citizen-1").some((id) => id.includes("_s_")),
    false,
  );
});

test("repeating events and retried batches never duplicate history", async () => {
  const report = reportFields({
    likedBy: likedBy(["citizen-1", "sup_a", "sup_b"]),
  });
  const f = fixture({
    report,
    users: {
      sup_a: { devices: ["tok-a"] },
      sup_b: { devices: ["tok-b"] },
    },
    failChildCommitOnce: true,
  });

  await f.updateStatus(postRequest("/reports/status", approve), {});
  assert.deepEqual(f.historyIds("citizen-1"), ["report_status_rep_1_under_review_mxn2ne80"]);
  assert.deepEqual(f.historyIds("sup_a"), ["report_status_rep_1_under_review_mxn2ne80_s_0"]);
  assert.deepEqual(f.historyIds("sup_b"), ["report_status_rep_1_under_review_mxn2ne80_s_1"]);

  // The stored report now has the new status; the same request is unchanged.
  report.status = str("under_review");
  const again = await f.updateStatus(postRequest("/reports/status", approve), {});
  assert.equal((await again.json()).notification.state, "unchanged");
  assert.equal(f.historyIds("sup_a").length, 1);

  // Sweeps deliver the jobs and never add history.
  await f.sweep();
  await f.sweep();
  assert.deepEqual(f.historyIds("citizen-1"), ["report_status_rep_1_under_review_mxn2ne80"]);
  assert.equal(f.historyIds("sup_a").length, 1);
  assert.equal(f.historyIds("sup_b").length, 1);
});

test("a duplicate comment request writes no second history row", async () => {
  const f = fixture({
    report: reportFields({ likedBy: likedBy(["citizen-1", "sup_a"]) }),
    users: { sup_a: { devices: ["tok-a"] } },
  });
  await f.addComment(postRequest("/reports/comments", commentBody), {});
  const before = f.historyIds("citizen-1");
  const supporterBefore = f.historyIds("sup_a");

  const second = await f.addComment(postRequest("/reports/comments", commentBody), {});
  assert.equal((await second.json()).notification.state, "unchanged");
  assert.deepEqual(f.historyIds("citizen-1"), before);
  assert.deepEqual(f.historyIds("sup_a"), supporterBefore);
});

// ── US-27 Phase 5: notification history security rules ───────────────────

test("notification history rules allow only the owner to read and mark read", async () => {
  const { readFile } = await import("node:fs/promises");
  const rules = await readFile(
    new URL("../../../firestore.rules", import.meta.url),
    "utf8",
  );
  const match = /match \/notifications\/\{notificationId\} \{([\s\S]*?)\n\s*\}/.exec(
    rules,
  );
  assert.ok(match, "users/{uid}/notifications rule must exist");
  const block = match[1];
  assert.match(block, /allow read: if isCurrentCitizen\(uid\);/);
  assert.match(block, /allow update: if isCurrentCitizen\(uid\)/);
  assert.match(block, /affectedKeys\(\)\.hasOnly\(\['read'\]\)/);
  assert.match(block, /request\.resource\.data\.read == true/);
  assert.match(block, /allow create, delete: if false;/);
  // The notification outbox and the supporter snapshot stay server-only.
  assert.match(
    rules,
    /match \/notification_snapshots\/\{snapshotId\} \{\s*allow read, write: if false;/,
  );
  assert.match(
    rules,
    /match \/notification_outbox\/\{jobId\} \{\s*allow read, write: if false;/,
  );
});

test("timeline rules let signed-in supporters read but refuse client writes", async () => {
  const { readFile } = await import("node:fs/promises");
  const rules = await readFile(
    new URL("../../../firestore.rules", import.meta.url),
    "utf8",
  );
  const match = /match \/timeline\/\{milestoneId\} \{([\s\S]*?)\n\s*\}/.exec(
    rules,
  );
  assert.ok(match, "reports/{id}/timeline rule must exist");
  const block = match[1];
  assert.match(block, /allow read: if request\.auth != null;/);
  assert.match(block, /allow write: if false;/);
  assert.doesNotMatch(block, /allow (?:create|update|delete)\s*:/);
});
