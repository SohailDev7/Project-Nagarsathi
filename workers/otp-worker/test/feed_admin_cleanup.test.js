import assert from "node:assert/strict";
import test from "node:test";

import { createFeedAdminHandlers } from "../src/feed_admin.js";

function handler() {
  return createFeedAdminHandlers({
    json: (body, status = 200) => Response.json(body, { status }),
    parseJson: async () => ({}),
    readServiceAccount: () => ({ project_id: "project" }),
    getGoogleAccessToken: async () => "token",
    verifyStaffManager: async () => ({}),
    firestoreGetDocument: async () => null,
    destroyCloudinaryUrls: async () => 0,
  });
}

test("admin report deletion pages through every subcollection document", async () => {
  const deleted = [];
  const listUrls = [];
  const originalFetch = globalThis.fetch;
  globalThis.fetch = async (url, init = {}) => {
    const text = String(url);
    if (text.includes(":listCollectionIds")) {
      return Response.json({ collectionIds: ["upvotes"] });
    }
    if (init.method === "DELETE") {
      deleted.push(text);
      return Response.json({});
    }
    listUrls.push(text);
    if (!text.includes("pageToken=")) {
      return Response.json({
        documents: [
          {
            name: "projects/project/databases/(default)/documents/reports/rep_1/upvotes/u1",
          },
          {
            name: "projects/project/databases/(default)/documents/reports/rep_1/upvotes/u2",
          },
        ],
        nextPageToken: "next-page",
      });
    }
    return Response.json({
      documents: [
        {
          name: "projects/project/databases/(default)/documents/reports/rep_1/upvotes/u3",
        },
      ],
    });
  };
  try {
    await handler().deleteReportSubcollections({}, "token", "rep_1");
  } finally {
    globalThis.fetch = originalFetch;
  }

  assert.equal(listUrls.length, 2);
  assert.equal(listUrls[1].includes("pageToken=next-page"), true);
  assert.equal(deleted.length, 3);
  assert.equal(
    deleted.some((url) => url.endsWith("/reports/rep_1/upvotes/u3")),
    true,
  );
});
