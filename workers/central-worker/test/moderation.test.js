import assert from "node:assert/strict";
import test from "node:test";

import { createModerationHandlers } from "../src/moderation.js";
import worker from "../src/index.js";

const NOW = Date.UTC(2026, 11, 21, 10, 0, 0);
const COMMITTED_AT = "2026-12-21T10:00:05.000Z";
const DOC_BASE =
  "projects/project/databases/(default)/documents";

// ─── Firestore value builders ───────────────────────────────────────────────

const str = (value) => ({ stringValue: String(value) });
const int = (value) => ({ integerValue: String(value) });
const bool = (value) => ({ booleanValue: Boolean(value) });
const ts = (value) => ({ timestampValue: new Date(value).toISOString() });
const arr = (values) => ({ arrayValue: { values } });
const strArr = (values) => arr(values.map(str));
const nullVal = () => ({ nullValue: null });

function reportFields(overrides = {}) {
  return {
    reporterId: str("owner-1"),
    userId: str("owner-1"),
    authorId: str("owner-1"),
    category: str("sanitation"),
    subcategory: str("waste"),
    desk: str("sanitation"),
    description: str("Garbage pile near the main gate."),
    ward: int(16),
    status: str("reported"),
    createdAt: ts("2026-12-20T09:00:00.000Z"),
    upvoteCount: int(0),
    likedBy: strArr([]),
    ...overrides,
  };
}

// ─── Mock D1 for the batch duplicate scan ───────────────────────────────────

function createMockScanD1() {
  const tables = {
    duplicate_scan_state: new Map(),
    duplicate_scan_items: new Map(),
    duplicate_scan_pairs: new Map(),
  };

  function run(sql, bindings) {
    const q = String(sql).replace(/\s+/g, " ").trim();
    if (q.startsWith("CREATE ")) return { success: true };
    if (q === "DELETE FROM duplicate_scan_items") {
      tables.duplicate_scan_items.clear();
      return { success: true };
    }
    if (q === "DELETE FROM duplicate_scan_pairs") {
      tables.duplicate_scan_pairs.clear();
      return { success: true };
    }
    if (q.startsWith("INSERT OR REPLACE INTO duplicate_scan_state")) {
      const [started_at, updated_at] = bindings;
      tables.duplicate_scan_state.set(1, {
        id: 1,
        status: "running",
        cursor: "",
        page_done: 0,
        pending: "[]",
        scanned: 0,
        pairs_found: 0,
        ai_checks: 0,
        provider: null,
        error: null,
        started_at,
        updated_at,
      });
      return { success: true };
    }
    if (q.startsWith("UPDATE duplicate_scan_state SET")) {
      const row = tables.duplicate_scan_state.get(1);
      const [
        status,
        cursor,
        page_done,
        pending,
        scanned,
        pairs_found,
        ai_checks,
        provider,
        error,
        updated_at,
      ] = bindings;
      if (row) {
        Object.assign(row, {
          status,
          cursor,
          page_done,
          pending,
          scanned,
          pairs_found,
          ai_checks,
          provider,
          error,
          updated_at,
        });
      }
      return { success: true };
    }
    if (q.startsWith("INSERT OR REPLACE INTO duplicate_scan_items")) {
      const [id, code, category, ward, place, description, created_at] = bindings;
      tables.duplicate_scan_items.set(id, {
        id,
        code,
        category,
        ward,
        place,
        description,
        created_at,
      });
      return { success: true };
    }
    if (q.startsWith("INSERT OR IGNORE INTO duplicate_scan_pairs")) {
      const [
        pair_id,
        id_a,
        code_a,
        desc_a,
        ward_a,
        created_a,
        id_b,
        code_b,
        desc_b,
        ward_b,
        created_b,
        category,
        confidence,
        reason,
        created_at,
      ] = bindings;
      if (tables.duplicate_scan_pairs.has(pair_id)) {
        return { success: true, meta: { changes: 0 } };
      }
      tables.duplicate_scan_pairs.set(pair_id, {
        pair_id,
        id_a,
        code_a,
        desc_a,
        ward_a,
        created_a,
        id_b,
        code_b,
        desc_b,
        ward_b,
        created_b,
        category,
        confidence,
        reason,
        status: "open",
        created_at,
      });
      return { success: true, meta: { changes: 1 } };
    }
    if (q.startsWith("UPDATE duplicate_scan_pairs SET status = ?")) {
      const [status, pair_id] = bindings;
      const row = tables.duplicate_scan_pairs.get(pair_id);
      if (row) row.status = status;
      return { success: true };
    }
    return { success: true };
  }

  function query(sql, bindings) {
    const q = String(sql).replace(/\s+/g, " ").trim();
    if (q === "SELECT * FROM duplicate_scan_state WHERE id = 1") {
      const row = tables.duplicate_scan_state.get(1);
      return row ? { ...row } : null;
    }
    if (
      q.startsWith(
        "SELECT COUNT(*) AS total FROM duplicate_scan_pairs WHERE status = ?",
      )
    ) {
      const [status] = bindings;
      let total = 0;
      for (const row of tables.duplicate_scan_pairs.values()) {
        if (row.status === status) total += 1;
      }
      return { total };
    }
    if (q.startsWith("SELECT * FROM duplicate_scan_items WHERE category = ?")) {
      const withWard = q.includes("ward = ?");
      const [category, excludeId, maybeWard, limit] = withWard
        ? bindings
        : [bindings[0], bindings[1], null, bindings[2]];
      return [...tables.duplicate_scan_items.values()]
        .filter(
          (row) =>
            row.category === category &&
            row.id !== excludeId &&
            (!withWard || row.ward === maybeWard || row.ward === null),
        )
        .sort((a, b) =>
          String(b.created_at).localeCompare(String(a.created_at)),
        )
        .slice(0, limit);
    }
    if (q.startsWith("SELECT * FROM duplicate_scan_pairs WHERE status = ?")) {
      const [status, limit] = bindings;
      return [...tables.duplicate_scan_pairs.values()]
        .filter((row) => row.status === status)
        .sort(
          (a, b) =>
            Number(b.confidence) - Number(a.confidence) ||
            Number(b.created_at) - Number(a.created_at),
        )
        .slice(0, limit);
    }
    return null;
  }

  return {
    tables,
    prepare(sql) {
      let bindings = [];
      const stmt = {
        bind(...args) {
          bindings = args;
          return stmt;
        },
        async first() {
          return query(sql, bindings);
        },
        async all() {
          const rows = query(sql, bindings);
          return { results: Array.isArray(rows) ? rows : [] };
        },
        async run() {
          return run(sql, bindings);
        },
      };
      return stmt;
    },
    async batch(statements) {
      for (const statement of statements) await statement.run();
    },
  };
}

// ─── Mock environment ───────────────────────────────────────────────────────

function fixture({
  docs = {},
  aiMatches = [],
  aiStatus = 200,
  aiProvider = "gemini",
  aiErrorBody = null,
  commitStatus = 200,
  envOverrides = {},
  users = {},
  mediaFail = false,
} = {}) {
  const store = new Map();
  for (const [path, entry] of Object.entries(docs)) {
    const fields = entry.fields || entry;
    store.set(`${DOC_BASE}/${path}`, {
      name: `${DOC_BASE}/${path}`,
      fields,
      updateTime: entry.updateTime || "2026-12-21T09:00:00.000Z",
    });
  }

  const commits = [];
  const emails = [];
  const aiRequests = [];
  const mediaDeleted = [];
  let updateCounter = 0;

  const headers = (init) => {
    const value = init?.headers || {};
    if (typeof value.get === "function") return value.get("Authorization") || "";
    return value.Authorization || value.authorization || "";
  };

  const fetchImpl = (url, init = {}) => {
    const method = init.method || "GET";
    const auth = headers(init);

    if (url.includes("accounts:lookup")) {
      const body = JSON.parse(init.body || "{}");
      if (body.idToken) {
        const account = users[body.idToken];
        if (!account) {
          return Promise.resolve(Response.json({ error: "INVALID" }, { status: 400 }));
        }
        return Promise.resolve(Response.json({ users: [account] }));
      }
      if (body.localId) {
        return Promise.resolve(Response.json({ users: [] }));
      }
      return Promise.resolve(Response.json({ users: [] }));
    }

    if (url.endsWith("/duplicate-candidates")) {
      const body = JSON.parse(init.body || "{}");
      aiRequests.push({ url, init, body, auth });
      if (aiStatus !== 200) {
        return Promise.resolve(
          Response.json(aiErrorBody ?? { error: "AI failed." }, { status: aiStatus }),
        );
      }
      return Promise.resolve(
        Response.json({ matches: aiMatches, provider: aiProvider }),
      );
    }

    if (url.includes(":runQuery")) {
      const body = JSON.parse(init.body || "{}");
      const collectionId = body?.structuredQuery?.from?.[0]?.collectionId;
      const limit = body?.structuredQuery?.limit || 200;
      const rows = [...store.values()]
        .filter((doc) =>
          doc.name.startsWith(`${DOC_BASE}/${collectionId}/`) &&
          !doc.name.slice(`${DOC_BASE}/${collectionId}/`.length).includes("/"),
        )
        .sort((a, b) => {
          const left = Date.parse(a.fields?.createdAt?.timestampValue || "");
          const right = Date.parse(b.fields?.createdAt?.timestampValue || "");
          return right - left;
        })
        .slice(0, limit)
        .map((document) => ({ document }));
      return Promise.resolve(Response.json(rows));
    }

    if (url.includes(":commit")) {
      const body = JSON.parse(init.body || "{}");
      commits.push(body);
      if (commitStatus !== 200) {
        return Promise.resolve(
          Response.json(
            { error: { status: "FAILED_PRECONDITION" } },
            { status: commitStatus },
          ),
        );
      }
      updateCounter += 1;
      const stamp = new Date(NOW + updateCounter * 1000).toISOString();
      for (const write of body.writes || []) {
        if (write.delete) {
          store.delete(write.delete);
          continue;
        }
        const name = write.update?.name;
        if (!name) continue;
        const existing = store.get(name);
        store.set(name, {
          name,
          fields: { ...(existing?.fields || {}), ...(write.update.fields || {}) },
          updateTime: stamp,
        });
      }
      return Promise.resolve(
        Response.json({
          writeResults: (body.writes || []).map(() => ({ updateTime: COMMITTED_AT })),
        }),
      );
    }

    if (url.includes("/documents/")) {
      const path = decodeURIComponent(url.split("/documents/")[1].split("?")[0]);
      const full = path.startsWith("projects/") ? path : `${DOC_BASE}/${path}`;
      const isList =
        method === "GET" &&
        (url.includes("pageSize") || url.split("?")[0].endsWith("/comments"));
      if (isList) {
        const prefix = `${full}/`;
        const documents = [...store.values()].filter(
          (doc) =>
            doc.name.startsWith(prefix) &&
            !doc.name.slice(prefix.length).includes("/"),
        );
        return Promise.resolve(
          Response.json({
            documents: documents.map((doc) => ({
              name: doc.name,
              fields: doc.fields,
              updateTime: doc.updateTime,
            })),
          }),
        );
      }
      const doc = store.get(full);
      if (!doc) return Promise.resolve(new Response("", { status: 404 }));
      return Promise.resolve(Response.json(doc));
    }

    if (url.includes("gmail.example")) {
      emails.push(JSON.parse(init.body || "{}"));
      return Promise.resolve(Response.json({ sent: true }));
    }

    return Promise.resolve(new Response("", { status: 404 }));
  };

  const handlers = createModerationHandlers({
    projectId: () => "project",
    accessToken: async () => "access-token",
    fetch: fetchImpl,
    now: () => NOW,
    logger: { error() {} },
    sendEmail: async (env, message) => {
      emails.push({ ...message, viaHandler: true });
      return true;
    },
    deleteMedia: async (env, urls) => {
      if (mediaFail) throw new Error("cloudinary-delete-failed");
      mediaDeleted.push([...urls]);
      return urls.length;
    },
    superAdminEmails: new Set(["admin@nagarsathi.app"]),
  });

  const db = createMockScanD1();
  const env = {
    MODERATION_WORKER_URL: "https://moderation.test",
    GMAIL_MAIL_ENDPOINT: "https://gmail.example/send",
    GMAIL_MAIL_SECRET: "mail-secret",
    DB: db,
    ...envOverrides,
  };

  return { ...handlers, env, db, store, commits, emails, aiRequests, mediaDeleted };
}

function request(body, { token = "staff-token" } = {}) {
  const headers = { "Content-Type": "application/json" };
  if (token) headers.Authorization = `Bearer ${token}`;
  return new Request("https://worker.test/moderation", {
    method: "POST",
    headers,
    body: JSON.stringify(body),
  });
}

const USERS = {
  "staff-token": { localId: "admin-1", email: "admin@nagarsathi.app" },
  "owner-token": { localId: "owner-1", email: "owner@example.com" },
  "other-token": { localId: "other-1", email: "other@example.com" },
};

const DOC_NAME = (path) => `${DOC_BASE}/${path}`;
const writeFor = (commit, path) =>
  commit.writes.find((write) => write.update?.name === DOC_NAME(path));

test("the central worker routes moderation requests", async () => {
  const response = await worker.fetch(
    new Request("https://otp.test/moderation/flag-spam", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ reportId: "rep_1", reason: "spam" }),
    }),
    {},
  );
  assert.equal(response.status, 500);
  assert.match((await response.json()).error, /not configured/i);
});

// ─── Batch duplicate scan ───────────────────────────────────────────────────

test("batch duplicate scan pre-filters, asks the AI and lists pairs", async () => {
  const f = fixture({
    users: USERS,
    docs: {
      "reports/rep_1": reportFields({
        description: str("Overflowing dumpster outside the ward office."),
        locationLabel: str("Ward office gate"),
        createdAt: ts("2026-12-18T09:00:00.000Z"),
      }),
      "reports/rep_2": reportFields({
        description: str("Garbage bin overflowing by the ward office gate."),
        locationLabel: str("Ward office gate"),
        createdAt: ts("2026-12-19T09:00:00.000Z"),
      }),
      "reports/rep_3": reportFields({
        subcategory: str("streetlight"),
        description: str("Street light not working on the corner."),
        createdAt: ts("2026-12-20T09:00:00.000Z"),
      }),
    },
    aiMatches: [
      { id: "rep_1", confidence: 0.87, reason: "Same overflowing bin." },
    ],
  });

  const start = await f.startDuplicateScan(request({}), f.env);
  assert.equal(start.status, 200);
  assert.equal((await start.json()).scan.status, "running");

  const step = await f.stepDuplicateScan(request({}), f.env);
  assert.equal(step.status, 200);
  const result = await step.json();
  assert.equal(result.scan.status, "done");
  assert.equal(result.scan.scanned, 3);
  assert.equal(result.scan.pairsFound, 1);
  assert.equal(f.aiRequests.length, 1);
  assert.equal(f.aiRequests[0].body.target.id, "rep_2");
  assert.deepEqual(
    f.aiRequests[0].body.candidates.map((candidate) => candidate.id),
    ["rep_1"],
  );

  const listed = await f
    .duplicateScanStatus(request({}), f.env)
    .then((response) => response.json());
  assert.equal(listed.pairs.length, 1);
  assert.equal(listed.openCount, 1);
  assert.equal(listed.pairs[0].reportA.reportId, "rep_1");
  assert.equal(listed.pairs[0].reportB.reportId, "rep_2");
  assert.equal(listed.pairs[0].confidence, 0.87);

  const resolved = await f.resolveDuplicatePair(
    request({ pairId: "rep_1|rep_2", outcome: "dismissed" }),
    f.env,
  );
  assert.equal(resolved.status, 200);
  const after = await f
    .duplicateScanStatus(request({}), f.env)
    .then((response) => response.json());
  assert.equal(after.pairs.length, 0);
  assert.equal(after.openCount, 0);
});

// ─── Auth guards ────────────────────────────────────────────────────────────

test("moderation routes refuse callers without a session or staff role", async () => {
  const f = fixture({
    docs: { "reports/rep_1": reportFields() },
    users: USERS,
  });

  const missing = await f.flagReport(request({ reportId: "rep_1", reason: "spam" }, { token: "" }), f.env);
  assert.equal(missing.status, 401);

  const citizen = await f.flagReport(request({ reportId: "rep_1", reason: "spam" }, { token: "other-token" }), f.env);
  assert.equal(citizen.status, 403);

  const duplicate = await f.findDuplicateCandidates(request({ reportId: "rep_1" }, { token: "other-token" }), f.env);
  assert.equal(duplicate.status, 403);
  assert.equal(f.commits.length, 0);
});

// ─── AI duplicate candidates ────────────────────────────────────────────────

test("duplicate candidates asks the AI provider and keeps only valid, confident matches", async () => {
  const f = fixture({
    users: USERS,
    docs: {
      "reports/rep_1": reportFields({
        description: str("Overflowing dumpster outside the ward office."),
      }),
      "reports/rep_2": reportFields({
        description: str("Garbage bin overflowing by the ward office gate."),
        upvoteCount: int(4),
        likedBy: strArr(["a", "b"]),
        createdAt: ts("2026-12-19T09:00:00.000Z"),
      }),
      "reports/rep_3": reportFields({
        subcategory: str("streetlight"),
        description: str("Street light not working on the corner."),
      }),
      "reports/rep_4": reportFields({
        description: str("Hidden duplicate that must not be suggested."),
        hidden: bool(true),
      }),
    },
    aiMatches: [
      { id: "rep_2", confidence: 0.87, reason: "Same overflowing bin at the ward office." },
      { id: "rep_4", confidence: 0.95, reason: "Hidden report should be ignored." },
      { id: "rep_3", confidence: 0.3, reason: "Different issue." },
      { id: "rep_999", confidence: 0.99, reason: "Not a real candidate." },
    ],
  });

  const response = await f.findDuplicateCandidates(request({ reportId: "rep_1" }), f.env);
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.provider, "gemini");
  assert.equal(payload.candidatesChecked, 2);
  assert.equal(payload.matches.length, 1);
  assert.equal(payload.matches[0].reportId, "rep_2");
  assert.equal(payload.matches[0].confidence, 0.87);
  assert.equal(payload.matches[0].upvoteCount, 4);
  assert.equal(payload.matches[0].likeCount, 2);
  assert.match(payload.matches[0].reason, /overflowing bin/i);

  assert.equal(f.aiRequests.length, 1);
  const aiCall = f.aiRequests[0];
  assert.equal(aiCall.url, "https://moderation.test/duplicate-candidates");
  assert.equal(aiCall.auth, "Bearer staff-token");
  assert.equal(aiCall.body.target.id, "rep_1");
  assert.match(aiCall.body.target.description, /Overflowing dumpster outside the ward office/);
  const sent = aiCall.body.candidates;
  assert.equal(sent.length, 2);
  assert.match(JSON.stringify(sent), /Garbage bin overflowing/);
  assert.doesNotMatch(JSON.stringify(aiCall.body), /Hidden duplicate that must not be suggested/);
});

test("duplicate candidates reports an unconfigured AI worker as unconfigured", async () => {
  const f = fixture({
    users: USERS,
    docs: {
      "reports/rep_1": reportFields(),
      "reports/rep_2": reportFields({ description: str("Another report.") }),
    },
    aiStatus: 503,
    aiErrorBody: { error: "Missing key.", code: "unconfigured" },
  });
  const response = await f.findDuplicateCandidates(request({ reportId: "rep_1" }), f.env);
  assert.equal(response.status, 503);
  assert.equal((await response.json()).code, "unconfigured");
});

test("duplicate candidates returns unavailable when the AI worker fails", async () => {
  const f = fixture({
    users: USERS,
    docs: {
      "reports/rep_1": reportFields(),
      "reports/rep_2": reportFields({ description: str("Another report.") }),
    },
    aiStatus: 502,
    aiErrorBody: { error: "AI failed.", code: "unavailable" },
  });
  const response = await f.findDuplicateCandidates(request({ reportId: "rep_1" }), f.env);
  assert.equal(response.status, 502);
  assert.equal((await response.json()).code, "unavailable");
});

// ─── Merge duplicates ───────────────────────────────────────────────────────

test("merging a duplicate adds upvotes, subscribers and comments to the primary report", async () => {
  const f = fixture({
    users: USERS,
    docs: {
      "reports/rep_1": reportFields({
        upvoteCount: int(3),
        likedBy: strArr(["u1", "u2"]),
        trackingCode: str("NS-AAAAAA"),
      }),
      "reports/rep_2": reportFields({
        upvoteCount: int(2),
        likedBy: strArr(["u2", "u3"]),
        description: str("Duplicate garbage report."),
        trackingCode: str("NS-BBBBBB"),
      }),
      "reports/rep_2/comments/c1": {
        body: str("First comment on duplicate."),
        authorId: str("u1"),
        reportId: str("rep_2"),
        createdAt: ts("2026-12-20T10:00:00.000Z"),
      },
      "reports/rep_2/comments/c2": {
        body: str("Second comment on duplicate."),
        authorId: str("u2"),
        reportId: str("rep_2"),
        createdAt: ts("2026-12-20T11:00:00.000Z"),
      },
    },
  });

  const response = await f.mergeDuplicate(
    request({ primaryReportId: "rep_1", duplicateReportId: "rep_2" }),
    f.env,
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.merged, true);
  assert.equal(payload.primary.trackingCode, "NS-AAAAAA");
  assert.equal(payload.primary.upvoteCount, 5);
  assert.equal(payload.primary.subscriberCount, 3);
  assert.equal(payload.primary.commentsMerged, 2);
  assert.equal(payload.duplicate.mergedInto, "rep_1");

  assert.equal(f.commits.length, 1);
  const writes = f.commits[0].writes;

  const primaryWrite = writeFor(f.commits[0], "reports/rep_1");
  assert.equal(primaryWrite.update.fields.upvoteCount.integerValue, "5");
  assert.deepEqual(
    primaryWrite.update.fields.likedBy.arrayValue.values.map((v) => v.stringValue),
    ["u1", "u2", "u3"],
  );
  assert.deepEqual(
    primaryWrite.update.fields.mergedReportIds.arrayValue.values.map((v) => v.stringValue),
    ["rep_2"],
  );
  assert.deepEqual(primaryWrite.updateMask.fieldPaths, [
    "upvoteCount",
    "likedBy",
    "mergedReportIds",
    "updatedAt",
  ]);

  const duplicateWrite = writeFor(f.commits[0], "reports/rep_2");
  assert.equal(duplicateWrite.update.fields.mergedInto.stringValue, "rep_1");
  assert.equal(duplicateWrite.update.fields.mergedIntoCode.stringValue, "NS-AAAAAA");
  assert.equal(duplicateWrite.update.fields.hidden.booleanValue, true);
  assert.equal(duplicateWrite.update.fields.moderationStatus.stringValue, "merged");

  const newComments = writes.filter(
    (write) =>
      write.update?.name?.includes("/reports/rep_1/comments/merge_"),
  );
  assert.equal(newComments.length, 2);
  const bodies = newComments
    .map((write) => write.update.fields.body.stringValue)
    .sort();
  assert.deepEqual(bodies, [
    "First comment on duplicate.",
    "Second comment on duplicate.",
  ]);
  for (const write of newComments) {
    assert.equal(write.update.fields.reportId.stringValue, "rep_1");
    assert.equal(write.update.fields.mergedFromReportId.stringValue, "rep_2");
  }

  const deletes = writes.filter((write) => typeof write.delete === "string");
  assert.equal(deletes.length, 2);
  assert.ok(deletes.every((write) => write.delete.includes("/reports/rep_2/comments/")));

  const audit = writes.find((write) => write.update?.name?.includes("/moderation_logs/"));
  assert.equal(audit.update.fields.action.stringValue, "merge_duplicate");
  assert.equal(audit.update.fields.primaryReportId.stringValue, "rep_1");
  assert.equal(audit.update.fields.duplicateReportId.stringValue, "rep_2");
});

test("duplicate fallback counts likes as upvotes when no explicit count is stored", async () => {
  const f = fixture({
    users: USERS,
    docs: {
      "reports/rep_1": reportFields({ likedBy: strArr(["u1"]) }),
      "reports/rep_2": reportFields({ likedBy: strArr(["u2", "u3"]) }),
    },
  });
  const response = await f.mergeDuplicate(
    request({ primaryReportId: "rep_1", duplicateReportId: "rep_2" }),
    f.env,
  );
  assert.equal(response.status, 200);
  assert.equal((await response.json()).primary.upvoteCount, 3);
});

test("merging refuses the same report, a merged duplicate and a hidden primary", async () => {
  const f = fixture({
    users: USERS,
    docs: {
      "reports/rep_1": reportFields(),
      "reports/rep_2": reportFields({ mergedInto: str("rep_1") }),
      "reports/rep_3": reportFields({ hidden: bool(true), moderationStatus: str("flagged") }),
    },
  });

  const same = await f.mergeDuplicate(
    request({ primaryReportId: "rep_1", duplicateReportId: "rep_1" }),
    f.env,
  );
  assert.equal(same.status, 400);

  const already = await f.mergeDuplicate(
    request({ primaryReportId: "rep_1", duplicateReportId: "rep_2" }),
    f.env,
  );
  assert.equal(already.status, 409);
  assert.equal((await already.json()).code, "already_merged");

  const hiddenPrimary = await f.mergeDuplicate(
    request({ primaryReportId: "rep_3", duplicateReportId: "rep_1" }),
    f.env,
  );
  assert.equal(hiddenPrimary.status, 409);
  assert.equal(f.commits.length, 0);
});

test("a merge conflict answers 409 instead of overwriting a concurrent change", async () => {
  const f = fixture({
    users: USERS,
    docs: {
      "reports/rep_1": reportFields(),
      "reports/rep_2": reportFields(),
    },
    commitStatus: 400,
  });
  const response = await f.mergeDuplicate(
    request({ primaryReportId: "rep_1", duplicateReportId: "rep_2" }),
    f.env,
  );
  assert.equal(response.status, 409);
  assert.equal((await response.json()).code, "conflict");
});

// ─── Flag spam / false / abusive ────────────────────────────────────────────

test("flagging a report hides it at once and sends an in-app warning plus email", async () => {
  const f = fixture({
    users: USERS,
    docs: {
      "reports/rep_1": reportFields({
        contactEmail: str("owner@example.com"),
        trackingCode: str("NS-AAAAAA"),
      }),
    },
  });

  const response = await f.flagReport(
    request({ reportId: "rep_1", reason: "spam", note: "Repeated junk post" }),
    f.env,
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.flagged, true);
  assert.equal(payload.hidden, true);
  assert.equal(payload.warning.inApp, true);
  assert.equal(payload.warning.email, "sent");

  assert.equal(f.commits.length, 1);
  const reportWrite = writeFor(f.commits[0], "reports/rep_1");
  assert.equal(reportWrite.update.fields.hidden.booleanValue, true);
  assert.equal(reportWrite.update.fields.moderationStatus.stringValue, "flagged");
  assert.equal(reportWrite.update.fields.moderationReason.stringValue, "spam");
  assert.equal(reportWrite.update.fields.moderationNote.stringValue, "Repeated junk post");
  const notificationId = reportWrite.update.fields.moderationNotificationId.stringValue;

  const noticeWrite = writeFor(
    f.commits[0],
    `users/owner-1/notifications/${notificationId}`,
  );
  assert.equal(noticeWrite.update.fields.type.stringValue, "moderation_warning");
  assert.equal(noticeWrite.update.fields.reportId.stringValue, "rep_1");
  assert.equal(noticeWrite.update.fields.canDispute.booleanValue, true);
  assert.equal(noticeWrite.update.fields.disputeStatus.stringValue, "none");
  assert.match(noticeWrite.update.fields.title.stringValue, /NS-AAAAAA/);

  const audit = f.commits[0].writes.find(
    (write) => write.update?.name?.includes("/moderation_logs/"),
  );
  assert.equal(audit.update.fields.action.stringValue, "flag_report");

  assert.equal(f.emails.length, 1);
  assert.equal(f.emails[0].to, "owner@example.com");
  assert.match(f.emails[0].subject, /flagged as spam/i);
  assert.match(f.emails[0].text, /Dispute/);
});

test("the warning email is skipped when the author has no saved email", async () => {
  const f = fixture({
    users: USERS,
    docs: { "reports/rep_1": reportFields() },
  });
  const response = await f.flagReport(
    request({ reportId: "rep_1", reason: "false" }),
    f.env,
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.warning.inApp, true);
  assert.equal(payload.warning.email, "skipped");
  assert.equal(f.emails.length, 0);
});

test("flagging twice is idempotent and does not send a second warning", async () => {
  const f = fixture({
    users: USERS,
    docs: {
      "reports/rep_1": reportFields({
        contactEmail: str("owner@example.com"),
        hidden: bool(true),
        moderationStatus: str("flagged"),
        moderationReason: str("spam"),
      }),
    },
  });
  const response = await f.flagReport(
    request({ reportId: "rep_1", reason: "spam" }),
    f.env,
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.alreadyFlagged, true);
  assert.equal(f.commits.length, 0);
  assert.equal(f.emails.length, 0);
});

test("flagging refuses an invalid reason and a merged duplicate", async () => {
  const f = fixture({
    users: USERS,
    docs: {
      "reports/rep_1": reportFields(),
      "reports/rep_2": reportFields({ mergedInto: str("rep_1") }),
    },
  });
  const badReason = await f.flagReport(
    request({ reportId: "rep_1", reason: "rude" }),
    f.env,
  );
  assert.equal(badReason.status, 400);

  const merged = await f.flagReport(
    request({ reportId: "rep_2", reason: "spam" }),
    f.env,
  );
  assert.equal(merged.status, 409);
  assert.equal(f.commits.length, 0);
});

// ─── Dispute flow ───────────────────────────────────────────────────────────

test("the flagged author can dispute the decision and the notice becomes pending", async () => {
  const f = fixture({
    users: USERS,
    docs: {
      "reports/rep_1": reportFields({
        hidden: bool(true),
        moderationStatus: str("flagged"),
        moderationReason: str("spam"),
        moderationNotificationId: str("moderation_rep_1_100"),
      }),
      "users/owner-1/notifications/moderation_rep_1_100": {
        title: str("Report NS-AAAAAA was hidden"),
        body: str("Flagged as spam."),
        type: str("moderation_warning"),
        reportId: str("rep_1"),
        canDispute: bool(true),
        disputeStatus: str("none"),
        read: bool(false),
      },
    },
  });

  const response = await f.disputeFlag(
    request({ reportId: "rep_1", message: "This is a real civic issue." }, { token: "owner-token" }),
    f.env,
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.disputed, true);
  assert.equal(payload.status, "pending");

  const reportWrite = writeFor(f.commits[0], "reports/rep_1");
  assert.equal(reportWrite.update.fields.disputeStatus.stringValue, "pending");
  assert.equal(
    reportWrite.update.fields.disputeMessage.stringValue,
    "This is a real civic issue.",
  );

  const noticeWrite = writeFor(
    f.commits[0],
    "users/owner-1/notifications/moderation_rep_1_100",
  );
  assert.equal(noticeWrite.update.fields.disputeStatus.stringValue, "pending");

  const audit = f.commits[0].writes.find(
    (write) => write.update?.name?.includes("/moderation_logs/"),
  );
  assert.equal(audit.update.fields.action.stringValue, "dispute_flag");
});

test("another citizen cannot dispute a flag, and a second dispute is idempotent", async () => {
  const f = fixture({
    users: USERS,
    docs: {
      "reports/rep_1": reportFields({
        hidden: bool(true),
        moderationStatus: str("flagged"),
        disputeStatus: str("pending"),
      }),
    },
  });

  const other = await f.disputeFlag(
    request({ reportId: "rep_1" }, { token: "other-token" }),
    f.env,
  );
  assert.equal(other.status, 403);

  const again = await f.disputeFlag(
    request({ reportId: "rep_1" }, { token: "owner-token" }),
    f.env,
  );
  assert.equal(again.status, 200);
  assert.equal((await again.json()).alreadyPending, true);
  assert.equal(f.commits.length, 0);
});

test("an admin can restore a flagged report after a dispute", async () => {
  const f = fixture({
    users: USERS,
    docs: {
      "reports/rep_1": reportFields({
        hidden: bool(true),
        moderationStatus: str("flagged"),
        disputeStatus: str("pending"),
        moderationNotificationId: str("moderation_rep_1_100"),
      }),
    },
  });

  const response = await f.resolveDispute(
    request({
      reportId: "rep_1",
      decision: "restore",
      reason: "valid_report",
      note: "Photo shows a real issue.",
    }),
    f.env,
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.decision, "restore");
  assert.equal(payload.hidden, false);
  assert.equal(payload.disputeStatus, "resolved");

  const reportWrite = writeFor(f.commits[0], "reports/rep_1");
  assert.equal(reportWrite.update.fields.hidden.booleanValue, false);
  assert.equal(reportWrite.update.fields.moderationStatus.stringValue, "restored");
  assert.equal(reportWrite.update.fields.disputeStatus.stringValue, "resolved");

  const resultNotices = f.commits[0].writes.filter(
    (write) =>
      write.update?.name?.includes("/users/owner-1/notifications/moderation_result_"),
  );
  assert.equal(resultNotices.length, 1);
  assert.match(resultNotices[0].update.fields.title.stringValue, /restored/i);
});

test("upheld flags stay hidden and the author is told the outcome", async () => {
  const f = fixture({
    users: USERS,
    docs: {
      "reports/rep_1": reportFields({
        hidden: bool(true),
        moderationStatus: str("flagged"),
        disputeStatus: str("pending"),
      }),
    },
  });
  const response = await f.resolveDispute(
    request({ reportId: "rep_1", decision: "uphold", reason: "still_spam" }),
    f.env,
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.hidden, true);
  assert.equal(payload.disputeStatus, "upheld");

  const reportWrite = writeFor(f.commits[0], "reports/rep_1");
  assert.equal(reportWrite.update.fields.hidden.booleanValue, true);
  assert.equal(reportWrite.update.fields.disputeStatus.stringValue, "upheld");
});

test("a citizen cannot resolve a dispute", async () => {
  const f = fixture({
    users: USERS,
    docs: {
      "reports/rep_1": reportFields({
        hidden: bool(true),
        moderationStatus: str("flagged"),
      }),
    },
  });
  const response = await f.resolveDispute(
    request({ reportId: "rep_1", decision: "restore", reason: "valid_report" }, { token: "owner-token" }),
    f.env,
  );
  assert.equal(response.status, 403);
  assert.equal(f.commits.length, 0);
});

// ─── 7-day hold, reminders, auto-delete ─────────────────────────────────────

test("a flag starts a 7-day hold and the notice shows the delete date", async () => {
  const f = fixture({
    users: USERS,
    docs: {
      "reports/rep_1": reportFields({
        contactEmail: str("owner@example.com"),
        trackingCode: str("NS-AAAAAA"),
      }),
    },
  });
  const response = await f.flagReport(
    request({ reportId: "rep_1", reason: "spam", note: "Junk" }),
    f.env,
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.holdDays, 7);
  const holdUntil = Date.parse(payload.holdUntil);
  assert.equal(holdUntil, NOW + 7 * 24 * 60 * 60 * 1000);

  const reportWrite = writeFor(f.commits[0], "reports/rep_1");
  assert.equal(Date.parse(reportWrite.update.fields.holdUntil.timestampValue), holdUntil);
  assert.equal(reportWrite.update.fields.holdReminderSent.booleanValue, false);

  const notificationId = reportWrite.update.fields.moderationNotificationId.stringValue;
  const notice = writeFor(
    f.commits[0],
    `users/owner-1/notifications/${notificationId}`,
  );
  assert.match(notice.update.fields.body.stringValue, /deleted on/);
  assert.match(f.emails[0].text, /deleted on/);
});

test("the hold sweep reminds at day 6 and deletes at day 7", async () => {
  const DAY = 24 * 60 * 60 * 1000;
  const f = fixture({
    users: USERS,
    docs: {
      "reports/rep_1": reportFields({
        contactEmail: str("owner@example.com"),
        trackingCode: str("NS-AAAAAA"),
        hidden: bool(true),
        moderationStatus: str("flagged"),
        moderationReason: str("spam"),
        holdUntil: ts(NOW + 12 * 60 * 60 * 1000),
        holdReminderSent: bool(false),
      }),
      "reports/rep_1/comments/c1": {
        body: str("A comment."),
        createdAt: ts("2026-12-20T10:00:00.000Z"),
      },
      "reports/rep_2": reportFields({
        hidden: bool(true),
        moderationStatus: str("flagged"),
        moderationReason: str("spam"),
        holdUntil: ts(NOW - 1000),
      }),
      "reports/rep_3": reportFields({
        hidden: bool(true),
        moderationStatus: str("flagged"),
        moderationReason: str("spam"),
        disputeStatus: str("pending"),
        holdUntil: ts(NOW - 1000),
      }),
      "reports/rep_4": reportFields({
        status: str("cancelled"),
        hidden: bool(true),
        moderationStatus: str("flagged"),
        holdUntil: ts(NOW + DAY * 3),
      }),
    },
  });

  const summary = await f.processHolds(f.env);
  assert.equal(summary.reminded, 1);
  assert.equal(summary.deleted, 1);
  assert.equal(summary.cancelled, 1);

  assert.ok(!f.store.has(DOC_NAME("reports/rep_2")));
  assert.ok(f.store.has(DOC_NAME("reports/rep_3")));
  assert.ok(f.store.has(DOC_NAME("reports/rep_1")));
  assert.ok(f.store.has(DOC_NAME("reports/rep_1/comments/c1")));

  const reminder = f.commits.find((commit) =>
    commit.writes.some(
      (write) =>
        write.update?.name?.includes("/moderation_reminder_rep_1_") ?? false,
    ),
  );
  assert.ok(reminder);
  const notice = reminder.writes.find((write) =>
    write.update?.name?.includes("/moderation_reminder_rep_1_"),
  );
  assert.equal(notice.update.fields.canDispute.booleanValue, true);
  assert.match(notice.update.fields.title.stringValue, /deleted in 1 day/);
  assert.ok(f.emails.some((mail) => /deleted tomorrow/.test(mail.subject)));
});

test("auto-delete removes Cloudinary media before deleting the report", async () => {
  const photo = "https://res.cloudinary.com/demo/image/upload/v1/report_rep_1_1.jpg";
  const voice =
    "https://res.cloudinary.com/demo/video/upload/v1/report_rep_1_2.mp3";
  const f = fixture({
    users: USERS,
    docs: {
      "reports/rep_1": reportFields({
        hidden: bool(true),
        moderationStatus: str("flagged"),
        moderationReason: str("spam"),
        holdUntil: ts(NOW - 1000),
        photoUrls: strArr([photo]),
        photoThumbnails: strArr([photo]),
        voiceNoteUrl: str(voice),
      }),
    },
  });

  const summary = await f.processHolds(f.env);
  assert.equal(summary.deleted, 1);
  assert.equal(summary.media, 2);
  assert.equal(f.mediaDeleted.length, 1);
  assert.deepEqual(f.mediaDeleted[0].sort(), [photo, voice].sort());
  assert.ok(!f.store.has(DOC_NAME("reports/rep_1")));

  const audit = f.commits[0].writes.find((write) =>
    write.update?.name?.includes("/moderation_logs/"),
  );
  assert.equal(audit.update.fields.action.stringValue, "auto_delete_report");
  assert.equal(audit.update.fields.mediaCount.stringValue, "2");
});

test("auto-delete keeps the report for a retry when media delete fails", async () => {
  const f = fixture({
    users: USERS,
    mediaFail: true,
    docs: {
      "reports/rep_1": reportFields({
        hidden: bool(true),
        moderationStatus: str("flagged"),
        moderationReason: str("spam"),
        holdUntil: ts(NOW - 1000),
        photoUrls: strArr([
          "https://res.cloudinary.com/demo/image/upload/v1/report_rep_1_1.jpg",
        ]),
      }),
    },
  });

  const summary = await f.processHolds(f.env);
  assert.equal(summary.deleted, 0);
  assert.equal(summary.media, 0);
  assert.ok(f.store.has(DOC_NAME("reports/rep_1")));
  assert.equal(f.commits.length, 0);
});

// ─── Dispute rounds, appeal and decision reasons ────────────────────────────

test("a dispute needs a reason and an upheld flag gets one appeal", async () => {
  const f = fixture({
    users: USERS,
    docs: {
      "reports/rep_1": reportFields({
        hidden: bool(true),
        moderationStatus: str("flagged"),
        moderationReason: str("spam"),
        moderationFlaggedAt: ts(NOW - 1000),
        holdUntil: ts(NOW + 1000),
        disputeRound: int(0),
      }),
      "reports/rep_2": reportFields({
        hidden: bool(true),
        moderationStatus: str("flagged"),
        moderationReason: str("spam"),
      }),
    },
  });

  const bad = await f.disputeFlag(
    request({ reportId: "rep_1", reason: "boring" }, { token: "owner-token" }),
    f.env,
  );
  assert.equal(bad.status, 400);

  const first = await f.disputeFlag(
    request(
      { reportId: "rep_1", reason: "wrong_photo", message: "Wrong picture." },
      { token: "owner-token" },
    ),
    f.env,
  );
  assert.equal(first.status, 200);
  assert.equal((await first.json()).round, 1);
  const firstWrite = writeFor(f.commits[0], "reports/rep_1");
  assert.equal(firstWrite.update.fields.disputeReason.stringValue, "wrong_photo");

  const missingReason = await f.resolveDispute(
    request({ reportId: "rep_1", decision: "uphold" }),
    f.env,
  );
  assert.equal(missingReason.status, 400);

  const upheld = await f.resolveDispute(
    request({ reportId: "rep_1", decision: "uphold", reason: "still_spam" }),
    f.env,
  );
  assert.equal(upheld.status, 200);
  const upheldBody = await upheld.json();
  assert.equal(upheldBody.appealAvailable, true);

  const appeal = await f.disputeFlag(
    request({ reportId: "rep_1", reason: "not_spam" }, { token: "owner-token" }),
    f.env,
  );
  assert.equal(appeal.status, 200);
  const appealBody = await appeal.json();
  assert.equal(appealBody.appeal, true);
  assert.equal(appealBody.round, 2);

  await f.resolveDispute(
    request({ reportId: "rep_1", decision: "uphold", reason: "still_spam" }),
    f.env,
  );
  const thirdBody = f.commits[f.commits.length - 1];
  const secondUpheld = thirdBody.writes.find(
    (write) => write.update?.name === DOC_NAME("reports/rep_1"),
  );
  assert.equal(secondUpheld.update.fields.appealAvailable.booleanValue, false);
});

test("an admin cannot resolve a flag that has no pending dispute", async () => {
  const f = fixture({
    users: USERS,
    docs: {
      "reports/rep_1": reportFields({
        hidden: bool(true),
        moderationStatus: str("flagged"),
        moderationReason: str("spam"),
      }),
    },
  });
  const response = await f.resolveDispute(
    request({ reportId: "rep_1", decision: "restore", reason: "valid_report" }),
    f.env,
  );
  assert.equal(response.status, 409);
  assert.equal((await response.json()).code, "no_dispute");
});

// ─── Group merge, history and undo restore ──────────────────────────────────

test("a group merge combines many duplicates into one master", async () => {
  const f = fixture({
    users: USERS,
    docs: {
      "reports/rep_1": reportFields({ trackingCode: str("NS-AAAAAA"), upvoteCount: int(1) }),
      "reports/rep_2": reportFields({ trackingCode: str("NS-BBBBBB"), upvoteCount: int(2) }),
      "reports/rep_3": reportFields({ trackingCode: str("NS-CCCCCC"), upvoteCount: int(3) }),
      "reports/rep_4": reportFields({ trackingCode: str("NS-DDDDDD"), upvoteCount: int(4) }),
    },
  });
  const response = await f.mergeGroup(
    request({
      primaryReportId: "rep_1",
      duplicateReportIds: ["rep_2", "rep_3", "rep_4"],
    }),
    f.env,
  );
  assert.equal(response.status, 200);
  const payload = await response.json();
  assert.equal(payload.ok, true);
  assert.equal(payload.mergedCount, 3);
  assert.deepEqual(payload.mergedReportIds, ["rep_2", "rep_3", "rep_4"]);
  assert.equal(payload.primary.upvoteCount, 10);
  for (const id of ["rep_2", "rep_3", "rep_4"]) {
    const doc = f.store.get(DOC_NAME(`reports/${id}`));
    assert.equal(doc.fields.mergedInto.stringValue, "rep_1");
  }
});

test("history lists the log and an undo puts a restored report back on hold", async () => {
  const f = fixture({
    users: USERS,
    docs: {
      "reports/rep_1": reportFields({
        trackingCode: str("NS-AAAAAA"),
        hidden: bool(false),
        moderationStatus: str("restored"),
        moderationReason: str("spam"),
      }),
      "moderation_logs/mod_1": {
        action: str("resolve_dispute"),
        decision: str("restore"),
        reportId: str("rep_1"),
        trackingCode: str("NS-AAAAAA"),
        adminEmail: str("admin@nagarsathi.app"),
        createdAt: ts("2026-12-21T09:00:00.000Z"),
      },
    },
  });

  const history = await f.moderationHistory(request({}), f.env);
  assert.equal(history.status, 200);
  const entries = (await history.json()).entries;
  assert.equal(entries.length, 1);
  assert.equal(entries[0].action, "resolve_dispute");
  assert.equal(entries[0].decision, "restore");

  const undo = await f.undoRestore(request({ reportId: "rep_1", note: "Restored by mistake." }), f.env);
  assert.equal(undo.status, 200);
  const reportWrite = writeFor(f.commits[0], "reports/rep_1");
  assert.equal(reportWrite.update.fields.hidden.booleanValue, true);
  assert.equal(reportWrite.update.fields.moderationStatus.stringValue, "flagged");
  assert.ok(reportWrite.update.fields.holdUntil.timestampValue);
  const audit = f.commits[0].writes.find((write) =>
    write.update?.name?.includes("/moderation_logs/"),
  );
  assert.equal(audit.update.fields.action.stringValue, "undo_restore");
});
