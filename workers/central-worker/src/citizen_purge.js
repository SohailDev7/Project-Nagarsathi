// Hard deletion of everything a citizen owns when their account is deleted.
//
// The Firebase project cannot run Cloud Functions, so this module performs the
// trusted cleanup through Google's REST APIs with the worker's service account.
// Three paths use it:
//
//   * the super-admin console action (`/admin/delete-citizen`),
//   * the periodic sweep, which catches accounts deleted straight from the
//     Firebase Console (Firebase never calls the app for those), and
//   * the final purge of the citizen self-service deletion.
//
// Reports are deleted rather than anonymised: a deleted account must not leave
// reports behind in the community feed under the anonymous "Citizen" label.
// Their nested comments, their comments on other reports, their likes and their
// uploaded Cloudinary media go with them, followed by the profile tree, the
// public profile, the handle reservation and — for the explicit paths — the
// sign-in account itself.

import { identitySecret, identityTagForUid } from "./anonymous_identity.js";

const AUTH_BASE = "https://identitytoolkit.googleapis.com/v1";
const FIRESTORE_BASE = "https://firestore.googleapis.com/v1";
const PAGE_SIZE = 200;
const MAX_PAGE_SIZE = 500;
const MAX_TREE_DEPTH = 6;
const AUTHOR_FIELDS = ["reporterId", "authorId", "userId"];

function documentPathFromName(name) {
  const marker = "/documents/";
  const index = String(name || "").indexOf(marker);
  return index === -1 ? "" : String(name).slice(index + marker.length);
}

// Every Cloudinary URL a report carries: the gallery, the thumbnails and the
// single-photo/clip fields older documents still use.
export function reportMediaUrls(document) {
  const urls = new Set();
  const push = (value) => {
    if (typeof value === "string" && /^https?:\/\//i.test(value.trim())) {
      urls.add(value.trim());
    }
  };
  for (const key of ["photoUrls", "photoThumbnails"]) {
    for (const entry of document?.fields?.[key]?.arrayValue?.values || []) {
      push(entry?.stringValue);
    }
  }
  for (const key of ["photoUrl", "thumbnailUrl", "videoUrl", "voiceNoteUrl"]) {
    push(document?.fields?.[key]?.stringValue);
  }
  return [...urls];
}

export function createCitizenPurge({
  projectId,
  accessToken,
  deleteMedia = null,
  fetch: fetchImpl = (...args) => fetch(...args),
  now = Date.now,
  logger = console,
}) {
  function documentsUrl(env, path, suffix = "") {
    return `${FIRESTORE_BASE}/projects/${projectId(env)}/databases/(default)/documents/${path}${suffix}`;
  }

  function authHeader(token) {
    return { Authorization: `Bearer ${token}` };
  }

  async function readJson(response) {
    return response.json().catch(() => null);
  }

  async function runQuery(env, token, structuredQuery) {
    const response = await fetchImpl(documentsUrl(env, "", ":runQuery"), {
      method: "POST",
      headers: { ...authHeader(token), "Content-Type": "application/json" },
      body: JSON.stringify({ structuredQuery }),
    });
    if (!response.ok) throw new Error(`firestore-query-${response.status}`);
    const rows = await readJson(response);
    return (Array.isArray(rows) ? rows : [])
      .map((row) => row?.document)
      .filter((document) => document?.name);
  }

  async function listWhere(
    env,
    token,
    { collectionId, fieldPath, op = "EQUAL", value, allDescendants = true, limit = PAGE_SIZE },
  ) {
    return runQuery(env, token, {
      from: [{ collectionId, allDescendants }],
      where: {
        fieldFilter: {
          field: { fieldPath },
          op,
          value: { stringValue: value },
        },
      },
      limit,
    });
  }

  async function listCollection(env, token, collectionId, limit, offset = 0) {
    return runQuery(env, token, {
      from: [{ collectionId, allDescendants: false }],
      orderBy: [{ field: { fieldPath: "createdAt" }, direction: "DESCENDING" }],
      offset,
      limit,
    });
  }

  async function commit(env, token, writes) {
    const response = await fetchImpl(documentsUrl(env, "", ":commit"), {
      method: "POST",
      headers: { ...authHeader(token), "Content-Type": "application/json" },
      body: JSON.stringify({ writes }),
    });
    if (!response.ok) throw new Error(`firestore-commit-${response.status}`);
  }

  async function listCollectionIds(env, token, path) {
    const ids = [];
    let pageToken = "";
    do {
      const response = await fetchImpl(
        documentsUrl(env, path, ":listCollectionIds"),
        {
          method: "POST",
          headers: { ...authHeader(token), "Content-Type": "application/json" },
          body: JSON.stringify({ pageSize: PAGE_SIZE, pageToken }),
        },
      );
      if (!response.ok) {
        // A missing document has no subcollections to clean up.
        if (response.status === 404) return ids;
        throw new Error(`firestore-list-collections-${response.status}`);
      }
      const page = await readJson(response);
      for (const id of page?.collectionIds || []) ids.push(String(id));
      pageToken = page?.nextPageToken || "";
    } while (pageToken);
    return ids;
  }

  async function listDocuments(env, token, path) {
    const response = await fetchImpl(
      documentsUrl(env, path, `?pageSize=${PAGE_SIZE}`),
      { headers: authHeader(token) },
    );
    if (!response.ok) {
      if (response.status === 404) return [];
      throw new Error(`firestore-list-documents-${response.status}`);
    }
    const page = await readJson(response);
    return Array.isArray(page?.documents) ? page.documents : [];
  }

  async function deleteDocument(env, token, path) {
    const response = await fetchImpl(documentsUrl(env, path), {
      method: "DELETE",
      headers: authHeader(token),
    });
    if (!response.ok && response.status !== 404) {
      throw new Error(`firestore-delete-${response.status}`);
    }
  }

  // Firestore has no recursive delete in REST, so the tree is walked depth
  // first, newest listings after each pass to avoid stale page tokens.
  async function deleteDocumentTree(env, token, path, depth = 0) {
    if (depth > MAX_TREE_DEPTH || !path) return;
    for (const collectionId of await listCollectionIds(env, token, path)) {
      const collectionPath = `${path}/${collectionId}`;
      for (;;) {
        const documents = await listDocuments(env, token, collectionPath);
        if (!documents.length) break;
        for (const document of documents) {
          await deleteDocumentTree(
            env,
            token,
            documentPathFromName(document.name),
            depth + 1,
          );
        }
      }
    }
    await deleteDocument(env, token, path);
  }

  // The server-owned marker blocks a still-valid ID token from recreating the
  // profile after deletion (see `isCurrentCitizen` in firestore.rules).
  async function markDeleted(env, token, uid) {
    const mask = ["uid", "deletedAt"]
      .map((path) => `updateMask.fieldPaths=${encodeURIComponent(path)}`)
      .join("&");
    const response = await fetchImpl(
      documentsUrl(env, `citizenDeletions/${uid}`, `?${mask}`),
      {
        method: "PATCH",
        headers: { ...authHeader(token), "Content-Type": "application/json" },
        body: JSON.stringify({
          fields: {
            uid: { stringValue: uid },
            deletedAt: { integerValue: String(now()) },
          },
        }),
      },
    );
    if (!response.ok) throw new Error(`firestore-marker-${response.status}`);
  }

  async function deleteAuthUser(env, token, uid) {
    const response = await fetchImpl(
      `${AUTH_BASE}/projects/${projectId(env)}/accounts:delete`,
      {
        method: "POST",
        headers: { ...authHeader(token), "Content-Type": "application/json" },
        body: JSON.stringify({ localId: uid }),
      },
    );
    if (response.ok) return;
    const detail = await response.text().catch(() => "");
    if (detail.includes("USER_NOT_FOUND")) return;
    throw new Error("auth-delete-failed");
  }

  // Which of [uids] still have a sign-in account. Returns null when the lookup
  // itself failed, so a transient error can never look like "all deleted".
  async function existingAuthUids(env, token, uids) {
    if (!uids.length) return new Set();
    const response = await fetchImpl(
      `${AUTH_BASE}/projects/${projectId(env)}/accounts:lookup`,
      {
        method: "POST",
        headers: { ...authHeader(token), "Content-Type": "application/json" },
        body: JSON.stringify({ localId: uids }),
      },
    );
    if (!response.ok) return null;
    const payload = await readJson(response);
    return new Set(
      (Array.isArray(payload?.users) ? payload.users : []).map((user) =>
        String(user?.localId || "").trim(),
      ),
    );
  }

  async function purgeContributions(env, token, uid, deadline) {
    const summary = { reports: 0, comments: 0, likes: 0, media: 0, complete: true };

    // Reports: older documents carry only some of the author fields, so each
    // one is queried and the results are de-duplicated by document name.
    const reports = new Map();
    for (const fieldPath of AUTHOR_FIELDS) {
      const documents = await listWhere(env, token, {
        collectionId: "reports",
        fieldPath,
        value: uid,
        allDescendants: false,
        limit: MAX_PAGE_SIZE,
      });
      for (const document of documents) reports.set(document.name, document);
    }
    // US-35: anonymous reports hide the UID behind the keyed identity tag.
    const identityTag = await identityTagForUid(identitySecret(env), uid);
    if (identityTag) {
      const documents = await listWhere(env, token, {
        collectionId: "reports",
        fieldPath: "identityTag",
        value: identityTag,
        allDescendants: false,
        limit: MAX_PAGE_SIZE,
      });
      for (const document of documents) reports.set(document.name, document);
    }

    for (const document of reports.values()) {
      if (now() >= deadline) return { ...summary, complete: false };
      const urls = reportMediaUrls(document);
      if (urls.length && typeof deleteMedia === "function") {
        try {
          summary.media += Number(await deleteMedia(env, urls)) || 0;
        } catch (error) {
          logger.error("Report media could not be deleted.", {
            code: error?.message || "unknown",
          });
        }
      }
      // The comments under this report belong to it and go with the tree.
      await deleteDocumentTree(env, token, documentPathFromName(document.name));
      summary.reports += 1;
    }

    // Comments this citizen wrote on other citizens' reports, including the
    // anonymous ones, which are found by their keyed identity tag.
    const commentDocs = new Map();
    const comments = await listWhere(env, token, {
      collectionId: "comments",
      fieldPath: "authorId",
      value: uid,
    });
    for (const document of comments) commentDocs.set(document.name, document);
    if (identityTag) {
      const anonymousComments = await listWhere(env, token, {
        collectionId: "comments",
        fieldPath: "identityTag",
        value: identityTag,
      });
      for (const document of anonymousComments) {
        commentDocs.set(document.name, document);
      }
    }
    for (const document of commentDocs.values()) {
      if (now() >= deadline) return { ...summary, complete: false };
      await deleteDocumentTree(env, token, documentPathFromName(document.name));
      summary.comments += 1;
    }

    // Votes on reports that stay up would otherwise keep counting for a
    // citizen who no longer exists.
    const liked = await listWhere(env, token, {
      collectionId: "reports",
      fieldPath: "likedBy",
      op: "ARRAY_CONTAINS",
      value: uid,
      allDescendants: false,
    });
    const downvoted = await listWhere(env, token, {
      collectionId: "reports",
      fieldPath: "downvotedBy",
      op: "ARRAY_CONTAINS",
      value: uid,
      allDescendants: false,
    });
    const affected = new Map();
    for (const document of [...liked, ...downvoted]) {
      if (document?.name) affected.set(document.name, document);
    }
    if (affected.size) {
      // Remove the citizen from both vote lists, keep both counts in step and
      // delete the citizen's own `upvotes/{uid}` row (US-34). The rolling
      // upvote timestamp, if any, is gone within one day by itself, so
      // velocity cannot stay high.
      const writes = [];
      for (const document of affected.values()) {
        const uniqueUids = (field) => {
          const raw = document?.fields?.[field]?.arrayValue?.values || [];
          const seen = new Set();
          const result = [];
          for (const entry of raw) {
            const value = entry?.stringValue;
            if (typeof value !== "string" || !value || seen.has(value)) {
              continue;
            }
            seen.add(value);
            result.push(value);
          }
          return result;
        };
        const arrayField = (values) =>
          values.length
            ? {
                arrayValue: {
                  values: values.map((value) => ({ stringValue: value })),
                },
              }
            : { arrayValue: {} };
        const storedCount = (field, fallback) => {
          const raw = document?.fields?.[field];
          const value = Number(
            raw?.integerValue ?? raw?.doubleValue ?? fallback,
          );
          return Number.isFinite(value) ? Math.max(0, Math.trunc(value)) : fallback;
        };

        const uniqueLiked = uniqueUids("likedBy");
        const uniqueDownvoted = uniqueUids("downvotedBy");
        const inLiked = uniqueLiked.includes(uid);
        const inDownvoted = uniqueDownvoted.includes(uid);
        if (!inLiked && !inDownvoted) continue;

        const fields = {};
        const fieldPaths = [];
        if (inLiked) {
          const remaining = uniqueLiked.filter((value) => value !== uid);
          // Compute the count explicitly so a legacy report with no stored
          // upvoteCount never turns into -1, and any legacy count offset stays.
          const safeStored = storedCount("upvoteCount", uniqueLiked.length);
          const legacyExtra = Math.max(0, safeStored - uniqueLiked.length);
          fields.likedBy = arrayField(remaining);
          fields.upvoteCount = {
            integerValue: String(remaining.length + legacyExtra),
          };
          fieldPaths.push("likedBy", "upvoteCount");
        }
        if (inDownvoted) {
          const remaining = uniqueDownvoted.filter((value) => value !== uid);
          const safeStored = storedCount(
            "downvoteCount",
            uniqueDownvoted.length,
          );
          const legacyExtra = Math.max(
            0,
            safeStored - uniqueDownvoted.length,
          );
          fields.downvotedBy = arrayField(remaining);
          fields.downvoteCount = {
            integerValue: String(remaining.length + legacyExtra),
          };
          fieldPaths.push("downvotedBy", "downvoteCount");
        }
        const write = {
          update: { name: document.name, fields },
          updateMask: { fieldPaths },
        };
        if (document.updateTime) {
          write.currentDocument = { updateTime: document.updateTime };
        }
        writes.push(write);
        writes.push({ delete: `${document.name}/upvotes/${uid}` });
      }
      if (writes.length) {
        await commit(env, token, writes);
        summary.likes = liked.length;
      }
    }

    return summary;
  }

  /**
   * Frees every username reservation owned by [uid], so the handles can be
   * claimed again. Returns how many were removed.
   */
  async function releaseHandles(env, token, uid) {
    const cleanUid = String(uid || "").trim();
    if (!cleanUid) return 0;
    let handles = 0;
    const reserved = await listWhere(env, token, {
      collectionId: "usernames",
      fieldPath: "uid",
      value: cleanUid,
      allDescendants: false,
    });
    for (const document of reserved) {
      await deleteDocument(env, token, documentPathFromName(document.name));
      handles += 1;
    }
    return handles;
  }

  /**
   * Deletes everything [uid] owns. When `deleteAuth` is false the sign-in
   * account is left in place (the caller owns that step), and the run reports
   * `complete: false` — with `deleted: false` — when it ran out of time before
   * the content was gone, so the caller can retry instead of reporting success.
   */
  async function readDocPath(env, token, path) {
    const response = await fetchImpl(documentsUrl(env, path), {
      headers: authHeader(token),
    });
    if (response.status === 404) return null;
    if (!response.ok) return undefined;
    return readJson(response);
  }

  /**
   * Frees username reservations that are no longer in use: old handles left
   * behind by a rename, or handles of deleted accounts. Runs once an hour.
   */
  async function releaseStaleHandles(env, { limit = 200 } = {}) {
    if (new Date(now()).getUTCMinutes() >= 5) return 0;
    const token = await accessToken(env);
    if (!token || !projectId(env)) return 0;
    const documents = await listCollection(env, token, "usernames", limit);
    let released = 0;
    for (const document of documents) {
      const handle = String(document?.name || "").split("/").pop();
      const uid = String(document?.fields?.uid?.stringValue || "").trim();
      if (!handle || !uid) continue;
      const created = document?.fields?.createdAt?.timestampValue;
      const createdAtMs = created ? Date.parse(created) : NaN;
      if (Number.isFinite(createdAtMs) && now() - createdAtMs < 10 * 60 * 1000) {
        continue;
      }
      const profile = await readDocPath(env, token, `users/${uid}`);
      if (profile === undefined) continue;
      const current = String(
        profile?.fields?.usernameLower?.stringValue || "",
      )
        .trim()
        .toLowerCase();
      if (profile && current === handle) continue;
      await deleteDocument(env, token, `usernames/${handle}`).catch(() => {});
      released += 1;
    }
    return released;
  }

  async function purgeCitizenAccount(
    env,
    uid,
    { deleteAuth = true, deadlineMs = 25000 } = {},
  ) {
    const cleanUid = String(uid || "").trim();
    if (!cleanUid) throw new Error("missing-uid");

    const token = await accessToken(env);
    if (!token || !projectId(env)) throw new Error("not-configured");

    const summary = await purgeContributions(
      env,
      token,
      cleanUid,
      now() + deadlineMs,
    );
    if (!summary.complete) {
      return { uid: cleanUid, ...summary, deleted: false, handles: 0 };
    }

    // Handle reservations this profile still holds.
    const handles = await releaseHandles(env, token, cleanUid);

    await deleteDocumentTree(env, token, `users/${cleanUid}`);
    await deleteDocument(env, token, `public_profiles/${cleanUid}`);
    await markDeleted(env, token, cleanUid);

    if (deleteAuth) await deleteAuthUser(env, token, cleanUid);

    return { uid: cleanUid, ...summary, deleted: true, handles };
  }

  /**
   * Safety net for accounts deleted straight from the Firebase Console: any
   * report whose author has no sign-in account is purged, a few authors per run
   * so the cron stays inside the worker's limits.
   */
  async function purgeOrphanedCitizens(
    env,
    { maxAuthors = 3, force = false } = {},
  ) {
    // The worker's cron runs every five minutes. Scanning the feed that often
    // would spend the free Firestore read quota on nothing, so the sweep only
    // scans on the first tick of each hour.
    if (!force && new Date(now()).getUTCMinutes() >= 5) {
      return { checked: 0, purged: 0 };
    }

    const token = await accessToken(env);
    if (!token || !projectId(env)) return { checked: 0, purged: 0 };

    // The scan moves one page per hour, so a collection larger than one page is
    // still covered over the next few runs instead of never being reached.
    const window = new Date(now()).getUTCHours() % 5;
    const documents = await listCollection(
      env,
      token,
      "reports",
      PAGE_SIZE,
      window * PAGE_SIZE,
    );
    const candidates = new Set();
    for (const document of documents) {
      for (const fieldPath of AUTHOR_FIELDS) {
        const value = document?.fields?.[fieldPath]?.stringValue;
        if (typeof value === "string" && value.trim()) candidates.add(value.trim());
      }
    }
    const uids = [...candidates];
    if (!uids.length) return { checked: 0, purged: 0 };

    const existing = await existingAuthUids(env, token, uids.slice(0, 100));
    if (!existing) return { checked: uids.length, purged: 0 };

    let purged = 0;
    for (const uid of uids
      .filter((value) => !existing.has(value))
      .slice(0, maxAuthors)) {
      try {
        const result = await purgeCitizenAccount(env, uid, {
          deleteAuth: false,
          deadlineMs: 20000,
        });
        if (result.deleted) purged += 1;
      } catch (error) {
        logger.error("Orphaned citizen cleanup failed.", {
          code: error?.message || "unknown",
        });
      }
    }
    return { checked: uids.length, purged };
  }

  return {
    purgeCitizenAccount,
    purgeOrphanedCitizens,
    releaseHandles,
    releaseStaleHandles,
  };
}
