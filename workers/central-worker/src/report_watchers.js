// "Notify me": a citizen follows any report in the feed and gets a push and an
// in-app history row each time the ward moves it forward.
//
// Firestore rules refuse every client write of `reports/{id}/watchers`, so this
// module is the only app path for a follow or an unfollow. The caller is
// derived from a verified Firebase ID token. One row per citizen sits at
// `reports/{reportId}/watchers/{uid}`; the report status worker reads those
// rows when it fans out a status update.

const FIRESTORE_BASE = "https://firestore.googleapis.com/v1";
const AUTH_BASE = "https://identitytoolkit.googleapis.com/v1";

const REPORT_ID = /^[A-Za-z0-9_-]{3,128}$/;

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
  if ("booleanValue" in field) return Boolean(field.booleanValue);
  if ("timestampValue" in field) return field.timestampValue;
  if ("nullValue" in field) return null;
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

export function createReportWatcherHandlers({
  projectId,
  accessToken,
  fetch: fetchImpl = (...args) => fetch(...args),
  now = Date.now,
  logger = console,
} = {}) {
  function documentUrl(project, path) {
    return `${FIRESTORE_BASE}/projects/${project}/databases/(default)/documents/${path}`;
  }

  function rowName(project, reportId, uid) {
    return `projects/${project}/databases/(default)/documents/reports/${reportId}/watchers/${uid}`;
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
    return Boolean(response && response.ok);
  }

  async function callerFor(request, env) {
    const idToken = readBearerToken(request);
    if (!idToken) {
      return { response: json({ error: "Sign in to follow this report." }, 401) };
    }
    const project = projectId(env);
    const token = project ? await accessToken(env) : null;
    if (!project || !token) {
      return {
        response: json(
          { error: "Notifications are not available right now." },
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
      return { response: json({ error: "Sign in again to follow." }, 401) };
    }
    const payload = await lookup.json().catch(() => null);
    const user = Array.isArray(payload?.users) ? payload.users[0] : null;
    if (!user?.localId) {
      return { response: json({ error: "Sign in again to follow." }, 401) };
    }

    // A deleted account can keep a valid ID token for up to an hour. The same
    // two checks the Firestore rules use stop it from following after deletion.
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

  /// Turns the follow on or off for one report. Sending the same state twice
  /// is a no-op, so a retried request stays consistent.
  async function setNotify(request, env) {
    if (request.method !== "POST") {
      return json({ error: "Method not allowed." }, 405);
    }
    const caller = await callerFor(request, env);
    if (caller.response) return caller.response;

    const body = await parseJson(request);
    if (!body) return json({ error: "The request could not be read." }, 400);
    const reportId = String(body.reportId || "").trim();
    if (!REPORT_ID.test(reportId)) {
      return json({ error: "A valid report id is required." }, 400);
    }
    if (typeof body.notify !== "boolean") {
      return json({ error: "Choose whether to get updates." }, 400);
    }

    const { uid, projectId: project, accessToken: token } = caller;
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

    const rowPath = `reports/${reportId}/watchers/${uid}`;
    const row = await readDocument(project, token, rowPath);
    if (row.state === "error") {
      return json({ error: "Could not load this setting. Try again." }, 502);
    }

    if (body.notify) {
      if (row.state === "found") {
        return json({ reportId, watching: true });
      }
      const ok = await commit(project, token, [
        {
          update: {
            name: rowName(project, reportId, uid),
            fields: {
              uid: { stringValue: uid },
              createdAt: { timestampValue: new Date(now()).toISOString() },
            },
          },
          currentDocument: { exists: false },
        },
      ]);
      if (!ok) {
        // A concurrent follow already created the same row: that is success.
        const again = await readDocument(project, token, rowPath);
        if (again.state === "found") return json({ reportId, watching: true });
        logger?.error?.("Follow write failed.", { code: "commit" });
        return json({ error: "Could not save this setting. Try again." }, 502);
      }
      return json({ reportId, watching: true });
    }

    if (row.state === "missing") {
      return json({ reportId, watching: false });
    }
    const ok = await commit(project, token, [
      {
        delete: rowName(project, reportId, uid),
        ...(row.document?.updateTime
          ? { currentDocument: { updateTime: row.document.updateTime } }
          : {}),
      },
    ]);
    if (!ok) {
      logger?.error?.("Unfollow write failed.", { code: "commit" });
      return json({ error: "Could not save this setting. Try again." }, 502);
    }
    return json({ reportId, watching: false });
  }

  return { setNotify };
}
