// US-34: citizen votes on a report (upvote or downvote).
//
// Firestore rules refuse every direct client write of `likedBy`, `upvoteCount`,
// `upvoteTimes`, `downvotedBy` and `downvoteCount`, so this module is the only
// app path for a vote or its removal. The caller is derived from a verified
// Firebase ID token.
//
// `likedBy` stays the upvoter list because US-27/US-28 read it for supporter
// notifications. Downvoters live only in `downvotedBy` and never enter
// `likedBy`, `upvoteCount` or `upvoteTimes`.
//
// Each citizen has one row at `reports/{id}/upvotes/{uid}`. The row's
// `voteType` is `upvote` or `downvote`; a missing `voteType` on an existing row
// means `upvote`. The collection name is historical.
//
// The rolling upvote window lives in `upvoteTimes` (epoch milliseconds inside
// the last 24 hours). Velocity is always computed from those timestamps, so it
// decays with time instead of going stale in a stored number. Downvotes never
// touch `upvoteTimes`.
//
// Every actual vote change is a single atomic commit. Both the report and the
// vote row carry an update-time or existence precondition. A lost race retries
// from a fresh read, and a repeated request is a no-op.

const FIRESTORE_BASE = "https://firestore.googleapis.com/v1";
const AUTH_BASE = "https://identitytoolkit.googleapis.com/v1";

const REPORT_ID = /^[A-Za-z0-9_-]{3,128}$/;
const VOTE_UPVOTE = "upvote";
const VOTE_DOWNVOTE = "downvote";
const VOTE_NONE = "none";

export const UPVOTE_WINDOW_MS = 24 * 60 * 60 * 1000;
export const UPVOTE_FULL_WEIGHT_MS = 6 * 60 * 60 * 1000;
export const UPVOTE_HALF_WEIGHT = 0.5;
export const MAX_RECENT_UPVOTES = 5000;
const MAX_ATTEMPTS = 5;

function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Access-Control-Allow-Origin": "*",
      "Access-Control-Allow-Headers": "Content-Type, Authorization",
      "Access-Control-Allow-Methods": "POST, OPTIONS",
    },
  });
}

function readBearerToken(request) {
  const header = request.headers.get("Authorization") || "";
  const match = /^Bearer\s+(.+)$/i.exec(header.trim());
  return match ? match[1].trim() : "";
}

async function parseJson(request) {
  try {
    return await request.json();
  } catch {
    return null;
  }
}

function fieldToJs(field) {
  if (!field || typeof field !== "object") return null;
  if ("stringValue" in field) return field.stringValue;
  if ("integerValue" in field) return Number(field.integerValue);
  if ("doubleValue" in field) return Number(field.doubleValue);
  if ("booleanValue" in field) return Boolean(field.booleanValue);
  if ("timestampValue" in field) return field.timestampValue;
  if ("nullValue" in field) return null;
  if ("arrayValue" in field) {
    return (field.arrayValue?.values || []).map(fieldToJs);
  }
  if ("mapValue" in field) return fieldsToObject(field.mapValue?.fields);
  return null;
}

function fieldsToObject(fields) {
  const result = {};
  for (const [key, value] of Object.entries(fields || {})) {
    result[key] = fieldToJs(value);
  }
  return result;
}

function stringArray(values) {
  return {
    arrayValue: values.length
      ? { values: values.map((value) => ({ stringValue: value })) }
      : {},
  };
}

function intArray(values) {
  return {
    arrayValue: values.length
      ? { values: values.map((value) => ({ integerValue: String(value) })) }
      : {},
  };
}

function safeCount(value, fallback) {
  const number = Number(value);
  if (!Number.isFinite(number)) {
    return Math.max(0, Math.trunc(Number(fallback) || 0));
  }
  return Math.max(0, Math.trunc(number));
}

/// Weighted upvotes inside the rolling window: 1.0 for an upvote younger than
/// six hours, 0.5 until twenty-four hours, and 0 after that.
export function upvoteVelocityAt(times, nowMs) {
  const now = Number(nowMs);
  let velocity = 0;
  for (const raw of Array.isArray(times) ? times : []) {
    const value = Number(raw);
    if (!Number.isFinite(value)) continue;
    const age = Math.max(0, now - value);
    if (age < UPVOTE_FULL_WEIGHT_MS) velocity += 1;
    else if (age < UPVOTE_WINDOW_MS) velocity += UPVOTE_HALF_WEIGHT;
  }
  return Math.round(velocity * 100) / 100;
}

/// Drops timestamps outside the rolling window and caps the list so one hot
/// report can never grow its document past the Firestore size limit.
function pruneUpvoteTimes(rawTimes, nowMs) {
  const times = [];
  for (const raw of Array.isArray(rawTimes) ? rawTimes : []) {
    let value = Number(raw);
    if (!Number.isFinite(value)) continue;
    if (value > nowMs) value = nowMs;
    if (nowMs - value >= UPVOTE_WINDOW_MS) continue;
    times.push(Math.trunc(value));
  }
  times.sort((a, b) => a - b);
  if (times.length > MAX_RECENT_UPVOTES) {
    return times.slice(times.length - MAX_RECENT_UPVOTES);
  }
  return times;
}

/// Removes exactly one timestamp for the departing upvote. Other voters'
/// timestamps stay untouched, even when two voters share the same millisecond.
function removeOneTimestamp(times, at) {
  const index = times.indexOf(at);
  if (index === -1) return times;
  return [...times.slice(0, index), ...times.slice(index + 1)];
}

function uniqueUids(raw) {
  const seen = new Set();
  const result = [];
  for (const value of Array.isArray(raw) ? raw : []) {
    if (typeof value !== "string") continue;
    const uid = value.trim();
    if (!uid || seen.has(uid)) continue;
    seen.add(uid);
    result.push(uid);
  }
  return result;
}

function voteRowType(data) {
  return data?.voteType === VOTE_DOWNVOTE ? VOTE_DOWNVOTE : VOTE_UPVOTE;
}

function rowPrecondition(exists, document) {
  if (!exists) return { exists: false };
  const updateTime = document?.updateTime;
  return updateTime ? { updateTime } : { exists: true };
}

export function createReportUpvoteHandlers({
  projectId,
  accessToken,
  fetch: fetchImpl = (...args) => fetch(...args),
  now = Date.now,
  logger = console,
  maxAttempts = MAX_ATTEMPTS,
} = {}) {
  function documentUrl(project, path) {
    return `${FIRESTORE_BASE}/projects/${project}/databases/(default)/documents/${path}`;
  }

  function reportName(project, reportId) {
    return `projects/${project}/databases/(default)/documents/reports/${reportId}`;
  }

  async function callerFor(request, env) {
    const idToken = readBearerToken(request);
    if (!idToken) {
      return { response: json({ error: "Sign in to upvote a report." }, 401) };
    }
    const project = projectId(env);
    const token = project ? await accessToken(env) : null;
    if (!project || !token) {
      return {
        response: json(
          { error: "Votes are not available right now." },
          500,
        ),
      };
    }

    const lookup = await fetchImpl(
      `${AUTH_BASE}/projects/${project}/accounts:lookup`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${token}`,
        },
        body: JSON.stringify({ idToken }),
      },
    ).catch(() => null);
    if (!lookup || !lookup.ok) {
      return { response: json({ error: "Sign in again to vote." }, 401) };
    }
    const payload = await lookup.json().catch(() => null);
    const user = Array.isArray(payload?.users) ? payload.users[0] : null;
    if (!user?.localId) {
      return { response: json({ error: "Sign in again to vote." }, 401) };
    }

    // A deleted account can keep a valid ID token for up to an hour. The same
    // two checks the Firestore rules use stop it from voting after deletion.
    const profile = await readDocument(project, token, `users/${user.localId}`);
    if (profile.state === "missing") {
      return {
        response: json({ error: "Use an active citizen account." }, 403),
      };
    }
    if (profile.state !== "found") {
      return {
        response: json({ error: "Could not check this account. Try again." }, 502),
      };
    }
    const deletion = await readDocument(
      project,
      token,
      `citizenDeletions/${user.localId}`,
    );
    if (deletion.state === "found") {
      return {
        response: json({ error: "Use an active citizen account." }, 403),
      };
    }
    if (deletion.state !== "missing") {
      return {
        response: json({ error: "Could not check this account. Try again." }, 502),
      };
    }

    return { uid: String(user.localId), accessToken: token, projectId: project };
  }

  async function readDocument(project, token, path) {
    const response = await fetchImpl(documentUrl(project, path), {
      headers: { Authorization: `Bearer ${token}` },
    }).catch(() => null);
    if (!response) return { state: "error" };
    if (response.status === 404) return { state: "missing" };
    if (!response.ok) return { state: "error" };
    const document = await response.json().catch(() => null);
    if (!document) return { state: "error" };
    return {
      state: "found",
      document,
      data: fieldsToObject(document.fields),
    };
  }

  async function commit(project, token, writes) {
    const response = await fetchImpl(
      `${FIRESTORE_BASE}/projects/${project}/databases/(default)/documents:commit`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${token}`,
        },
        body: JSON.stringify({ writes }),
      },
    ).catch(() => null);
    if (!response) return { ok: false, conflict: true };
    if (!response.ok) {
      const detail = await response.json().catch(() => null);
      const status = String(detail?.error?.status || "");
      const conflict =
        response.status === 409 ||
        response.status === 412 ||
        response.status === 400 ||
        status === "FAILED_PRECONDITION" ||
        status === "ABORTED" ||
        status === "ALREADY_EXISTS";
      return { ok: false, conflict };
    }
    const payload = await response.json().catch(() => null);
    return {
      ok: true,
      updateTime:
        payload?.writeResults?.[0]?.updateTime ||
        payload?.commitTime ||
        new Date(now()).toISOString(),
    };
  }

  function reportResponse(
    reportId,
    { vote, likedBy, downvotedBy, times, storedUpCount, storedDownCount },
  ) {
    const upvoteCount = Math.max(
      safeCount(storedUpCount, 0),
      likedBy.length,
    );
    const downvoteCount = Math.max(
      safeCount(storedDownCount, 0),
      downvotedBy.length,
    );
    return {
      report: {
        id: reportId,
        vote,
        upvoted: vote === VOTE_UPVOTE,
        downvoted: vote === VOTE_DOWNVOTE,
        upvoteCount,
        downvoteCount,
        upvoteTimes: times,
        upvoteVelocity: upvoteVelocityAt(times, now()),
      },
    };
  }

  function rowFieldsFor(uid, voteType, at, legacyBackfill) {
    const fields = {
      uid: { stringValue: uid },
      voteType: { stringValue: voteType },
    };
    if (legacyBackfill) {
      fields.legacy = { booleanValue: true };
      fields.createdAtMs = { integerValue: "0" };
      return {
        fields,
        fieldPaths: ["uid", "voteType", "legacy", "createdAtMs"],
      };
    }
    fields.createdAt = { timestampValue: new Date(at).toISOString() };
    fields.createdAtMs = { integerValue: String(at) };
    return {
      fields,
      fieldPaths: ["uid", "voteType", "createdAt", "createdAtMs"],
    };
  }

  async function handleVote(request, env, { legacy }) {
    if (request.method !== "POST") {
      return json({ error: "Method not allowed." }, 405);
    }
    const caller = await callerFor(request, env);
    if (caller.response) return caller.response;

    const body = await parseJson(request);
    if (!body) return json({ error: "The vote could not be read." }, 400);
    const reportId = String(body.reportId || "").trim();
    if (!REPORT_ID.test(reportId)) {
      return json({ error: "A valid report id is required." }, 400);
    }

    let desired;
    if (legacy) {
      if (typeof body.upvote !== "boolean") {
        return json({ error: "Choose whether to upvote or remove it." }, 400);
      }
      desired = body.upvote ? VOTE_UPVOTE : VOTE_NONE;
    } else {
      const value = body.vote;
      if (
        value !== VOTE_UPVOTE &&
        value !== VOTE_DOWNVOTE &&
        value !== VOTE_NONE
      ) {
        return json({ error: "Choose upvote, downvote or none." }, 400);
      }
      desired = value;
    }

    const { uid, projectId: project, accessToken: token } = caller;
    const voteDocPath = `reports/${reportId}/upvotes/${uid}`;
    const voteDocName = `projects/${project}/databases/(default)/documents/${voteDocPath}`;

    for (let attempt = 0; attempt < maxAttempts; attempt += 1) {
      const loaded = await readDocument(project, token, `reports/${reportId}`);
      if (loaded.state === "missing") {
        return json({ error: "This report is no longer available." }, 404);
      }
      if (loaded.state !== "found") {
        return json({ error: "Could not load this report. Try again." }, 502);
      }
      if (loaded.data.status === "cancelled") {
        return json({ error: "This report is no longer available." }, 409);
      }

      const reportUpdateTime = loaded.document?.updateTime;
      const likedBy = uniqueUids(loaded.data.likedBy);
      const downvotedBy = uniqueUids(loaded.data.downvotedBy);
      const storedUpCount = safeCount(
        typeof loaded.data.upvoteCount === "number"
          ? loaded.data.upvoteCount
          : typeof loaded.data.upvotes === "number"
            ? loaded.data.upvotes
            : likedBy.length,
        likedBy.length,
      );
      const rawDownCount = loaded.data.downvoteCount;
      const rawDownList = Array.isArray(loaded.data.downvotedBy)
        ? loaded.data.downvotedBy
        : [];
      const storedDownCount = safeCount(
        typeof rawDownCount === "number" ? rawDownCount : downvotedBy.length,
        downvotedBy.length,
      );
      const downListNeedsRepair = rawDownList.length !== downvotedBy.length;
      const downCountNeedsRepair =
        downListNeedsRepair ||
        (typeof rawDownCount === "number" &&
          (!Number.isFinite(rawDownCount) ||
            rawDownCount < 0 ||
            Math.trunc(rawDownCount) !== rawDownCount ||
            Math.trunc(rawDownCount) < downvotedBy.length));
      const legacyUpvoteExtra = Math.max(0, storedUpCount - likedBy.length);
      // Base the offset on the raw list length so duplicate entries in a
      // damaged list are removed, not preserved as a fake legacy offset.
      const legacyDownvoteExtra = Math.max(
        0,
        storedDownCount - rawDownList.length,
      );
      const at = Math.trunc(now());
      const rawTimes = pruneUpvoteTimes(loaded.data.upvoteTimes, at);

      const voteDoc = await readDocument(project, token, voteDocPath);
      if (voteDoc.state === "error") {
        return json({ error: "Could not load this vote. Try again." }, 502);
      }
      const hasVoteDoc = voteDoc.state === "found";
      const existingRowType = hasVoteDoc ? voteRowType(voteDoc.data) : null;
      const rowCreatedAtMs =
        hasVoteDoc && Number.isFinite(Number(voteDoc.data?.createdAtMs))
          ? Math.trunc(Number(voteDoc.data.createdAtMs))
          : 0;
      const wasUpvoted = likedBy.includes(uid);
      const wasDownvoted = downvotedBy.includes(uid);

      const downNeedsRepair = downListNeedsRepair || downCountNeedsRepair;
      const alreadyDesired =
        desired === VOTE_NONE
          ? !wasUpvoted && !wasDownvoted && !hasVoteDoc && !downNeedsRepair
          : desired === VOTE_UPVOTE
            ? wasUpvoted &&
              !wasDownvoted &&
              hasVoteDoc &&
              existingRowType === VOTE_UPVOTE &&
              !downNeedsRepair
            : wasDownvoted &&
              !wasUpvoted &&
              hasVoteDoc &&
              existingRowType === VOTE_DOWNVOTE &&
              !downNeedsRepair;

      if (alreadyDesired) {
        return json(
          reportResponse(reportId, {
            vote: desired === VOTE_NONE ? null : desired,
            likedBy,
            downvotedBy,
            times: rawTimes,
            storedUpCount,
            storedDownCount,
          }),
        );
      }

      let nextLikedBy = likedBy;
      let nextDownvotedBy = downvotedBy;
      let nextTimes = rawTimes;
      let upvoteChanged = false;
      let downvoteChanged = downNeedsRepair;

      // Leaving an upvote removes only this user's own vote row timestamp.
      if (wasUpvoted && desired !== VOTE_UPVOTE) {
        nextLikedBy = likedBy.filter((value) => value !== uid);
        upvoteChanged = true;
        if (
          existingRowType === VOTE_UPVOTE &&
          rowCreatedAtMs > 0
        ) {
          nextTimes = removeOneTimestamp(rawTimes, rowCreatedAtMs);
        }
      }
      if (wasDownvoted && desired !== VOTE_DOWNVOTE) {
        nextDownvotedBy = downvotedBy.filter((value) => value !== uid);
        downvoteChanged = true;
      }

      const addingUpvote = desired === VOTE_UPVOTE && !wasUpvoted;
      const addingDownvote = desired === VOTE_DOWNVOTE && !wasDownvoted;
      if (addingUpvote) {
        nextLikedBy = [...nextLikedBy, uid];
        upvoteChanged = true;
        nextTimes = pruneUpvoteTimes([...nextTimes, at], at);
      }
      if (addingDownvote) {
        nextDownvotedBy = [...nextDownvotedBy, uid];
        downvoteChanged = true;
      }

      const nextStoredUpCount = upvoteChanged
        ? nextLikedBy.length + legacyUpvoteExtra
        : storedUpCount;
      const nextStoredDownCount = downvoteChanged
        ? nextDownvotedBy.length + legacyDownvoteExtra
        : storedDownCount;

      const writes = [];
      if (upvoteChanged || downvoteChanged) {
        if (!reportUpdateTime) {
          logger?.error?.("Vote write missing report precondition.", {
            code: "precondition",
          });
          return json({ error: "Could not save the vote. Try again." }, 502);
        }
        const fields = {};
        const fieldPaths = [];
        if (upvoteChanged) {
          fields.likedBy = stringArray(nextLikedBy);
          fields.upvoteCount = { integerValue: String(nextStoredUpCount) };
          fields.upvoteTimes = intArray(nextTimes);
          fieldPaths.push("likedBy", "upvoteCount", "upvoteTimes");
        }
        if (downvoteChanged) {
          fields.downvotedBy = stringArray(nextDownvotedBy);
          fields.downvoteCount = { integerValue: String(nextStoredDownCount) };
          fieldPaths.push("downvotedBy", "downvoteCount");
        }
        writes.push({
          update: { name: reportName(project, reportId), fields },
          updateMask: { fieldPaths },
          currentDocument: { updateTime: reportUpdateTime },
        });
      }

      if (desired === VOTE_NONE) {
        if (hasVoteDoc) {
          writes.push({
            delete: voteDocName,
            currentDocument: rowPrecondition(true, voteDoc.document),
          });
        }
      } else {
        // A new or changed vote replaces the row. A row repair for a legacy
        // list entry already on the report keeps the legacy marker instead of
        // inventing a new timestamp or count.
        const needsRowWrite =
          addingUpvote ||
          addingDownvote ||
          !hasVoteDoc ||
          existingRowType !== desired;
        if (needsRowWrite) {
          const legacyBackfill = !addingUpvote && !addingDownvote;
          const row = rowFieldsFor(uid, desired, at, legacyBackfill);
          writes.push({
            update: { name: voteDocName, fields: row.fields },
            updateMask: { fieldPaths: row.fieldPaths },
            currentDocument: rowPrecondition(hasVoteDoc, voteDoc.document),
          });
        }
      }

      if (!writes.length) {
        return json(
          reportResponse(reportId, {
            vote: desired === VOTE_NONE ? null : desired,
            likedBy,
            downvotedBy,
            times: rawTimes,
            storedUpCount,
            storedDownCount,
          }),
        );
      }

      const result = await commit(project, token, writes);
      if (result.ok) {
        return json(
          reportResponse(reportId, {
            vote: desired === VOTE_NONE ? null : desired,
            likedBy: nextLikedBy,
            downvotedBy: nextDownvotedBy,
            times: nextTimes,
            storedUpCount: nextStoredUpCount,
            storedDownCount: nextStoredDownCount,
          }),
        );
      }
      if (!result.conflict) {
        logger?.error?.("Vote write failed.", { code: "commit" });
        return json({ error: "Could not save the vote. Try again." }, 502);
      }
      // A concurrent report or vote-row write moved state. Re-read and retry.
    }

    return json(
      { error: "This report changed. Refresh and try again.", code: "conflict" },
      409,
    );
  }

  return {
    toggleUpvote: (request, env) => handleVote(request, env, { legacy: true }),
    castVote: (request, env) => handleVote(request, env, { legacy: false }),
  };
}
