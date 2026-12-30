import assert from "node:assert/strict";
import test from "node:test";

import { createReportEditHandlers } from "../src/report_edits.js";

const NOW = Date.UTC(2026, 10, 30, 10, 0, 0);
const PHOTO = "https://res.cloudinary.com/demo/image/upload/v1/report_1.jpg";
const THUMB = "https://res.cloudinary.com/demo/image/upload/v1/report_1_thumb.jpg";
const COMMITTED_AT = "2026-11-30T10:00:05.000Z";

function reportFields(overrides = {}) {
  const base = {
    reporterId: { stringValue: "citizen-1" },
    userId: { stringValue: "citizen-1" },
    authorId: { stringValue: "citizen-1" },
    category: { stringValue: "waste" },
    desk: { stringValue: "sanitation" },
    description: {
      stringValue: "A pile of garbage has been sitting here for a week.",
    },
    photoUrl: { stringValue: PHOTO },
    thumbnailUrl: { stringValue: THUMB },
    photoUrls: { arrayValue: { values: [{ stringValue: PHOTO }] } },
    photoThumbnails: { arrayValue: { values: [{ stringValue: THUMB }] } },
    photoCount: { integerValue: "1" },
    status: { stringValue: "reported" },
    revision: { integerValue: "0" },
    createdAt: { timestampValue: "2026-11-29T10:00:00.000Z" },
  };
  return { ...base, ...overrides };
}

function fixture({ fields, documentStatus = 200, commitStatus = 200 } = {}) {
  const commits = [];
  const calls = [];
  const documentFields = fields || reportFields();

  const fetchImpl = (url, init = {}) => {
    const method = init.method || "GET";
    calls.push(`${method} ${url}`);
    if (url.includes("accounts:lookup")) {
      return Promise.resolve(
        Response.json({ users: [{ localId: "citizen-1" }] }),
      );
    }
    if (url.includes(":commit")) {
      commits.push(JSON.parse(init.body));
      if (commitStatus !== 200) {
        return Promise.resolve(
          Response.json(
            { error: { status: "FAILED_PRECONDITION" } },
            { status: commitStatus },
          ),
        );
      }
      return Promise.resolve(
        Response.json({ writeResults: [{ updateTime: COMMITTED_AT }] }),
      );
    }
    if (url.includes("/documents/reports/")) {
      if (documentStatus !== 200) {
        return Promise.resolve(new Response("", { status: documentStatus }));
      }
      return Promise.resolve(
        Response.json({
          name: "projects/project/databases/(default)/documents/reports/rep_1",
          fields: documentFields,
          updateTime: "2026-11-30T09:00:00.000Z",
        }),
      );
    }
    return Promise.resolve(new Response("", { status: 404 }));
  };

  const handlers = createReportEditHandlers({
    projectId: () => "project",
    accessToken: async () => "access-token",
    fetch: fetchImpl,
    now: () => NOW,
    logger: { error() {} },
  });

  return { ...handlers, commits, calls };
}

function request(path, body, { authorized = true } = {}) {
  const headers = { "Content-Type": "application/json" };
  if (authorized) headers.Authorization = "Bearer id-token";
  return new Request(`https://worker.test${path}`, {
    method: "POST",
    headers,
    body: JSON.stringify(body),
  });
}

const editBody = {
  reportId: "rep_1",
  // Two-level catalogue: the parent desk plus the picked subcategory.
  category: "roads",
  subcategory: "pothole",
  description: "The pothole has grown and now blocks half of the lane.",
  photos: [{ url: PHOTO, thumbnailUrl: THUMB }],
};

test("the author can revise a submitted report", async () => {
  const f = fixture();
  const response = await f.editReport(request("/reports/edit", editBody), {});
  assert.equal(response.status, 200);

  const payload = await response.json();
  assert.equal(payload.report.status, "reported");
  assert.equal(payload.report.revision, 1);
  assert.equal(payload.report.updatedAt, COMMITTED_AT);

  assert.equal(f.commits.length, 1);
  const write = f.commits[0].writes[0];
  assert.equal(write.update.fields.category.stringValue, "roads");
  assert.equal(write.update.fields.subcategory.stringValue, "pothole");
  assert.equal(write.update.fields.desk.stringValue, "roads");
  assert.equal(
    write.update.fields.description.stringValue,
    editBody.description,
  );
  assert.equal(write.update.fields.revision.integerValue, "1");
  assert.equal(write.update.fields.status.stringValue, "reported");
  assert.equal(write.updateMask.fieldPaths.includes("editedAt"), true);
  assert.equal(write.updateMask.fieldPaths.includes("updatedAt"), false);
  assert.deepEqual(write.updateTransforms, [
    { fieldPath: "updatedAt", setToServerValue: "REQUEST_TIME" },
  ]);
  assert.equal(
    write.currentDocument.updateTime,
    "2026-11-30T09:00:00.000Z",
  );
});

test("a report that is not the caller's is refused", async () => {
  const f = fixture({
    fields: reportFields({
      reporterId: { stringValue: "citizen-2" },
      userId: { stringValue: "citizen-2" },
      authorId: { stringValue: "citizen-2" },
    }),
  });
  const response = await f.editReport(request("/reports/edit", editBody), {});
  assert.equal(response.status, 403);
  assert.equal(f.commits.length, 0);
});

test("a report the ward has accepted can no longer be changed or withdrawn", async () => {
  for (const status of ["under_review", "assigned", "resolved", "cancelled"]) {
    const f = fixture({
      fields: reportFields({ status: { stringValue: status } }),
    });
    const edit = await f.editReport(request("/reports/edit", editBody), {});
    assert.equal(edit.status, 409);
    assert.equal((await edit.json()).code, "locked");

    const withdraw = await f.withdrawReport(
      request("/reports/withdraw", { reportId: "rep_1" }),
      {},
    );
    assert.equal(withdraw.status, 409);
    assert.equal(f.commits.length, 0);
  }
});

test("withdrawing cancels the report and records the optional reason", async () => {
  const f = fixture();
  const response = await f.withdrawReport(
    request("/reports/withdraw", {
      reportId: "rep_1",
      reason: "  Duplicate of another report  ",
    }),
    {},
  );
  assert.equal(response.status, 200);

  const payload = await response.json();
  assert.equal(payload.report.status, "cancelled");
  assert.equal(payload.report.revision, 1);
  assert.equal(payload.report.cancellationReason, "Duplicate of another report");

  const fields = f.commits[0].writes[0].update.fields;
  assert.equal(fields.status.stringValue, "cancelled");
  assert.equal(
    fields.cancellationReason.stringValue,
    "Duplicate of another report",
  );
  assert.equal(fields.revision.integerValue, "1");
});

test("withdrawing without a reason clears any stored reason", async () => {
  const f = fixture();
  await f.withdrawReport(request("/reports/withdraw", { reportId: "rep_1" }), {});
  const fields = f.commits[0].writes[0].update.fields;
  assert.deepEqual(fields.cancellationReason, { nullValue: null });
});

test("invalid edits are refused before anything is written", async () => {
  const cases = [
    [{ ...editBody, description: "Too short" }, 400],
    [{ ...editBody, category: "volcano" }, 400],
    [{ ...editBody, category: undefined }, 400],
    [
      {
        ...editBody,
        photos: Array.from({ length: 6 }, () => ({
          url: PHOTO,
          thumbnailUrl: THUMB,
        })),
      },
      400,
    ],
    [
      {
        ...editBody,
        photos: [{ url: "https://example.com/photo.jpg" }],
      },
      400,
    ],
    [{ ...editBody, reportId: "bad id/with/slash" }, 400],
  ];

  for (const [body, expected] of cases) {
    const f = fixture();
    const response = await f.editReport(request("/reports/edit", body), {});
    assert.equal(response.status, expected);
    assert.equal(f.commits.length, 0);
  }

  const f = fixture();
  const response = await f.withdrawReport(
    request("/reports/withdraw", {
      reportId: "rep_1",
      reason: "x".repeat(301),
    }),
    {},
  );
  assert.equal(response.status, 400);
  assert.equal(f.commits.length, 0);
});

test("requests without a Firebase session are refused", async () => {
  const f = fixture();
  const response = await f.editReport(
    request("/reports/edit", editBody, { authorized: false }),
    {},
  );
  assert.equal(response.status, 401);
  assert.equal(f.calls.some((call) => call.includes("accounts:lookup")), false);
  assert.equal(f.commits.length, 0);
});

test("a missing report answers not found", async () => {
  const f = fixture({ documentStatus: 404 });
  const response = await f.editReport(request("/reports/edit", editBody), {});
  assert.equal(response.status, 404);
  assert.equal(f.commits.length, 0);
});

test("a concurrent change is reported as a conflict instead of overwriting", async () => {
  const f = fixture({ commitStatus: 400 });
  const response = await f.editReport(request("/reports/edit", editBody), {});
  assert.equal(response.status, 409);
  assert.equal((await response.json()).code, "conflict");
});

function cancelledReportFields(overrides = {}) {
  return reportFields({
    status: { stringValue: "cancelled" },
    cancellationReason: { stringValue: "Duplicate of another report" },
    cancelledAt: { timestampValue: "2026-11-20T10:00:00.000Z" },
    revision: { integerValue: "1" },
    ...overrides,
  });
}

test("the author can restore a report withdrawn inside the window", async () => {
  const f = fixture({ fields: cancelledReportFields() });
  const response = await f.restoreReport(
    request("/reports/restore", { reportId: "rep_1" }),
    {},
  );
  assert.equal(response.status, 200);

  const payload = await response.json();
  assert.equal(payload.report.status, "reported");
  assert.equal(payload.report.revision, 2);
  assert.equal(payload.report.cancelledAt, null);
  assert.equal(payload.report.cancellationReason, null);

  const fields = f.commits[0].writes[0].update.fields;
  assert.equal(fields.status.stringValue, "reported");
  assert.deepEqual(fields.cancelledAt, { nullValue: null });
  assert.deepEqual(fields.cancellationReason, { nullValue: null });
  assert.equal(fields.revision.integerValue, "2");
});

test("restoring after the 10-day window is refused", async () => {
  const f = fixture({
    fields: cancelledReportFields({
      cancelledAt: { timestampValue: "2026-11-19T09:59:59.000Z" },
    }),
  });
  const response = await f.restoreReport(
    request("/reports/restore", { reportId: "rep_1" }),
    {},
  );
  assert.equal(response.status, 409);
  assert.equal((await response.json()).code, "expired");
  assert.equal(f.commits.length, 0);
});

test("a report that is not withdrawn cannot be restored", async () => {
  const f = fixture();
  const response = await f.restoreReport(
    request("/reports/restore", { reportId: "rep_1" }),
    {},
  );
  assert.equal(response.status, 409);
  assert.equal(f.commits.length, 0);
});

test("another citizen cannot restore the report", async () => {
  const f = fixture({
    fields: cancelledReportFields({
      reporterId: { stringValue: "citizen-2" },
      userId: { stringValue: "citizen-2" },
      authorId: { stringValue: "citizen-2" },
    }),
  });
  const response = await f.restoreReport(
    request("/reports/restore", { reportId: "rep_1" }),
    {},
  );
  assert.equal(response.status, 403);
  assert.equal(f.commits.length, 0);
});

test("a withdrawal stamps the moment the restore window starts", async () => {
  const f = fixture();
  const response = await f.withdrawReport(
    request("/reports/withdraw", { reportId: "rep_1" }),
    {},
  );
  const payload = await response.json();
  assert.equal(payload.report.cancelledAt, new Date(NOW).toISOString());
  const fields = f.commits[0].writes[0].update.fields;
  assert.equal(fields.cancelledAt.timestampValue, new Date(NOW).toISOString());
});

test("the author can permanently delete a report and its media", async () => {
  const destroyed = [];
  const commits = [];
  const handlers = createReportEditHandlers({
    projectId: () => "project",
    accessToken: async () => "access-token",
    fetch: (url, init = {}) => {
      if (url.includes("accounts:lookup")) {
        return Promise.resolve(
          Response.json({ users: [{ localId: "citizen-1" }] }),
        );
      }
      if (url.includes(":commit")) {
        commits.push(JSON.parse(init.body));
        return Promise.resolve(
          Response.json({ writeResults: [{ updateTime: COMMITTED_AT }] }),
        );
      }
      if (url.includes("/documents/reports/")) {
        return Promise.resolve(
          Response.json({
            name: "projects/project/databases/(default)/documents/reports/rep_1",
            fields: reportFields(),
            updateTime: "2026-11-30T09:00:00.000Z",
          }),
        );
      }
      return Promise.resolve(new Response("", { status: 404 }));
    },
    now: () => NOW,
    logger: { error() {} },
    destroyMedia: (_env, urls) => {
      destroyed.push(...urls);
      return urls.length;
    },
  });

  const response = await handlers.deleteReport(
    request("/reports/delete", { reportId: "rep_1" }),
    {},
  );
  assert.equal(response.status, 200);

  const payload = await response.json();
  assert.equal(payload.report.status, "deleted");
  assert.equal(payload.report.mediaDeleted, 2);
  assert.deepEqual(destroyed, [PHOTO, THUMB]);

  // The Firestore Commit API expects `delete` to be the document name string.
  const write = commits[0].writes[0];
  assert.equal(
    write.delete,
    "projects/project/databases/(default)/documents/reports/rep_1",
  );
  assert.deepEqual(write.currentDocument, {
    updateTime: "2026-11-30T09:00:00.000Z",
  });
});

test("a withdrawn report can be deleted during its restore window", async () => {
  const f = fixture({ fields: cancelledReportFields() });
  const response = await f.deleteReport(
    request("/reports/delete", { reportId: "rep_1" }),
    {},
  );
  assert.equal(response.status, 200);
  assert.equal((await response.json()).report.status, "deleted");
});

test("a report the ward accepted cannot be deleted", async () => {
  const f = fixture({
    fields: reportFields({ status: { stringValue: "assigned" } }),
  });
  const response = await f.deleteReport(
    request("/reports/delete", { reportId: "rep_1" }),
    {},
  );
  assert.equal(response.status, 409);
  assert.equal((await response.json()).code, "locked");
  assert.equal(f.commits.length, 0);
});

test("another citizen cannot delete the report", async () => {
  const f = fixture({
    fields: reportFields({
      reporterId: { stringValue: "citizen-2" },
      userId: { stringValue: "citizen-2" },
      authorId: { stringValue: "citizen-2" },
    }),
  });
  const response = await f.deleteReport(
    request("/reports/delete", { reportId: "rep_1" }),
    {},
  );
  assert.equal(response.status, 403);
  assert.equal(f.commits.length, 0);
});

test("a missing report answers not found on delete", async () => {
  const f = fixture({ documentStatus: 404 });
  const response = await f.deleteReport(
    request("/reports/delete", { reportId: "rep_1" }),
    {},
  );
  assert.equal(response.status, 404);
  assert.equal(f.commits.length, 0);
});

function resolvedReportFields(overrides = {}) {
  return reportFields({
    status: { stringValue: "resolved" },
    resolvedAt: { timestampValue: "2026-11-30T09:59:00.000Z" },
    revision: { integerValue: "1" },
    ...overrides,
  });
}

const reopenBody = {
  reportId: "rep_1",
  explanation: "The pothole is still open after the work was marked done.",
  photo: { url: PHOTO, thumbnailUrl: THUMB },
};

test("US-41: the author can re-open a resolved report inside the window", async () => {
  const f = fixture({
    fields: resolvedReportFields({
      resolvedAt: { timestampValue: "2026-11-30T09:51:00.000Z" },
    }),
  });
  const response = await f.reopenReport(
    request("/reports/reopen", reopenBody),
    {},
  );
  assert.equal(response.status, 200);

  const payload = await response.json();
  assert.equal(payload.report.status, "disputed");
  assert.equal(payload.report.revision, 2);
  assert.equal(payload.report.reopenCount, 1);
  assert.equal(payload.report.reopenExplanation, reopenBody.explanation);
  assert.deepEqual(payload.report.reopenPhotos, [PHOTO]);

  const write = f.commits[0].writes[0];
  const fields = write.update.fields;
  assert.equal(fields.status.stringValue, "disputed");
  assert.equal(fields.reopenExplanation.stringValue, reopenBody.explanation);
  assert.equal(fields.reopenPhotos.arrayValue.values[0].stringValue, PHOTO);
  assert.equal(fields.reopenCount.integerValue, "1");
  assert.equal(fields.revision.integerValue, "2");
  assert.equal(write.updateMask.fieldPaths.includes("reopenedAt"), true);
  assert.equal(write.updateTransforms[0].fieldPath, "updatedAt");
});

test("US-41: a report already re-opened once cannot be re-opened again", async () => {
  const f = fixture({
    fields: resolvedReportFields({
      resolvedAt: { timestampValue: "2026-11-30T09:51:00.000Z" },
      reopenedAt: { timestampValue: "2026-11-30T09:52:00.000Z" },
      reopenCount: { integerValue: "1" },
    }),
  });
  const response = await f.reopenReport(
    request("/reports/reopen", reopenBody),
    {},
  );
  assert.equal(response.status, 409);
  assert.equal((await response.json()).code, "already_reopened");
  assert.equal(f.commits.length, 0);
});

test("US-41: re-open is refused after the 48-hour window", async () => {
  const f = fixture({
    fields: resolvedReportFields({
      resolvedAt: { timestampValue: "2026-11-28T09:49:00.000Z" },
    }),
  });
  const response = await f.reopenReport(
    request("/reports/reopen", reopenBody),
    {},
  );
  assert.equal(response.status, 409);
  assert.equal((await response.json()).code, "expired");
  assert.equal(f.commits.length, 0);
});

test("US-41: only a resolved report can be re-opened", async () => {
  const f = fixture({
    fields: reportFields({ status: { stringValue: "in_progress" } }),
  });
  const response = await f.reopenReport(
    request("/reports/reopen", reopenBody),
    {},
  );
  assert.equal(response.status, 409);
  assert.equal((await response.json()).code, "not_resolved");
  assert.equal(f.commits.length, 0);
});

test("US-41: a re-open needs a fresh photo and an explanation", async () => {
  for (const body of [
    { ...reopenBody, photo: undefined },
    { ...reopenBody, photo: { url: "https://example.com/a.jpg" } },
    { ...reopenBody, explanation: "too short" },
  ]) {
    const f = fixture({ fields: resolvedReportFields() });
    const response = await f.reopenReport(
      request("/reports/reopen", body),
      {},
    );
    assert.equal(response.status, 400);
    assert.equal(f.commits.length, 0);
  }
});

test("US-41: another citizen cannot re-open the report", async () => {
  const f = fixture({
    fields: resolvedReportFields({
      reporterId: { stringValue: "citizen-2" },
      userId: { stringValue: "citizen-2" },
      authorId: { stringValue: "citizen-2" },
    }),
  });
  const response = await f.reopenReport(
    request("/reports/reopen", reopenBody),
    {},
  );
  assert.equal(response.status, 403);
  assert.equal(f.commits.length, 0);
});
test("deleting a report removes its upvote and other subcollections", async () => {
  const commits = [];
  const deleted = [];
  const base = "https://firestore.googleapis.com/v1/projects/project/databases/(default)/documents";
  const handlers = createReportEditHandlers({
    projectId: () => "project",
    accessToken: async () => "access-token",
    fetch: (url, init = {}) => {
      const method = init.method || "GET";
      if (url.includes("accounts:lookup")) {
        return Promise.resolve(
          Response.json({ users: [{ localId: "citizen-1" }] }),
        );
      }
      if (url.includes(":commit")) {
        commits.push(JSON.parse(init.body));
        return Promise.resolve(
          Response.json({ writeResults: [{ updateTime: COMMITTED_AT }] }),
        );
      }
      if (url.includes(":listCollectionIds")) {
        return Promise.resolve(
          Response.json({ collectionIds: ["upvotes", "comments"] }),
        );
      }
      if (url.includes("/upvotes?")) {
        return Promise.resolve(
          Response.json({
            documents: [
              {
                name: "projects/project/databases/(default)/documents/reports/rep_1/upvotes/citizen-1",
              },
            ],
          }),
        );
      }
      if (url.includes("/comments?")) {
        return Promise.resolve(
          Response.json({
            documents: [
              {
                name: "projects/project/databases/(default)/documents/reports/rep_1/comments/c1",
              },
            ],
          }),
        );
      }
      if (method === "DELETE") {
        deleted.push(url);
        return Promise.resolve(Response.json({}));
      }
      if (url.includes("/documents/reports/")) {
        return Promise.resolve(
          Response.json({
            name: "projects/project/databases/(default)/documents/reports/rep_1",
            fields: reportFields(),
            updateTime: "2026-11-30T09:00:00.000Z",
          }),
        );
      }
      return Promise.resolve(new Response("", { status: 404 }));
    },
    now: () => NOW,
    logger: { error() {} },
  });

  const response = await handlers.deleteReport(
    request("/reports/delete", { reportId: "rep_1" }),
    {},
  );
  assert.equal(response.status, 200);
  assert.equal(commits.length, 1);
  assert.ok(
    deleted.some((url) => url.endsWith("/reports/rep_1/upvotes/citizen-1")),
  );
  assert.ok(deleted.some((url) => url.endsWith("/reports/rep_1/comments/c1")));
  assert.ok(urlIncludes(commits[0], "/reports/rep_1"));
});

function urlIncludes(commit, value) {
  return commit.writes.some((write) =>
    String(write.delete || write.update?.name || "").includes(value),
  );
}
