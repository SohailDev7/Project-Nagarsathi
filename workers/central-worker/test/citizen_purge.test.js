import assert from "node:assert/strict";
import test from "node:test";

import { createCitizenPurge, reportMediaUrls } from "../src/citizen_purge.js";

const NOW = Date.UTC(2026, 0, 1, 12);
const DOC_BASE = "projects/project/databases/(default)/documents";

function json(value, status = 200) {
  return new Response(JSON.stringify(value), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

function reportDoc(id, fields) {
  return { name: `${DOC_BASE}/reports/${id}`, fields };
}

function harness({
  queries = {},
  allReports = [],
  liked = [],
  downvoted = [],
  handles = [],
  liveAccounts = [],
  lookupFails = false,
} = {}) {
  const calls = {
    deleted: [],
    commits: [],
    markers: [],
    media: [],
    authDeletes: 0,
    lookups: 0,
  };

  const fetchImpl = async (url, init = {}) => {
    const method = init.method || "GET";
    const body = init.body ? JSON.parse(init.body) : null;

    if (url.includes("accounts:lookup")) {
      calls.lookups += 1;
      if (lookupFails) return new Response("boom", { status: 500 });
      return json({ users: liveAccounts.map((localId) => ({ localId })) });
    }
    if (url.includes("accounts:delete")) {
      calls.authDeletes += 1;
      return json({});
    }
    if (url.includes(":runQuery")) {
      const from = body?.structuredQuery?.from?.[0] || {};
      const filter = body?.structuredQuery?.where?.fieldFilter;
      if (!filter) return json(allReports.map((document) => ({ document })));
      const key = `${from.collectionId}:${filter.field.fieldPath}`;
      if (filter.op === "ARRAY_CONTAINS") {
        const rows =
          filter.field.fieldPath === "downvotedBy" ? downvoted : liked;
        return json(rows.map((document) => ({ document })));
      }
      const documents = queries[key] || [];
      return json(documents.map((document) => ({ document })));
    }
    if (url.includes(":commit")) {
      calls.commits.push(body);
      return json({});
    }
    if (url.includes(":listCollectionIds")) return json({ collectionIds: [] });
    if (method === "DELETE") {
      calls.deleted.push(url);
      return json({});
    }
    if (method === "PATCH") {
      calls.markers.push({ url, body });
      return json({});
    }
    if (method === "GET" && url.includes("/documents/")) {
      return json({ documents: [] });
    }
    return new Response("", { status: 404 });
  };

  const purge = createCitizenPurge({
    projectId: () => "project",
    accessToken: async () => "token",
    deleteMedia: async (_env, urls) => {
      calls.media.push(...urls);
      return urls.length;
    },
    fetch: fetchImpl,
    now: () => NOW,
    logger: { error() {} },
  });

  return { purge, calls };
}

test("reads every media field a report carries", () => {
  const urls = reportMediaUrls(
    reportDoc("r1", {
      photoUrls: {
        arrayValue: {
          values: [
            { stringValue: "https://res.cloudinary.com/demo/image/upload/report_r1_1.jpg" },
          ],
        },
      },
      photoThumbnails: { arrayValue: { values: [] } },
      videoUrl: { stringValue: "https://res.cloudinary.com/demo/video/upload/report_r1_2.mp4" },
      locationLabel: { stringValue: "Ward 5" },
    }),
  );
  assert.deepEqual(urls.sort(), [
    "https://res.cloudinary.com/demo/image/upload/report_r1_1.jpg",
    "https://res.cloudinary.com/demo/video/upload/report_r1_2.mp4",
  ]);
});

test("purges a citizen's reports, media, handles, profile and sign-in account", async () => {
  const report = reportDoc("r1", {
    reporterId: { stringValue: "citizen-1" },
    photoUrls: {
      arrayValue: {
        values: [{ stringValue: "https://res.cloudinary.com/demo/image/upload/report_r1_1.jpg" }],
      },
    },
  });
  const { purge, calls } = harness({
    queries: {
      "reports:reporterId": [report],
      "comments:authorId": [
        {
          name: `${DOC_BASE}/reports/r2/comments/c1`,
          fields: { authorId: { stringValue: "citizen-1" } },
        },
      ],
      "usernames:uid": [
        {
          name: `${DOC_BASE}/usernames/alice`,
          fields: { uid: { stringValue: "citizen-1" } },
        },
      ],
    },
    liked: [
      {
        name: `${DOC_BASE}/reports/r3`,
        fields: { likedBy: { arrayValue: { values: [{ stringValue: "citizen-1" }] } } },
      },
    ],
  });

  const result = await purge.purgeCitizenAccount({}, "citizen-1");

  assert.equal(result.deleted, true);
  assert.equal(result.reports, 1);
  assert.equal(result.comments, 1);
  assert.equal(result.likes, 1);
  assert.equal(result.media, 1);
  assert.equal(result.handles, 1);
  assert.equal(calls.authDeletes, 1);

  // The report, the comment, the handle, the profile tree and the public
  // profile are all gone; the report's own tree goes with the report.
  for (const suffix of [
    "/documents/reports/r1",
    "/documents/reports/r2/comments/c1",
    "/documents/usernames/alice",
    "/documents/users/citizen-1",
    "/documents/public_profiles/citizen-1",
  ]) {
    assert.ok(
      calls.deleted.some((url) => url.endsWith(suffix)),
      `expected a delete for ${suffix}`,
    );
  }

  // The like is removed in place, not by deleting the other citizen's report.
  assert.equal(calls.commits.length, 1);
  const likeWrite = calls.commits[0].writes[0].update;
  assert.equal(
    likeWrite.fields.likedBy.arrayValue.values?.length ?? 0,
    0,
  );
  // A legacy report with no stored count gets an explicit count of 0, not -1.
  assert.equal(likeWrite.fields.upvoteCount.integerValue, "0");
  assert.deepEqual(calls.commits[0].writes[0].updateMask.fieldPaths, [
    "likedBy",
    "upvoteCount",
  ]);
  assert.equal(
    calls.commits[0].writes.some(
      (write) =>
        write.delete === `${DOC_BASE}/reports/r3/upvotes/citizen-1`,
    ),
    true,
  );

  // The deletion marker keeps a still-valid token from recreating the profile.
  assert.equal(calls.markers.length, 1);
  assert.ok(calls.markers[0].url.includes("/documents/citizenDeletions/citizen-1"));
  assert.equal(
    calls.markers[0].body.fields.uid.stringValue,
    "citizen-1",
  );
});

test("sweeps only authors without a sign-in account", async () => {
  const { purge, calls } = harness({
    allReports: [
      reportDoc("r1", { reporterId: { stringValue: "citizen-1" } }),
      reportDoc("r2", { reporterId: { stringValue: "citizen-2" } }),
    ],
    liveAccounts: ["citizen-2"],
    queries: {
      "reports:reporterId": [reportDoc("r1", { reporterId: { stringValue: "citizen-1" } })],
    },
  });

  const result = await purge.purgeOrphanedCitizens({});

  assert.equal(result.checked, 2);
  assert.equal(result.purged, 1);
  // The sweep never deletes a sign-in account itself; it only clears content.
  assert.equal(calls.authDeletes, 0);
  assert.ok(calls.deleted.some((url) => url.endsWith("/documents/reports/r1")));
  assert.ok(!calls.deleted.some((url) => url.endsWith("/documents/reports/r2")));
});

test("purge removes the citizen's upvote row and decrements upvoteCount", async () => {
  const { purge, calls } = harness({
    liked: [
      {
        name: `${DOC_BASE}/reports/r3`,
        fields: {
          likedBy: {
            arrayValue: {
              values: [
                { stringValue: "citizen-1" },
                { stringValue: "other" },
              ],
            },
          },
          upvoteCount: { integerValue: "2" },
          upvoteTimes: {
            arrayValue: { values: [{ integerValue: String(NOW) }] },
          },
        },
      },
    ],
  });

  const result = await purge.purgeCitizenAccount({}, "citizen-1");
  assert.equal(result.likes, 1);

  const writes = calls.commits[0].writes;
  const update = writes[0].update;
  assert.deepEqual(
    update.fields.likedBy.arrayValue.values.map((entry) => entry.stringValue),
    ["other"],
  );
  assert.equal(update.fields.upvoteCount.integerValue, "1");
  assert.equal(
    writes.some(
      (write) =>
        write.delete === `${DOC_BASE}/reports/r3/upvotes/citizen-1`,
    ),
    true,
  );
});

test("purge keeps a legacy upvoteCount offset larger than likedBy", async () => {
  const { purge, calls } = harness({
    liked: [
      {
        name: `${DOC_BASE}/reports/r3`,
        updateTime: "2026-01-01T11:00:00.000Z",
        fields: {
          likedBy: {
            arrayValue: {
              values: [
                { stringValue: "citizen-1" },
                { stringValue: "other" },
              ],
            },
          },
          upvoteCount: { integerValue: "5" },
        },
      },
    ],
  });
  await purge.purgeCitizenAccount({}, "citizen-1");
  const write = calls.commits[0].writes[0];
  // One remaining supporter plus the legacy offset of three.
  assert.equal(write.update.fields.upvoteCount.integerValue, "4");
  assert.deepEqual(write.currentDocument, {
    updateTime: "2026-01-01T11:00:00.000Z",
  });
});

test("purge removes a downvote without touching upvote fields", async () => {
  const { purge, calls } = harness({
    downvoted: [
      {
        name: `${DOC_BASE}/reports/r4`,
        updateTime: "2026-01-01T11:00:00.000Z",
        fields: {
          likedBy: {
            arrayValue: { values: [{ stringValue: "other-up" }] },
          },
          upvoteCount: { integerValue: "4" },
          upvoteTimes: {
            arrayValue: { values: [{ integerValue: String(NOW) }] },
          },
          downvotedBy: {
            arrayValue: {
              values: [
                { stringValue: "citizen-1" },
                { stringValue: "other-down" },
              ],
            },
          },
          downvoteCount: { integerValue: "2" },
        },
      },
    ],
  });
  await purge.purgeCitizenAccount({}, "citizen-1");
  const writes = calls.commits[0].writes;
  const update = writes[0].update;
  assert.deepEqual(
    update.fields.downvotedBy.arrayValue.values.map(
      (entry) => entry.stringValue,
    ),
    ["other-down"],
  );
  assert.equal(update.fields.downvoteCount.integerValue, "1");
  assert.equal(update.fields.likedBy, undefined);
  assert.equal(update.fields.upvoteCount, undefined);
  assert.deepEqual(writes[0].updateMask.fieldPaths, [
    "downvotedBy",
    "downvoteCount",
  ]);
  assert.equal(
    writes.some(
      (write) =>
        write.delete === `${DOC_BASE}/reports/r4/upvotes/citizen-1`,
    ),
    true,
  );
});

test("purge repairs overlapping upvote and downvote entries in one report write", async () => {
  const report = {
    name: `${DOC_BASE}/reports/r5`,
    updateTime: "2026-01-01T11:00:00.000Z",
    fields: {
      likedBy: {
        arrayValue: {
          values: [
            { stringValue: "citizen-1" },
            { stringValue: "other-up" },
          ],
        },
      },
      upvoteCount: { integerValue: "5" },
      downvotedBy: {
        arrayValue: {
          values: [
            { stringValue: "citizen-1" },
            { stringValue: "other-down" },
          ],
        },
      },
      downvoteCount: { integerValue: "2" },
    },
  };
  const { purge, calls } = harness({ liked: [report], downvoted: [report] });
  await purge.purgeCitizenAccount({}, "citizen-1");
  const writes = calls.commits[0].writes;
  // One report update and one vote-row delete, even though both lists matched.
  assert.equal(writes.length, 2);
  const update = writes[0].update;
  assert.deepEqual(
    update.fields.likedBy.arrayValue.values.map((entry) => entry.stringValue),
    ["other-up"],
  );
  // Two remaining supporters plus the legacy offset of three.
  assert.equal(update.fields.upvoteCount.integerValue, "4");
  assert.deepEqual(
    update.fields.downvotedBy.arrayValue.values.map(
      (entry) => entry.stringValue,
    ),
    ["other-down"],
  );
  assert.equal(update.fields.downvoteCount.integerValue, "1");
  assert.deepEqual(writes[0].updateMask.fieldPaths, [
    "likedBy",
    "upvoteCount",
    "downvotedBy",
    "downvoteCount",
  ]);
  assert.equal(
    writes.filter((write) => write.delete).length,
    1,
  );
});

test("never purges anything when the account lookup fails", async () => {
  const { purge, calls } = harness({
    allReports: [reportDoc("r1", { reporterId: { stringValue: "citizen-1" } })],
    lookupFails: true,
  });

  const result = await purge.purgeOrphanedCitizens({});

  assert.equal(result.purged, 0);
  assert.equal(calls.deleted.length, 0);
});
