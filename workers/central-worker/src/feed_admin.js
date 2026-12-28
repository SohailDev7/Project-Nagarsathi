// Super admin feed post deletion.
// Removes one report with its comments, likes and uploaded media. The post is
// found by its document id or by the short tracking code (`NS-XXXXXX`).

export function createFeedAdminHandlers({
  json,
  parseJson,
  readServiceAccount,
  getGoogleAccessToken,
  verifyStaffManager,
  firestoreGetDocument,
  destroyCloudinaryUrls,
}) {
// ─── Feed post deletion (super admin) ────────────────────────────────────
//
// Removes one feed post (a report) with its comments and uploaded media.
// The post is found by its document id or by the short tracking code shown in
// the app (`NS-XXXXXX`), which is derived from the id with FNV-1a.

const TRACKING_ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";

function trackingCodeForId(reportId) {
  let hash = 0x811c9dc5;
  for (let index = 0; index < reportId.length; index += 1) {
    hash ^= reportId.charCodeAt(index);
    hash = Math.imul(hash, 0x01000193) >>> 0;
  }
  let value = hash;
  let code = "";
  for (let index = 0; index < 6; index += 1) {
    code += TRACKING_ALPHABET[value % TRACKING_ALPHABET.length];
    value = Math.floor(value / TRACKING_ALPHABET.length);
  }
  return `NS-${code}`;
}

async function resolveReportIdByTrackingCode(env, accessToken, code) {
  const account = readServiceAccount(env);
  if (!account?.project_id) return null;
  const response = await fetch(
    `https://firestore.googleapis.com/v1/projects/${account.project_id}/databases/(default)/documents:runQuery`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${accessToken}`,
      },
      body: JSON.stringify({
        structuredQuery: {
          from: [{ collectionId: "reports" }],
          orderBy: [{ field: { fieldPath: "createdAt" }, direction: "DESCENDING" }],
          limit: 500,
        },
      }),
    },
  );
  if (!response.ok) return null;
  const rows = await response.json().catch(() => null);
  for (const row of Array.isArray(rows) ? rows : []) {
    const name = String(row?.document?.name || "");
    const id = name.split("/").pop();
    if (id && trackingCodeForId(id) === code) return id;
  }
  return null;
}

async function deleteReportSubcollections(env, accessToken, reportId) {
  const account = readServiceAccount(env);
  if (!account?.project_id) return;
  const base = `https://firestore.googleapis.com/v1/projects/${account.project_id}/databases/(default)/documents`;
  const headers = {
    "Content-Type": "application/json",
    Authorization: `Bearer ${accessToken}`,
  };
  const idsResponse = await fetch(
    `${base}/reports/${encodeURIComponent(reportId)}:listCollectionIds`,
    { method: "POST", headers, body: JSON.stringify({ pageSize: 100 }) },
  ).catch(() => null);
  if (!idsResponse || !idsResponse.ok) return;
  const payload = await idsResponse.json().catch(() => null);
  for (const collectionId of payload?.collectionIds || []) {
    let pageToken = "";
    do {
      const query = pageToken
        ? `?pageSize=200&pageToken=${encodeURIComponent(pageToken)}`
        : "?pageSize=200";
      const listResponse = await fetch(
        `${base}/reports/${encodeURIComponent(reportId)}/${encodeURIComponent(collectionId)}${query}`,
        { headers: { Authorization: `Bearer ${accessToken}` } },
      ).catch(() => null);
      if (!listResponse || !listResponse.ok) break;
      const list = await listResponse.json().catch(() => null);
      for (const doc of list?.documents || []) {
        if (!doc?.name) continue;
        await fetch(`https://firestore.googleapis.com/v1/${doc.name}`, {
          method: "DELETE",
          headers: { Authorization: `Bearer ${accessToken}` },
        }).catch(() => {});
      }
      pageToken = list?.nextPageToken || "";
    } while (pageToken);
  }
}

async function deleteFeedPost(request, env) {
  const accessToken = await getGoogleAccessToken(env);
  if (!accessToken) {
    return json({ error: "Server is not configured." }, 500);
  }
  const caller = await verifyStaffManager(request, env, accessToken);
  if (caller.error) return caller.error;

  const body = (await parseJson(request)) || {};
  if (body?.confirm !== true) {
    return json({ error: "Confirm permanent post deletion." }, 400);
  }

  let reportId = String(body?.reportId || "").trim();
  const trackingCode = String(body?.trackingCode || "").trim().toUpperCase();
  if (reportId && !/^[A-Za-z0-9_-]{3,128}$/.test(reportId)) {
    return json({ error: "Enter a valid report ID." }, 400);
  }
  if (!reportId && trackingCode) {
    if (!/^NS-[0-9A-HJKMNP-TV-Z]{6}$/.test(trackingCode)) {
      return json({ error: "Enter a valid tracking code, for example NS-AB12CD." }, 400);
    }
    reportId = (await resolveReportIdByTrackingCode(env, accessToken, trackingCode)) || "";
  }
  if (!reportId) {
    return json({ error: "Enter the post tracking code or report ID." }, 400);
  }

  const report = await firestoreGetDocument(env, accessToken, `reports/${reportId}`);
  if (!report?.name) {
    return json({ error: "No feed post was found for that code or ID." }, 404);
  }

  const fields = report.fields || {};
  const mediaUrls = new Set();
  const pushUrl = (value) => {
    if (typeof value === "string" && /^https?:\/\//i.test(value.trim())) {
      mediaUrls.add(value.trim());
    }
  };
  for (const key of ["photoUrls", "photoThumbnails"]) {
    for (const entry of fields[key]?.arrayValue?.values || []) {
      pushUrl(entry?.stringValue);
    }
  }
  for (const key of ["photoUrl", "thumbnailUrl", "videoUrl", "voiceNoteUrl"]) {
    pushUrl(fields[key]?.stringValue);
  }

  await deleteReportSubcollections(env, accessToken, reportId);
  const deleted = await fetch(
    `https://firestore.googleapis.com/v1/${report.name}`,
    { method: "DELETE", headers: { Authorization: `Bearer ${accessToken}` } },
  ).catch(() => null);
  if (!deleted || (!deleted.ok && deleted.status !== 404)) {
    return json({ error: "Could not delete the feed post. Try again." }, 500);
  }

  const mediaDeleted = mediaUrls.size
    ? await destroyCloudinaryUrls(env, [...mediaUrls]).catch(() => 0)
    : 0;
  return json({ deleted: true, reportId, mediaDeleted });
}


  return {
    trackingCodeForId,
    resolveReportIdByTrackingCode,
    deleteReportSubcollections,
    deleteFeedPost,
  };
}
