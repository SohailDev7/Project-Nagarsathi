// US-19: the author's edit and withdrawal of their own report.
//
// Firestore rules refuse every client update of /reports, so this module is the
// only writer for those two actions. It derives the caller from a verified
// Firebase ID token (Identity Toolkit), re-checks that the report is still
// "reported" — the ward has not accepted it yet — and commits the change with
// the document's updateTime as a precondition, so a ward transition that lands
// between the read and the write is never overwritten.

import { identitySecret, identityTagForUid } from "./anonymous_identity.js";

const FIRESTORE_BASE = "https://firestore.googleapis.com/v1";
const AUTH_BASE = "https://identitytoolkit.googleapis.com/v1";

const MIN_DESCRIPTION = 15;
const MAX_DESCRIPTION = 500;
const MAX_PHOTOS = 5;
const MAX_REASON = 300;
const MAX_URL_LENGTH = 2048;
const REPORT_ID = /^[A-Za-z0-9_-]{3,128}$/;
const CLOUDINARY_HOST = "res.cloudinary.com";

const STATUS_REPORTED = "reported";
const STATUS_CANCELLED = "cancelled";
const STATUS_RESOLVED = "resolved";
const STATUS_DISPUTED = "disputed";

// US-41: a resolved report can be re-opened by its author for this long after
// `resolvedAt`. Keep it in step with `SubmittedReport.reopenWindow` in
// lib/model/civic_report.dart.
const REOPEN_WINDOW_HOURS = 48;
const REOPEN_WINDOW_MS = REOPEN_WINDOW_HOURS * 60 * 60 * 1000;
const MIN_REOPEN_EXPLANATION = 10;
const MAX_REOPEN_EXPLANATION = 500;

// A withdrawn report stays restorable from My reports for this long. The app
// shows the same window, and this is the side that actually enforces it.
const RESTORE_WINDOW_DAYS = 10;
const RESTORE_WINDOW_MS = RESTORE_WINDOW_DAYS * 24 * 60 * 60 * 1000;

// Categories have two levels: a ward desk (the parent group) and a subcategory
// under it. The desk is chosen here, so a modified app cannot route a report to
// a different ward desk. Only the parent is validated against a fixed list;
// the subcategory is a super-admin-managed key, checked for shape only.
const DESKS = new Set([
  "roads",
  "sanitation",
  "electricity",
  "water",
  "drainage",
  "parks",
  "general",
]);

// App versions before the two-level catalogue sent one of the seven original
// category keys. Their reports still edit and keep the same desk.
const LEGACY_CATEGORY_DESKS = new Map([
  ["pothole", "roads"],
  ["waste", "sanitation"],
  ["streetlight", "electricity"],
  ["water", "water"],
  ["sewer", "drainage"],
  ["tree", "parks"],
  ["other", "general"],
]);

// Same shape the app writes for a subcategory key.
const SUBCATEGORY_KEY = /^[a-z0-9_]{1,40}$/;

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

// Only assets the app uploaded through its unsigned Cloudinary preset are
// accepted, so a report cannot be edited to point at an arbitrary host.
function httpsCloudinaryUrl(value) {
  if (typeof value !== "string") return null;
  const trimmed = value.trim();
  if (!trimmed || trimmed.length > MAX_URL_LENGTH) return null;
  let parsed;
  try {
    parsed = new URL(trimmed);
  } catch {
    return null;
  }
  if (parsed.protocol !== "https:") return null;
  if (parsed.hostname !== CLOUDINARY_HOST) return null;
  return trimmed;
}

function readSinglePhoto(raw) {
  if (!raw || typeof raw !== "object") {
    return {
      photo: null,
      error: "Add a fresh photo that shows the problem remains.",
    };
  }
  const url = httpsCloudinaryUrl(raw.url);
  const thumbnailUrl = httpsCloudinaryUrl(raw.thumbnailUrl ?? raw.url);
  if (!url || !thumbnailUrl) {
    return {
      photo: null,
      error: "One of the photos is not a NagarSathi upload.",
    };
  }
  return { photo: { url, thumbnailUrl }, error: null };
}

function readPhotos(raw) {
  if (raw === undefined) return { photos: [], error: null };
  if (!Array.isArray(raw)) {
    return { photos: [], error: "The photos are invalid." };
  }
  if (raw.length > MAX_PHOTOS) {
    return {
      photos: [],
      error: `A report can keep at most ${MAX_PHOTOS} photos.`,
    };
  }
  const photos = [];
  for (const entry of raw) {
    if (!entry || typeof entry !== "object") {
      return { photos: [], error: "The photos are invalid." };
    }
    const url = httpsCloudinaryUrl(entry.url);
    const thumbnailUrl = httpsCloudinaryUrl(entry.thumbnailUrl ?? entry.url);
    if (!url || !thumbnailUrl) {
      return {
        photos: [],
        error: "One of the photos is not a NagarSathi upload.",
      };
    }
    photos.push({ url, thumbnailUrl });
  }
  return { photos, error: null };
}

export function createReportEditHandlers({
  projectId,
  accessToken,
  fetch: fetchImpl = (...args) => fetch(...args),
  now = Date.now,
  logger = console,
  destroyMedia = null,
}) {
  function documentUrl(project, reportId) {
    return `${FIRESTORE_BASE}/projects/${project}/databases/(default)/documents/reports/${encodeURIComponent(reportId)}`;
  }

  // The ID token is validated by Identity Toolkit, so the uid comes from
  // Firebase and never from the request body.
  async function callerFor(request, env) {
    const idToken = readBearerToken(request);
    if (!idToken) {
      return { response: json({ error: "Sign in to change a report." }, 401) };
    }
    const project = projectId(env);
    const token = project ? await accessToken(env) : null;
    if (!project || !token) {
      return {
        response: json(
          { error: "Report changes are not available right now." },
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
      return { response: json({ error: "Sign in again to change a report." }, 401) };
    }

    const payload = await lookup.json().catch(() => null);
    const user = Array.isArray(payload?.users) ? payload.users[0] : null;
    if (!user || !user.localId) {
      return { response: json({ error: "Sign in again to change a report." }, 401) };
    }

    return { uid: user.localId, accessToken: token, projectId: project };
  }

  async function loadReport(caller, reportId) {
    const response = await fetchImpl(documentUrl(caller.projectId, reportId), {
      headers: { Authorization: `Bearer ${caller.accessToken}` },
    }).catch(() => null);
    if (!response) return { missing: false, document: null, data: null };
    if (response.status === 404) {
      return { missing: true, document: null, data: null };
    }
    if (!response.ok) return { missing: false, document: null, data: null };

    const document = await response.json().catch(() => null);
    if (!document) return { missing: false, document: null, data: null };
    return {
      missing: false,
      document,
      data: fieldsToObject(document.fields),
    };
  }

  // US-35: an anonymous report has no plain UID. Its owner is proven by the
  // keyed identity tag minted with the encrypted identity, so only the same
  // citizen passes.
  async function isAuthor(data, uid, env) {
    if (
      data.reporterId === uid ||
      data.userId === uid ||
      data.authorId === uid
    ) {
      return true;
    }
    if (data.isAnonymous !== true || typeof data.identityTag !== "string") {
      return false;
    }
    const tag = await identityTagForUid(identitySecret(env), uid);
    return Boolean(tag) && data.identityTag === tag;
  }

  // Ownership and the ward's acceptance are decided on the stored document,
  // never on anything the app claims.
  async function authorCheck(data, uid, env) {
    if (!(await isAuthor(data, uid, env))) {
      return json({ error: "This report is not yours." }, 403);
    }
    if (data.status !== STATUS_REPORTED) {
      return json(
        {
          error: "The ward has already accepted this report.",
          code: "locked",
        },
        409,
      );
    }
    return null;
  }

  async function writeReport(
    env,
    caller,
    reportId,
    document,
    fields,
    extraWrites = [],
  ) {
    const write = {
      update: {
        name: `projects/${caller.projectId}/databases/(default)/documents/reports/${reportId}`,
        fields,
      },
      updateMask: { fieldPaths: Object.keys(fields) },
      updateTransforms: [
        { fieldPath: "updatedAt", setToServerValue: "REQUEST_TIME" },
      ],
    };
    if (document?.updateTime) {
      write.currentDocument = { updateTime: document.updateTime };
    }

    const response = await fetchImpl(
      `${FIRESTORE_BASE}/projects/${caller.projectId}/databases/(default)/documents:commit`,
      {
        method: "POST",
        headers: {
          Authorization: `Bearer ${caller.accessToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ writes: [write, ...extraWrites] }),
      },
    );
    if (!response.ok) {
      const detail = await response.json().catch(() => null);
      const status = String(detail?.error?.status || "");
      if (
        response.status === 409 ||
        response.status === 412 ||
        response.status === 400 ||
        status === "FAILED_PRECONDITION" ||
        status === "ABORTED"
      ) {
        return { conflict: true, updatedAt: null };
      }
      throw new Error(`firestore-commit-${response.status}`);
    }

    const payload = await response.json().catch(() => null);
    return {
      conflict: false,
      updatedAt:
        payload?.writeResults?.[0]?.updateTime ||
        payload?.commitTime ||
        new Date(now()).toISOString(),
    };
  }

  // Deleting a report document leaves its subcollections behind in Firestore.
  // US-34 upvotes live at `reports/{id}/upvotes/{uid}`, so walk the report's
  // collection ids and remove every child document as well. Best effort: the
  // parent is already gone and the caller sees a successful delete.
  async function deleteReportSubcollections(caller, reportId) {
    const base = `${FIRESTORE_BASE}/projects/${caller.projectId}/databases/(default)/documents`;
    const headers = {
      "Content-Type": "application/json",
      Authorization: `Bearer ${caller.accessToken}`,
    };
    const reportPath = `reports/${encodeURIComponent(reportId)}`;
    const idsResponse = await fetchImpl(`${base}/${reportPath}:listCollectionIds`, {
      method: "POST",
      headers,
      body: JSON.stringify({ pageSize: 100 }),
    }).catch(() => null);
    if (!idsResponse || !idsResponse.ok) return;
    const payload = await idsResponse.json().catch(() => null);
    for (const collectionId of payload?.collectionIds || []) {
      let pageToken = "";
      do {
        const query = pageToken
          ? `?pageSize=200&pageToken=${encodeURIComponent(pageToken)}`
          : "?pageSize=200";
        const listResponse = await fetchImpl(
          `${base}/${reportPath}/${encodeURIComponent(collectionId)}${query}`,
          { headers: { Authorization: `Bearer ${caller.accessToken}` } },
        ).catch(() => null);
        if (!listResponse || !listResponse.ok) break;
        const list = await listResponse.json().catch(() => null);
        for (const doc of list?.documents || []) {
          if (!doc?.name) continue;
          await fetchImpl(
            `https://firestore.googleapis.com/v1/${doc.name}`,
            {
              method: "DELETE",
              headers: { Authorization: `Bearer ${caller.accessToken}` },
            },
          ).catch(() => {});
        }
        pageToken = list?.nextPageToken || "";
      } while (pageToken);
    }
  }

  async function editReport(request, env) {
    const caller = await callerFor(request, env);
    if (caller.response) return caller.response;

    const body = await parseJson(request);
    if (!body) return json({ error: "The change could not be read." }, 400);

    const reportId = String(body.reportId || "").trim();
    if (!REPORT_ID.test(reportId)) {
      return json({ error: "A valid report id is required." }, 400);
    }

    const rawCategory = String(body.category || "").trim();
    const rawSubcategory = String(body.subcategory || "").trim();
    // A current client sends the parent desk plus the subcategory. An older
    // one sends the single original key as `category`.
    const desk = DESKS.has(rawCategory)
      ? rawCategory
      : LEGACY_CATEGORY_DESKS.get(rawCategory) || "";
    const subcategory = DESKS.has(rawCategory) ? rawSubcategory : rawCategory;
    if (!desk) return json({ error: "Choose a valid category." }, 400);
    if (subcategory && !SUBCATEGORY_KEY.test(subcategory)) {
      return json({ error: "Choose a valid category." }, 400);
    }

    const description =
      typeof body.description === "string" ? body.description.trim() : "";
    if (description.length < MIN_DESCRIPTION) {
      return json(
        {
          error: `The description must be at least ${MIN_DESCRIPTION} characters.`,
        },
        400,
      );
    }
    if (description.length > MAX_DESCRIPTION) {
      return json(
        {
          error: `The description must be at most ${MAX_DESCRIPTION} characters.`,
        },
        400,
      );
    }

    const { photos, error: photoError } = readPhotos(body.photos);
    if (photoError) return json({ error: photoError }, 400);

    const loaded = await loadReport(caller, reportId);
    if (loaded.missing) {
      return json({ error: "This report is no longer available." }, 404);
    }
    if (!loaded.data) {
      return json({ error: "Could not load this report. Try again." }, 502);
    }

    const refused = await authorCheck(loaded.data, caller.uid, env);
    if (refused) return refused;

    const urls = photos.map((photo) => photo.url);
    const thumbnails = photos.map((photo) => photo.thumbnailUrl);
    const revision = Number(loaded.data.revision || 0) + 1;
    const fields = {
      category: { stringValue: desk },
      ...(subcategory ? { subcategory: { stringValue: subcategory } } : {}),
      desk: { stringValue: desk },
      description: { stringValue: description },
      photoUrl: urls.length ? { stringValue: urls[0] } : { nullValue: null },
      thumbnailUrl: thumbnails.length
        ? { stringValue: thumbnails[0] }
        : { nullValue: null },
      photoUrls: stringArray(urls),
      photoThumbnails: stringArray(thumbnails),
      photoCount: { integerValue: String(urls.length) },
      status: { stringValue: STATUS_REPORTED },
      revision: { integerValue: String(revision) },
      editedAt: { timestampValue: new Date(now()).toISOString() },
    };

    let written;
    try {
      written = await writeReport(
        env,
        caller,
        reportId,
        loaded.document,
        fields,
      );
    } catch (error) {
      logger.error("Report edit failed.", {
        code: String(error?.message || error),
      });
      return json({ error: "Could not save the change. Try again." }, 502);
    }
    if (written.conflict) {
      return json(
        { error: "This report changed. Refresh and try again.", code: "conflict" },
        409,
      );
    }

    return json({
      report: {
        id: reportId,
        status: STATUS_REPORTED,
        revision,
        updatedAt: written.updatedAt,
        photoUrls: urls,
        photoThumbnails: thumbnails,
        cancellationReason: null,
      },
    });
  }

  async function withdrawReport(request, env) {
    const caller = await callerFor(request, env);
    if (caller.response) return caller.response;

    const body = await parseJson(request);
    if (!body) return json({ error: "The change could not be read." }, 400);

    const reportId = String(body.reportId || "").trim();
    if (!REPORT_ID.test(reportId)) {
      return json({ error: "A valid report id is required." }, 400);
    }

    const reason =
      typeof body.reason === "string" ? body.reason.trim() : "";
    if (reason.length > MAX_REASON) {
      return json(
        { error: `The reason must be at most ${MAX_REASON} characters.` },
        400,
      );
    }

    const loaded = await loadReport(caller, reportId);
    if (loaded.missing) {
      return json({ error: "This report is no longer available." }, 404);
    }
    if (!loaded.data) {
      return json({ error: "Could not load this report. Try again." }, 502);
    }

    const refused = await authorCheck(loaded.data, caller.uid, env);
    if (refused) return refused;

    const revision = Number(loaded.data.revision || 0) + 1;
    const cancelledAt = new Date(now()).toISOString();
    const fields = {
      status: { stringValue: STATUS_CANCELLED },
      cancellationReason: reason
        ? { stringValue: reason }
        : { nullValue: null },
      cancelledAt: { timestampValue: cancelledAt },
      revision: { integerValue: String(revision) },
    };

    let written;
    try {
      written = await writeReport(
        env,
        caller,
        reportId,
        loaded.document,
        fields,
      );
    } catch (error) {
      logger.error("Report withdrawal failed.", {
        code: String(error?.message || error),
      });
      return json({ error: "Could not save the change. Try again." }, 502);
    }
    if (written.conflict) {
      return json(
        { error: "This report changed. Refresh and try again.", code: "conflict" },
        409,
      );
    }

    return json({
      report: {
        id: reportId,
        status: STATUS_CANCELLED,
        revision,
        updatedAt: written.updatedAt,
        photoUrls: Array.isArray(loaded.data.photoUrls)
          ? loaded.data.photoUrls
          : [],
        photoThumbnails: Array.isArray(loaded.data.photoThumbnails)
          ? loaded.data.photoThumbnails
          : [],
        cancellationReason: reason || null,
        cancelledAt,
      },
    });
  }

  // A withdrawn report can be put back on the feed by its author, but only
  // while the restore window is open. The window is measured on the stored
  // cancelledAt, so it cannot be extended from the app.
  async function restoreReport(request, env) {
    const caller = await callerFor(request, env);
    if (caller.response) return caller.response;

    const body = await parseJson(request);
    if (!body) return json({ error: "The change could not be read." }, 400);

    const reportId = String(body.reportId || "").trim();
    if (!REPORT_ID.test(reportId)) {
      return json({ error: "A valid report id is required." }, 400);
    }

    const loaded = await loadReport(caller, reportId);
    if (loaded.missing) {
      return json({ error: "This report is no longer available." }, 404);
    }
    if (!loaded.data) {
      return json({ error: "Could not load this report. Try again." }, 502);
    }

    if (!(await isAuthor(loaded.data, caller.uid, env))) {
      return json({ error: "This report is not yours." }, 403);
    }
    if (loaded.data.status !== STATUS_CANCELLED) {
      return json({ error: "This report is not withdrawn." }, 409);
    }

    const cancelledAtMs = Date.parse(loaded.data.cancelledAt || "");
    if (!Number.isFinite(cancelledAtMs)) {
      return json({ error: "This report can no longer be restored." }, 409);
    }
    if (now() - cancelledAtMs > RESTORE_WINDOW_MS) {
      return json(
        {
          error: `The ${RESTORE_WINDOW_DAYS}-day restore window for this report has ended.`,
          code: "expired",
        },
        409,
      );
    }

    const revision = Number(loaded.data.revision || 0) + 1;
    const fields = {
      status: { stringValue: STATUS_REPORTED },
      cancellationReason: { nullValue: null },
      cancelledAt: { nullValue: null },
      restoredAt: { timestampValue: new Date(now()).toISOString() },
      revision: { integerValue: String(revision) },
    };

    let written;
    try {
      written = await writeReport(
        env,
        caller,
        reportId,
        loaded.document,
        fields,
      );
    } catch (error) {
      logger.error("Report restore failed.", {
        code: String(error?.message || error),
      });
      return json({ error: "Could not save the change. Try again." }, 502);
    }
    if (written.conflict) {
      return json(
        { error: "This report changed. Refresh and try again.", code: "conflict" },
        409,
      );
    }

    return json({
      report: {
        id: reportId,
        status: STATUS_REPORTED,
        revision,
        updatedAt: written.updatedAt,
        photoUrls: Array.isArray(loaded.data.photoUrls)
          ? loaded.data.photoUrls
          : [],
        photoThumbnails: Array.isArray(loaded.data.photoThumbnails)
          ? loaded.data.photoThumbnails
          : [],
        cancellationReason: null,
        cancelledAt: null,
      },
    });
  }

  // Permanently removes one of the author's own reports: the Firestore
  // document and every Cloudinary asset it referenced. Allowed while the ward
  // has not accepted the report, and for a withdrawn report during its restore
  // window, so the citizen can delete right away instead of waiting out the
  // withdrawal period.
  async function deleteReport(request, env) {
    const caller = await callerFor(request, env);
    if (caller.response) return caller.response;

    const body = await parseJson(request);
    if (!body) return json({ error: "The change could not be read." }, 400);

    const reportId = String(body.reportId || "").trim();
    if (!REPORT_ID.test(reportId)) {
      return json({ error: "A valid report id is required." }, 400);
    }

    const loaded = await loadReport(caller, reportId);
    if (loaded.missing) {
      return json({ error: "This report is no longer available." }, 404);
    }
    if (!loaded.data) {
      return json({ error: "Could not load this report. Try again." }, 502);
    }

    if (!(await isAuthor(loaded.data, caller.uid, env))) {
      return json({ error: "This report is not yours." }, 403);
    }

    const status = loaded.data.status;
    if (status !== STATUS_REPORTED && status !== STATUS_CANCELLED) {
      return json(
        { error: "The ward has already accepted this report.", code: "locked" },
        409,
      );
    }
    if (status === STATUS_CANCELLED) {
      const cancelledAtMs = Date.parse(loaded.data.cancelledAt || "");
      if (
        !Number.isFinite(cancelledAtMs) ||
        now() - cancelledAtMs > RESTORE_WINDOW_MS
      ) {
        return json(
          {
            error: `The ${RESTORE_WINDOW_DAYS}-day restore window for this report has ended.`,
            code: "expired",
          },
          409,
        );
      }
    }

    // The document goes first: once it is gone the report is no longer
    // anywhere in the app, so a media failure afterwards only leaves an
    // orphaned asset on the CDN for the cleanup sweep to pick up.
    // Firestore's `delete` write takes the document name as a plain string.
    const write = {
      delete: `projects/${caller.projectId}/databases/(default)/documents/reports/${reportId}`,
    };
    if (loaded.document?.updateTime) {
      write.currentDocument = { updateTime: loaded.document.updateTime };
    }

    const response = await fetchImpl(
      `${FIRESTORE_BASE}/projects/${caller.projectId}/databases/(default)/documents:commit`,
      {
        method: "POST",
        headers: {
          Authorization: `Bearer ${caller.accessToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ writes: [write] }),
      },
    );
    if (response.status === 409 || response.status === 412) {
      return json(
        { error: "This report changed. Refresh and try again.", code: "conflict" },
        409,
      );
    }
    if (!response.ok) {
      logger.error("Report delete failed.", {
        status: response.status,
      });
      return json({ error: "Could not delete the report. Try again." }, 502);
    }

    try {
      await deleteReportSubcollections(caller, reportId);
    } catch (error) {
      logger.error("Report subcollection cleanup failed.", {
        code: String(error?.message || error),
      });
    }

    const mediaUrls = [
      ...new Set(
        [
          ...(Array.isArray(loaded.data.photoUrls)
            ? loaded.data.photoUrls
            : []),
          ...(Array.isArray(loaded.data.photoThumbnails)
            ? loaded.data.photoThumbnails
            : []),
          loaded.data.photoUrl,
          loaded.data.thumbnailUrl,
          loaded.data.videoUrl,
          loaded.data.voiceNoteUrl,
        ].filter((url) => typeof url === "string" && url.trim()),
      ),
    ];

    let mediaDeleted = 0;
    if (destroyMedia && mediaUrls.length) {
      try {
        mediaDeleted = await destroyMedia(env, mediaUrls) || 0;
      } catch (error) {
        logger.error("Report media cleanup failed.", {
          code: String(error?.message || error),
        });
      }
    }

    return json({
      report: {
        id: reportId,
        status: "deleted",
        updatedAt: new Date(now()).toISOString(),
        mediaDeleted,
      },
    });
  }

  // US-41: the author re-opens a resolved report inside the re-open window
  // with a fresh photo and an explanation. The report returns to the ward
  // officer's priority queue with status `disputed`.
  async function reopenReport(request, env) {
    const caller = await callerFor(request, env);
    if (caller.response) return caller.response;

    const body = await parseJson(request);
    if (!body) return json({ error: "The change could not be read." }, 400);

    const reportId = String(body.reportId || "").trim();
    if (!REPORT_ID.test(reportId)) {
      return json({ error: "A valid report id is required." }, 400);
    }

    const explanation =
      typeof body.explanation === "string" ? body.explanation.trim() : "";
    if (explanation.length < MIN_REOPEN_EXPLANATION) {
      return json(
        {
          error: `Please explain why the resolution is unsatisfactory (at least ${MIN_REOPEN_EXPLANATION} characters).`,
        },
        400,
      );
    }
    if (explanation.length > MAX_REOPEN_EXPLANATION) {
      return json(
        {
          error: `The explanation must be at most ${MAX_REOPEN_EXPLANATION} characters.`,
        },
        400,
      );
    }

    const { photo, error: photoError } = readSinglePhoto(body.photo);
    if (photoError) return json({ error: photoError }, 400);

    const loaded = await loadReport(caller, reportId);
    if (loaded.missing) {
      return json({ error: "This report is no longer available." }, 404);
    }
    if (!loaded.data) {
      return json({ error: "Could not load this report. Try again." }, 502);
    }

    if (!(await isAuthor(loaded.data, caller.uid, env))) {
      return json({ error: "This report is not yours." }, 403);
    }
    if (loaded.data.status !== STATUS_RESOLVED) {
      return json(
        {
          error: "Only a resolved report can be re-opened.",
          code: "not_resolved",
        },
        409,
      );
    }
    // A report can be re-opened only once. After the ward resolves it again,
    // the citizen cannot open it a second time.
    if (
      Number(loaded.data.reopenCount || 0) > 0 ||
      String(loaded.data.reopenedAt || "").trim()
    ) {
      return json(
        {
          error: "This report was already re-opened once and cannot be re-opened again.",
          code: "already_reopened",
        },
        409,
      );
    }

    const resolvedAtMs = Date.parse(
      loaded.data.resolvedAt || loaded.data.updatedAt || "",
    );
    if (!Number.isFinite(resolvedAtMs)) {
      return json(
        {
          error: "The re-open window for this report has ended.",
          code: "expired",
        },
        409,
      );
    }
    if (now() - resolvedAtMs > REOPEN_WINDOW_MS) {
      return json(
        {
          error: "The re-open window for this report has ended.",
          code: "expired",
        },
        409,
      );
    }

    const reopenedAt = new Date(now()).toISOString();
    const revision = Number(loaded.data.revision || 0) + 1;
    const reopenCount = Number(loaded.data.reopenCount || 0) + 1;
    const fields = {
      status: { stringValue: STATUS_DISPUTED },
      reopenPhotos: stringArray([photo.url]),
      reopenThumbnails: stringArray([photo.thumbnailUrl]),
      reopenExplanation: { stringValue: explanation },
      reopenedAt: { timestampValue: reopenedAt },
      reopenCount: { integerValue: String(reopenCount) },
      revision: { integerValue: String(revision) },
    };

    // Department quality assurance: log the citizen's re-open so the admin
    // console can track dispute volume and the ward's 24-hour response time.
    const qaWrite = {
      update: {
        name: `projects/${caller.projectId}/databases/(default)/documents/department_qa/${encodeURIComponent(`${reportId}_reopened_${reopenCount}`)}`,
        fields: {
          reportId: { stringValue: reportId },
          event: { stringValue: "reopened" },
          department: { stringValue: String(loaded.data.desk || loaded.data.category || "general") },
          category: { stringValue: String(loaded.data.subcategory || loaded.data.category || "") },
          ward: { integerValue: String(Math.trunc(Number(loaded.data.ward || 0))) },
          municipality: { stringValue: String(loaded.data.municipality || "") },
          reopenCount: { integerValue: String(reopenCount) },
          actorUid: { stringValue: caller.uid },
          actorRole: { stringValue: "citizen" },
          createdAt: { timestampValue: reopenedAt },
          reopenedAt: { timestampValue: reopenedAt },
        },
      },
      currentDocument: { exists: false },
    };

    let written;
    try {
      written = await writeReport(
        env,
        caller,
        reportId,
        loaded.document,
        fields,
        [qaWrite],
      );
    } catch (error) {
      logger.error("Report reopen failed.", {
        code: String(error?.message || error),
      });
      return json({ error: "Could not save the change. Try again." }, 502);
    }
    if (written.conflict) {
      return json(
        {
          error: "This report changed. Refresh and try again.",
          code: "conflict",
        },
        409,
      );
    }

    return json({
      report: {
        id: reportId,
        status: STATUS_DISPUTED,
        revision,
        updatedAt: written.updatedAt,
        reopenPhotos: [photo.url],
        reopenExplanation: explanation,
        reopenedAt,
        reopenCount,
      },
    });
  }

  return {
    editReport,
    withdrawReport,
    restoreReport,
    deleteReport,
    reopenReport,
  };
}
