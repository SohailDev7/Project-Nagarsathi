import assert from "node:assert/strict";
import test from "node:test";

import {
  createReportUpvoteHandlers,
  upvoteVelocityAt,
  UPVOTE_WINDOW_MS,
  UPVOTE_FULL_WEIGHT_MS,
} from "../src/report_upvotes.js";

const NOW = Date.UTC(2026, 11, 24, 10, 0, 0);
const PROJECT = "project";
const BASE = `projects/${PROJECT}/databases/(default)/documents/`;

function str(value) {
  return { stringValue: value };
}

function int(value) {
  return { integerValue: String(value) };
}

function stringArray(values) {
  return {
    arrayValue: values.length
      ? { values: values.map((value) => str(value)) }
      : {},
  };
}

function intArray(values) {
  return {
    arrayValue: values.length
      ? { values: values.map((value) => int(value)) }
      : {},
  };
}

function reportFields({
  likedBy = [],
  downvotedBy = null,
  upvoteCount = null,
  downvoteCount = null,
  upvoteTimes = [],
  status = "reported",
} = {}) {
  const fields = {
    status: str(status),
    likedBy: stringArray(likedBy),
    upvoteTimes: intArray(upvoteTimes),
  };
  if (downvotedBy !== null) fields.downvotedBy = stringArray(downvotedBy);
  if (upvoteCount !== null) fields.upvoteCount = int(upvoteCount);
  if (downvoteCount !== null) fields.downvoteCount = int(downvoteCount);
  return fields;
}

function fixture({
  callerUid = "citizen-1",
  reportId = "rep_1",
  report = reportFields(),
  reportMissing = false,
  reportUpdateTime = "2026-12-24T09:00:00.000Z",
  voteDocs = {},
  profileMissing = false,
  deletionMarker = false,
  failCommits = 0,
  onCommitAttempt = null,
} = {}) {
  let commitAttempts = 0;
  const state = {
    now: NOW,
    calls: [],
    commits: [],
    failCommits,
    onCommitAttempt,
    reportFields: report,
    reportMissing,
    reportUpdateTime,
    voteDocs: new Map(
      Object.entries(voteDocs).map(([uid, doc]) => [
        `${BASE}reports/${reportId}/upvotes/${uid}`,
        {
          name: `${BASE}reports/${reportId}/upvotes/${uid}`,
          fields: doc.fields,
          updateTime: doc.updateTime || "2026-12-24T09:10:00.000Z",
        },
      ]),
    ),
  };
  let clock = NOW;
  const nextTime = () => {
    clock += 1000;
    return new Date(clock).toISOString();
  };

  const fetchImpl = async (url, init = {}) => {
    const method = init.method || "GET";
    state.calls.push(`${method} ${url}`);

    if (url.includes("accounts:lookup")) {
      const body = init.body ? JSON.parse(init.body) : {};
      if (body.localId) {
        return Response.json({
          users: [{ localId: callerUid }],
        });
      }
      return Response.json({
        users: [{ localId: callerUid }],
      });
    }
    if (url.includes("documents:commit")) {
      const body = JSON.parse(init.body);
      state.commits.push(body);
      const attempt = commitAttempts;
      commitAttempts += 1;
      if (state.onCommitAttempt) {
        state.onCommitAttempt({ attempt, state, body });
      }
      if (state.failCommits > 0) {
        state.failCommits -= 1;
        return Response.json(
          { error: { status: "FAILED_PRECONDITION" } },
          { status: 409 },
        );
      }
      // Check every precondition first, then apply all writes together.
      for (const write of body.writes || []) {
        if (write.update?.name === `${BASE}reports/${reportId}`) {
          if (write.currentDocument?.updateTime !== state.reportUpdateTime) {
            return Response.json(
              { error: { status: "FAILED_PRECONDITION" } },
              { status: 409 },
            );
          }
        }
        if (write.update && String(write.update.name).includes("/upvotes/")) {
          const existing = state.voteDocs.get(write.update.name);
          const guard = write.currentDocument;
          if (guard?.exists === false && existing) {
            return Response.json(
              { error: { status: "ALREADY_EXISTS" } },
              { status: 409 },
            );
          }
          if (
            guard?.updateTime &&
            existing?.updateTime !== guard.updateTime
          ) {
            return Response.json(
              { error: { status: "FAILED_PRECONDITION" } },
              { status: 409 },
            );
          }
        }
        if (write.delete && String(write.delete).includes("/upvotes/")) {
          const existing = state.voteDocs.get(write.delete);
          if (write.currentDocument?.exists === true && !existing) {
            return Response.json(
              { error: { status: "FAILED_PRECONDITION" } },
              { status: 409 },
            );
          }
          if (
            write.currentDocument?.updateTime &&
            existing?.updateTime !== write.currentDocument.updateTime
          ) {
            return Response.json(
              { error: { status: "FAILED_PRECONDITION" } },
              { status: 409 },
            );
          }
        }
      }
      const writeResults = [];
      for (const write of body.writes || []) {
        const updateTime = nextTime();
        if (write.update?.name === `${BASE}reports/${reportId}`) {
          const mask = write.updateMask?.fieldPaths;
          if (mask) {
            for (const path of mask) {
              state.reportFields[path] = write.update.fields[path];
            }
          } else {
            state.reportFields = { ...write.update.fields };
          }
          state.reportUpdateTime = updateTime;
        } else if (write.update && String(write.update.name).includes("/upvotes/")) {
          state.voteDocs.set(write.update.name, {
            name: write.update.name,
            fields: { ...write.update.fields },
            updateTime,
          });
        } else if (write.delete) {
          state.voteDocs.delete(write.delete);
        }
        writeResults.push({ updateTime });
      }
      return Response.json({
        writeResults,
        commitTime: writeResults.at(-1)?.updateTime || nextTime(),
      });
    }
    if (method === "GET" && url.includes("/documents/")) {
      const path = decodeURIComponent(
        url.split("/documents/")[1].split("?")[0],
      );
      if (path === `users/${callerUid}`) {
        if (profileMissing) return new Response("", { status: 404 });
        return Response.json({
          name: `${BASE}${path}`,
          fields: { uid: str(callerUid) },
          updateTime: "2026-12-24T09:00:00.000Z",
        });
      }
      if (path === `citizenDeletions/${callerUid}`) {
        if (!deletionMarker) return new Response("", { status: 404 });
        return Response.json({
          name: `${BASE}${path}`,
          fields: { uid: str(callerUid) },
          updateTime: "2026-12-24T09:00:00.000Z",
        });
      }
      if (path === `reports/${reportId}`) {
        if (state.reportMissing) return new Response("", { status: 404 });
        return Response.json({
          name: `${BASE}${path}`,
          fields: state.reportFields,
          updateTime: state.reportUpdateTime,
        });
      }
      const voteMatch = /^reports\/([^/]+)\/upvotes\/([^/]+)$/.exec(path);
      if (voteMatch) {
        const doc = state.voteDocs.get(`${BASE}${path}`);
        if (!doc) return new Response("", { status: 404 });
        return Response.json({
          name: doc.name,
          fields: doc.fields,
          updateTime: doc.updateTime,
        });
      }
    }
    return new Response("", { status: 404 });
  };

  const handlers = createReportUpvoteHandlers({
    projectId: () => PROJECT,
    accessToken: async () => "access-token",
    fetch: fetchImpl,
    now: () => state.now,
    logger: { error() {} },
  });

  return {
    ...handlers,
    state,
    request(body, { token = "id-token", path = "/reports/upvote" } = {}) {
      const headers = { "Content-Type": "application/json" };
      if (token) headers.Authorization = `Bearer ${token}`;
      return new Request(`https://worker.test${path}`, {
        method: "POST",
        headers,
        body: JSON.stringify(body),
      });
    },
    voteRequest(body, { token = "id-token" } = {}) {
      return this.request(body, { token, path: "/reports/vote" });
    },
    reportFields: () => state.reportFields,
    reportLikedBy() {
      return (state.reportFields.likedBy?.arrayValue?.values || []).map(
        (entry) => entry.stringValue,
      );
    },
    reportDownvotedBy() {
      return (state.reportFields.downvotedBy?.arrayValue?.values || []).map(
        (entry) => entry.stringValue,
      );
    },
    reportTimes() {
      return (state.reportFields.upvoteTimes?.arrayValue?.values || []).map(
        (entry) => Number(entry.integerValue),
      );
    },
    reportCount() {
      const value = state.reportFields.upvoteCount?.integerValue;
      return value === undefined ? null : Number(value);
    },
    reportDownvoteCount() {
      const value = state.reportFields.downvoteCount?.integerValue;
      return value === undefined ? null : Number(value);
    },
    voteDoc(uid) {
      return state.voteDocs.get(`${BASE}reports/${reportId}/upvotes/${uid}`);
    },
    setNow(value) {
      state.now = value;
    },
  };
}

test("upvote velocity decays by age and reaches zero after the window", () => {
  const times = [
    NOW - 60 * 1000,
    NOW - UPVOTE_FULL_WEIGHT_MS - 1000,
    NOW - UPVOTE_WINDOW_MS - 1000,
  ];
  assert.equal(upvoteVelocityAt(times, NOW), 1.5);
  assert.equal(upvoteVelocityAt(times, NOW + 6 * 60 * 60 * 1000), 1);
  assert.equal(upvoteVelocityAt(times, NOW + UPVOTE_WINDOW_MS), 0);
});

test("requires a signed-in live citizen and a valid request", async () => {
  const f = fixture();
  const noToken = await f.toggleUpvote(
    f.request({ reportId: "rep_1", upvote: true }, { token: "" }),
    {},
  );
  assert.equal(noToken.status, 401);

  const badBody = await f.toggleUpvote(f.request({ reportId: "rep_1" }), {});
  assert.equal(badBody.status, 400);

  const badId = await f.toggleUpvote(f.request({ reportId: "x", upvote: true }), {});
  assert.equal(badId.status, 400);

  const missing = fixture({ reportMissing: true });
  assert.equal(
    (await missing.toggleUpvote(missing.request({ reportId: "rep_1", upvote: true }), {}))
      .status,
    404,
  );

  const deleted = fixture({ deletionMarker: true });
  assert.equal(
    (await deleted.toggleUpvote(deleted.request({ reportId: "rep_1", upvote: true }), {}))
      .status,
    403,
  );

  const noProfile = fixture({ profileMissing: true });
  assert.equal(
    (await noProfile.toggleUpvote(noProfile.request({ reportId: "rep_1", upvote: true }), {}))
      .status,
    403,
  );

  const cancelled = fixture({ report: reportFields({ status: "cancelled" }) });
  assert.equal(
    (await cancelled.toggleUpvote(cancelled.request({ reportId: "rep_1", upvote: true }), {}))
      .status,
    409,
  );
});

test("adds one upvote, keeps existing likes, and records the rolling timestamp", async () => {
  const f = fixture({
    callerUid: "citizen-2",
    report: reportFields({ likedBy: ["legacy-1", "legacy-2"], upvoteCount: 2 }),
  });
  const response = await f.toggleUpvote(
    f.request({ reportId: "rep_1", upvote: true }),
    {},
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.report.upvoted, true);
  assert.equal(payload.report.upvoteCount, 3);
  assert.equal(payload.report.upvoteVelocity, 1);
  assert.deepEqual(f.reportLikedBy(), ["legacy-1", "legacy-2", "citizen-2"]);
  assert.deepEqual(f.reportTimes(), [NOW]);
  assert.equal(f.reportCount(), 3);
  assert.equal(f.voteDoc("citizen-2").fields.uid.stringValue, "citizen-2");
  assert.equal(f.voteDoc("citizen-2").fields.createdAtMs.integerValue, String(NOW));
});

test("a repeated upvote is idempotent and never duplicates the supporter", async () => {
  const f = fixture({
    callerUid: "citizen-2",
    report: reportFields({ likedBy: ["legacy-1"], upvoteCount: 1 }),
  });
  const first = await f.toggleUpvote(
    f.request({ reportId: "rep_1", upvote: true }),
    {},
  );
  assert.equal(first.status, 200);
  const commitsAfterFirst = f.state.commits.length;

  f.setNow(NOW + 30 * 60 * 1000);
  const second = await f.toggleUpvote(
    f.request({ reportId: "rep_1", upvote: true }),
    {},
  );
  assert.equal(second.status, 200);
  const payload = await second.json();
  assert.equal(payload.report.upvoted, true);
  assert.equal(payload.report.upvoteCount, 2);
  assert.equal(f.state.commits.length, commitsAfterFirst);
  assert.deepEqual(f.reportLikedBy(), ["legacy-1", "citizen-2"]);
  assert.deepEqual(f.reportTimes(), [NOW]);
});

test("an existing legacy like is preserved and backfilled without double counting", async () => {
  const f = fixture({
    callerUid: "legacy-1",
    report: reportFields({ likedBy: ["legacy-1"], upvoteCount: 1 }),
  });
  const response = await f.toggleUpvote(
    f.request({ reportId: "rep_1", upvote: true }),
    {},
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.report.upvoted, true);
  assert.equal(payload.report.upvoteCount, 1);
  assert.equal(payload.report.upvoteVelocity, 0);
  assert.deepEqual(f.reportLikedBy(), ["legacy-1"]);
  assert.deepEqual(f.reportTimes(), []);
  const doc = f.voteDoc("legacy-1");
  assert.ok(doc);
  assert.equal(doc.fields.legacy.booleanValue, true);
  assert.equal(doc.fields.createdAtMs.integerValue, "0");
  // Only the backfill row was written; the report count did not change.
  assert.equal(
    f.state.commits[0].writes.some(
      (write) => write.update?.name === `${BASE}reports/rep_1`,
    ),
    false,
  );
});

test("preserves a legacy upvoteCount larger than likedBy and keeps the offset", async () => {
  const f = fixture({
    callerUid: "citizen-2",
    report: reportFields({ likedBy: ["legacy-1"], upvoteCount: 7 }),
  });
  await f.toggleUpvote(f.request({ reportId: "rep_1", upvote: true }), {});
  assert.equal(f.reportCount(), 8);
  assert.deepEqual(f.reportLikedBy(), ["legacy-1", "citizen-2"]);

  await f.toggleUpvote(f.request({ reportId: "rep_1", upvote: false }), {});
  assert.equal(f.reportCount(), 7);
  assert.deepEqual(f.reportLikedBy(), ["legacy-1"]);
});

test("removing an upvote decrements the count, drops its timestamp and deletes the row", async () => {
  const f = fixture({
    callerUid: "citizen-2",
    report: reportFields({
      likedBy: ["legacy-1", "citizen-2"],
      upvoteCount: 2,
      upvoteTimes: [NOW - 120000, NOW - 60000],
    }),
    voteDocs: {
      "citizen-2": {
        fields: {
          uid: str("citizen-2"),
          legacy: { booleanValue: false },
          createdAtMs: int(NOW - 60000),
        },
      },
    },
  });
  const response = await f.toggleUpvote(
    f.request({ reportId: "rep_1", upvote: false }),
    {},
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.report.upvoted, false);
  assert.equal(payload.report.upvoteCount, 1);
  assert.equal(payload.report.upvoteVelocity, 1);
  assert.deepEqual(f.reportLikedBy(), ["legacy-1"]);
  assert.deepEqual(f.reportTimes(), [NOW - 120000]);
  assert.equal(f.voteDoc("citizen-2"), undefined);

  // Removing again does nothing.
  const commitsBefore = f.state.commits.length;
  const again = await f.toggleUpvote(
    f.request({ reportId: "rep_1", upvote: false }),
    {},
  );
  assert.equal(again.status, 200);
  assert.equal((await again.json()).report.upvoted, false);
  assert.equal(f.state.commits.length, commitsBefore);
});

test("removing a legacy like without a vote row still updates likedBy and count", async () => {
  const f = fixture({
    callerUid: "legacy-1",
    report: reportFields({
      likedBy: ["legacy-1", "other"],
      upvoteCount: 2,
    }),
  });
  const response = await f.toggleUpvote(
    f.request({ reportId: "rep_1", upvote: false }),
    {},
  );
  assert.equal(response.status, 200);
  assert.equal((await response.json()).report.upvoteCount, 1);
  assert.deepEqual(f.reportLikedBy(), ["other"]);
});

test("stale timestamps are pruned on the next write", async () => {
  const f = fixture({
    callerUid: "citizen-2",
    report: reportFields({
      likedBy: ["legacy-1"],
      upvoteCount: 1,
      upvoteTimes: [NOW - UPVOTE_WINDOW_MS - 5000, NOW - 8 * 60 * 60 * 1000],
    }),
  });
  const response = await f.toggleUpvote(
    f.request({ reportId: "rep_1", upvote: true }),
    {},
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.deepEqual(f.reportTimes(), [NOW - 8 * 60 * 60 * 1000, NOW]);
  // One fresh vote (1.0) plus one between 6 and 24 hours (0.5).
  assert.equal(payload.report.upvoteVelocity, 1.5);
});

test("a concurrent report change retries from a fresh read", async () => {
  const f = fixture({
    callerUid: "citizen-2",
    report: reportFields({ likedBy: ["legacy-1"], upvoteCount: 1 }),
    failCommits: 1,
  });
  const response = await f.toggleUpvote(
    f.request({ reportId: "rep_1", upvote: true }),
    {},
  );
  assert.equal(response.status, 200);
  assert.equal((await response.json()).report.upvoteCount, 2);
  assert.deepEqual(f.reportLikedBy(), ["legacy-1", "citizen-2"]);
  assert.equal(f.state.commits.length, 2);
});

test("persistent conflicts answer 409 so the app can retry", async () => {
  const f = fixture({
    callerUid: "citizen-2",
    failCommits: 10,
  });
  const response = await f.toggleUpvote(
    f.request({ reportId: "rep_1", upvote: true }),
    {},
  );
  assert.equal(response.status, 409);
  assert.equal((await response.json()).code, "conflict");
  assert.deepEqual(f.reportLikedBy(), []);
  assert.equal(f.voteDoc("citizen-2"), undefined);
});

test("downvote adds only a downvote, never likedBy or upvoteTimes", async () => {
  const f = fixture({
    callerUid: "citizen-2",
    report: reportFields({
      likedBy: ["legacy-1"],
      upvoteCount: 1,
      upvoteTimes: [NOW - 60000],
      downvotedBy: [],
      downvoteCount: 0,
    }),
  });
  const response = await f.castVote(
    f.voteRequest({ reportId: "rep_1", vote: "downvote" }),
    {},
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.report.vote, "downvote");
  assert.equal(payload.report.upvoted, false);
  assert.equal(payload.report.downvoted, true);
  assert.equal(payload.report.upvoteCount, 1);
  assert.equal(payload.report.downvoteCount, 1);
  assert.equal(payload.report.upvoteVelocity, 1);
  assert.deepEqual(f.reportLikedBy(), ["legacy-1"]);
  assert.deepEqual(f.reportDownvotedBy(), ["citizen-2"]);
  assert.deepEqual(f.reportTimes(), [NOW - 60000]);
  assert.equal(f.reportCount(), 1);
  assert.equal(f.reportDownvoteCount(), 1);
  assert.equal(f.voteDoc("citizen-2").fields.voteType.stringValue, "downvote");
  const reportWrite = f.state.commits[0].writes.find(
    (write) => write.update?.name === `${BASE}reports/rep_1`,
  );
  assert.deepEqual(reportWrite.updateMask.fieldPaths, [
    "downvotedBy",
    "downvoteCount",
  ]);

  const commitsAfterFirst = f.state.commits.length;
  const repeated = await f.castVote(
    f.voteRequest({ reportId: "rep_1", vote: "downvote" }),
    {},
  );
  assert.equal(repeated.status, 200);
  const repeatedPayload = await repeated.json();
  assert.equal(repeatedPayload.report.downvoteCount, 1);
  assert.equal(repeatedPayload.report.upvoteCount, 1);
  assert.equal(f.state.commits.length, commitsAfterFirst);

  const removed = await f.castVote(
    f.voteRequest({ reportId: "rep_1", vote: "none" }),
    {},
  );
  assert.equal(removed.status, 200);
  const removedPayload = await removed.json();
  assert.equal(removedPayload.report.vote, null);
  assert.equal(removedPayload.report.downvoted, false);
  assert.equal(removedPayload.report.upvoteCount, 1);
  assert.equal(removedPayload.report.downvoteCount, 0);
  assert.deepEqual(f.reportLikedBy(), ["legacy-1"]);
  assert.deepEqual(f.reportDownvotedBy(), []);
  assert.deepEqual(f.reportTimes(), [NOW - 60000]);
  assert.equal(f.voteDoc("citizen-2"), undefined);
});

test("switching votes removes only the acting citizen's upvote timestamp", async () => {
  const f = fixture({
    callerUid: "citizen-2",
    report: reportFields({
      likedBy: ["other", "citizen-2"],
      upvoteCount: 2,
      upvoteTimes: [NOW - 300000, NOW - 120000, NOW - 60000],
      downvotedBy: ["seed"],
      downvoteCount: 1,
    }),
    voteDocs: {
      "citizen-2": {
        fields: {
          uid: str("citizen-2"),
          voteType: str("upvote"),
          createdAtMs: int(NOW - 120000),
        },
      },
    },
  });
  const down = await f.castVote(
    f.voteRequest({ reportId: "rep_1", vote: "downvote" }),
    {},
  );
  assert.equal(down.status, 200);
  const downPayload = await down.json();
  assert.equal(downPayload.report.upvoteCount, 1);
  assert.equal(downPayload.report.downvoteCount, 2);
  assert.deepEqual(f.reportLikedBy(), ["other"]);
  assert.deepEqual(f.reportDownvotedBy(), ["seed", "citizen-2"]);
  // Only citizen-2's own timestamp is gone; the other two stay untouched.
  assert.deepEqual(f.reportTimes(), [NOW - 300000, NOW - 60000]);
  assert.equal(f.voteDoc("citizen-2").fields.voteType.stringValue, "downvote");
  assert.equal(f.voteDoc("citizen-2").fields.createdAtMs.integerValue, String(NOW));

  const up = await f.castVote(
    f.voteRequest({ reportId: "rep_1", vote: "upvote" }),
    {},
  );
  assert.equal(up.status, 200);
  const upPayload = await up.json();
  assert.equal(upPayload.report.upvoteCount, 2);
  assert.equal(upPayload.report.downvoteCount, 1);
  assert.deepEqual(f.reportLikedBy(), ["other", "citizen-2"]);
  assert.deepEqual(f.reportDownvotedBy(), ["seed"]);
  assert.deepEqual(f.reportTimes(), [NOW - 300000, NOW - 60000, NOW]);
  assert.equal(f.voteDoc("citizen-2").fields.voteType.stringValue, "upvote");
});

test("removing one of two equal timestamps keeps the other voter's timestamp", async () => {
  const f = fixture({
    callerUid: "citizen-2",
    report: reportFields({
      likedBy: ["citizen-1", "citizen-2"],
      upvoteCount: 2,
      upvoteTimes: [NOW - 120000, NOW - 60000, NOW - 60000],
      downvotedBy: [],
      downvoteCount: 0,
    }),
    voteDocs: {
      "citizen-2": {
        fields: {
          uid: str("citizen-2"),
          voteType: str("upvote"),
          createdAtMs: int(NOW - 60000),
        },
      },
    },
  });
  const response = await f.castVote(
    f.voteRequest({ reportId: "rep_1", vote: "none" }),
    {},
  );
  assert.equal(response.status, 200);
  assert.deepEqual(f.reportTimes(), [NOW - 120000, NOW - 60000]);
  assert.deepEqual(f.reportLikedBy(), ["citizen-1"]);
  assert.equal(f.reportCount(), 1);
});

test("legacy upvote offset survives downvote, switch and removal transitions", async () => {
  const f = fixture({
    callerUid: "citizen-2",
    report: reportFields({
      likedBy: ["legacy-1"],
      upvoteCount: 7,
      upvoteTimes: [],
      downvotedBy: [],
      downvoteCount: 0,
    }),
  });
  let response = await f.castVote(
    f.voteRequest({ reportId: "rep_1", vote: "downvote" }),
    {},
  );
  assert.equal(response.status, 200);
  let payload = await response.json();
  assert.equal(payload.report.upvoteCount, 7);
  assert.equal(payload.report.downvoteCount, 1);
  assert.deepEqual(f.reportLikedBy(), ["legacy-1"]);

  response = await f.castVote(
    f.voteRequest({ reportId: "rep_1", vote: "upvote" }),
    {},
  );
  assert.equal(response.status, 200);
  payload = await response.json();
  assert.equal(payload.report.upvoteCount, 8);
  assert.equal(payload.report.downvoteCount, 0);
  assert.deepEqual(f.reportLikedBy(), ["legacy-1", "citizen-2"]);

  response = await f.castVote(
    f.voteRequest({ reportId: "rep_1", vote: "downvote" }),
    {},
  );
  assert.equal(response.status, 200);
  payload = await response.json();
  assert.equal(payload.report.upvoteCount, 7);
  assert.equal(payload.report.downvoteCount, 1);
  assert.deepEqual(f.reportLikedBy(), ["legacy-1"]);
  assert.deepEqual(f.reportTimes(), []);

  response = await f.castVote(
    f.voteRequest({ reportId: "rep_1", vote: "none" }),
    {},
  );
  assert.equal(response.status, 200);
  payload = await response.json();
  assert.equal(payload.report.upvoteCount, 7);
  assert.equal(payload.report.downvoteCount, 0);
});

test("a legacy supporter switching to downvote keeps the legacy offset", async () => {
  const f = fixture({
    callerUid: "legacy-1",
    report: reportFields({
      likedBy: ["legacy-1", "legacy-2"],
      upvoteCount: 8,
      upvoteTimes: [],
    }),
  });
  const response = await f.castVote(
    f.voteRequest({ reportId: "rep_1", vote: "downvote" }),
    {},
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.report.upvoteCount, 7);
  assert.equal(payload.report.downvoteCount, 1);
  assert.deepEqual(f.reportLikedBy(), ["legacy-2"]);
  assert.deepEqual(f.reportDownvotedBy(), ["legacy-1"]);
  assert.equal(f.voteDoc("legacy-1").fields.voteType.stringValue, "downvote");
});

test("downvote counts are repaired and never become negative or duplicated", async () => {
  const f = fixture({
    callerUid: "citizen-2",
    report: reportFields({
      likedBy: [],
      upvoteCount: 0,
      upvoteTimes: [],
      downvotedBy: ["citizen-2", "citizen-2"],
      downvoteCount: -4,
    }),
    voteDocs: {
      "citizen-2": {
        fields: {
          uid: str("citizen-2"),
          voteType: str("downvote"),
          createdAtMs: int(NOW - 1000),
        },
      },
    },
  });
  const response = await f.castVote(
    f.voteRequest({ reportId: "rep_1", vote: "downvote" }),
    {},
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.report.downvoteCount, 1);
  assert.equal(payload.report.upvoteCount, 0);
  assert.deepEqual(f.reportDownvotedBy(), ["citizen-2"]);
  assert.equal(f.reportDownvoteCount(), 1);
  assert.equal(f.reportCount(), 0);
});

test("every report and vote-row write carries its own precondition", async () => {
  const rowUpdateTime = "2026-12-24T09:10:00.000Z";
  const f = fixture({
    callerUid: "citizen-2",
    report: reportFields({
      likedBy: ["citizen-2"],
      upvoteCount: 1,
      upvoteTimes: [NOW - 60000],
      downvotedBy: [],
      downvoteCount: 0,
    }),
    voteDocs: {
      "citizen-2": {
        updateTime: rowUpdateTime,
        fields: {
          uid: str("citizen-2"),
          voteType: str("upvote"),
          createdAtMs: int(NOW - 60000),
        },
      },
    },
  });
  const response = await f.castVote(
    f.voteRequest({ reportId: "rep_1", vote: "downvote" }),
    {},
  );
  assert.equal(response.status, 200);
  const writes = f.state.commits[0].writes;
  const reportWrite = writes.find(
    (write) => write.update?.name === `${BASE}reports/rep_1`,
  );
  const rowWrite = writes.find(
    (write) => write.update?.name === `${BASE}reports/rep_1/upvotes/citizen-2`,
  );
  assert.deepEqual(reportWrite.currentDocument, {
    updateTime: "2026-12-24T09:00:00.000Z",
  });
  assert.deepEqual(rowWrite.currentDocument, { updateTime: rowUpdateTime });
});

test("a concurrent vote-row change retries even when the report does not change", async () => {
  const rowPath = `${BASE}reports/rep_1/upvotes/citizen-2`;
  const firstRowTime = "2026-12-24T09:10:00.000Z";
  const secondRowTime = "2026-12-24T09:11:00.000Z";
  const f = fixture({
    callerUid: "citizen-2",
    report: reportFields({
      likedBy: [],
      upvoteCount: 0,
      downvotedBy: [],
      downvoteCount: 0,
    }),
    voteDocs: {
      "citizen-2": {
        updateTime: firstRowTime,
        fields: {
          uid: str("citizen-2"),
          voteType: str("downvote"),
          createdAtMs: int(NOW - 1000),
        },
      },
    },
    onCommitAttempt: ({ attempt, state }) => {
      if (attempt === 0) {
        const row = state.voteDocs.get(rowPath);
        row.updateTime = secondRowTime;
      }
    },
  });
  const response = await f.castVote(
    f.voteRequest({ reportId: "rep_1", vote: "none" }),
    {},
  );
  assert.equal(response.status, 200);
  assert.equal(f.state.commits.length, 2);
  const firstWrite = f.state.commits[0].writes[0];
  const secondWrite = f.state.commits[1].writes[0];
  assert.equal(firstWrite.delete, rowPath);
  assert.deepEqual(firstWrite.currentDocument, { updateTime: firstRowTime });
  assert.deepEqual(secondWrite.currentDocument, { updateTime: secondRowTime });
  assert.equal(f.voteDoc("citizen-2"), undefined);
});

test("the vote endpoint validates the vote value and keeps legacy mapping", async () => {
  const f = fixture({ callerUid: "citizen-2" });
  const invalid = await f.castVote(
    f.voteRequest({ reportId: "rep_1", vote: "sideways" }),
    {},
  );
  assert.equal(invalid.status, 400);
  const noToken = await f.castVote(
    f.voteRequest({ reportId: "rep_1", vote: "upvote" }, { token: "" }),
    {},
  );
  assert.equal(noToken.status, 401);
  const legacyUp = await f.toggleUpvote(
    f.request({ reportId: "rep_1", upvote: true }),
    {},
  );
  assert.equal(legacyUp.status, 200);
  const legacyPayload = await legacyUp.json();
  assert.equal(legacyPayload.report.upvoted, true);
  assert.equal(legacyPayload.report.downvoted, false);
  const legacyDown = await f.toggleUpvote(
    f.request({ reportId: "rep_1", upvote: false }),
    {},
  );
  assert.equal(legacyDown.status, 200);
  assert.equal((await legacyDown.json()).report.vote, null);
});

test("upvote rules block direct client writes and keep rows owner-readable", async () => {
  const { readFile } = await import("node:fs/promises");
  const rules = await readFile(
    new URL("../../../firestore.rules", import.meta.url),
    "utf8",
  );
  assert.doesNotMatch(
    rules,
    /affectedKeys\(\)\.hasOnly\(\['likedBy'\]\)/,
  );
  // A client also cannot create a report with pre-filled upvote fields.
  assert.match(rules, /!\('likedBy' in request\.resource\.data\)/);
  assert.match(rules, /!\('upvoteCount' in request\.resource\.data\)/);
  assert.match(rules, /!\('upvoteTimes' in request\.resource\.data\)/);
  assert.match(rules, /!\('downvotedBy' in request\.resource\.data\)/);
  assert.match(rules, /!\('downvoteCount' in request\.resource\.data\)/);
  const match = /match \/upvotes\/\{voterUid\} \{([\s\S]*?)\n\s*\}/.exec(rules);
  assert.ok(match, "reports/{id}/upvotes rule must exist");
  const block = match[1];
  assert.match(block, /request\.auth\.uid == voterUid/);
  assert.match(block, /allow write: if false;/);
});
