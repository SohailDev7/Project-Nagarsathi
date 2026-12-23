// Report moderation: merging duplicates into a primary master report, one-click
// spam/false/abusive flagging that hides a report from public view, automated
// warning notices, and the dispute flow.
//
// This module lives in the central worker (`workers/central-worker`) because it
// already holds the Firebase service account and the Gmail mail secrets, so
// moderation needs no extra secrets there. AI duplicate suggestions are delegated to the moderation
// worker, which holds only GEMINI_API_KEY and/or GROQ_API_KEY.
//
// Staff callers are verified against `config/admins` or an active staff-manager
// record; citizens are verified by their Firebase ID token and must own the
// report they dispute.

import {
  PREFILTER_THRESHOLD,
  SCAN_CANDIDATE_POOL,
  SCAN_MAX_AI_CHECKS_PER_STEP,
  SCAN_MAX_CANDIDATES,
  SCAN_OPEN_PAIRS_LIMIT,
  SCAN_PAGE_SIZE,
  createDuplicateScanStore,
  textSimilarity,
} from "./duplicate_scan.js";

const FIRESTORE_BASE = "https://firestore.googleapis.com/v1";
const AUTH_BASE = "https://identitytoolkit.googleapis.com/v1";
const DEFAULT_MODERATION_WORKER_URL =
  "https://nagarsathi-moderation.sohailk2064.workers.dev";

const REPORT_ID = /^[A-Za-z0-9_-]{3,128}$/;
const TRACKING_ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";
const MAX_CANDIDATES = 30;
const MAX_MATCHES = 5;
const MIN_MATCH_CONFIDENCE = 0.55;
const MAX_DESCRIPTION_IN_PROMPT = 300;
const MAX_MERGED_COMMENTS = 200;
const MAX_DISPUTE_MESSAGE = 500;
const MAX_NOTE = 300;

const FLAG_REASONS = new Set(["spam", "false", "abusive"]);
const DEFAULT_ADMIN_EMAILS = [
  "admin@nagarsathi.app",
  "sohail@nagarsathi.app",
  "sohailk2064@outlook.com",
];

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

// ─── Firestore value helpers ────────────────────────────────────────────────

function fieldToJs(field) {
  if (!field || typeof field !== "object") return null;
  if ("stringValue" in field) return field.stringValue;
  if ("integerValue" in field) return Number(field.integerValue);
  if ("doubleValue" in field) return Number(field.doubleValue);
  if ("booleanValue" in field) return Boolean(field.booleanValue);
  if ("timestampValue" in field) return field.timestampValue;
  if ("nullValue" in field) return null;
  if ("mapValue" in field) return fieldsToObject(field.mapValue?.fields);
  if ("arrayValue" in field) {
    const values = field.arrayValue?.values;
    if (!Array.isArray(values)) return [];
    return values.map((item) => fieldToJs(item));
  }
  return null;
}

function fieldsToObject(fields) {
  const result = {};
  for (const [key, value] of Object.entries(fields || {})) {
    result[key] = fieldToJs(value);
  }
  return result;
}

function stringValue(value) {
  return { stringValue: String(value ?? "") };
}

function intValue(value) {
  return { integerValue: String(Math.trunc(Number(value) || 0)) };
}

function boolValue(value) {
  return { booleanValue: Boolean(value) };
}

function timeValue(millis) {
  return { timestampValue: new Date(millis).toISOString() };
}

function nullValue() {
  return { nullValue: null };
}

function arrayValue(values) {
  return { arrayValue: { values } };
}

function randomId(length = 10) {
  const alphabet = "0123456789abcdefghijklmnopqrstuvwxyz";
  let bytes = null;
  try {
    bytes = globalThis.crypto?.getRandomValues
      ? globalThis.crypto.getRandomValues(new Uint8Array(length))
      : null;
  } catch {
    bytes = null;
  }
  let out = "";
  for (let index = 0; index < length; index += 1) {
    const value = bytes ? bytes[index] : Math.floor(Math.random() * 256);
    out += alphabet[value % alphabet.length];
  }
  return out;
}

/// Same short code the app shows (FNV-1a over the report id, base 32 without
/// the letters I, L, O and U). Pinned by `rep_1` -> `NS-MGK31S` in tests.
function trackingCodeFor(reportId) {
  let hash = 0x811c9dc5;
  for (const unit of String(reportId).split("").map((c) => c.charCodeAt(0))) {
    hash ^= unit;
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

function ownerOf(data) {
  for (const field of ["reporterId", "userId", "authorId"]) {
    const value = String(data?.[field] || "").trim();
    if (value) return value;
  }
  return "";
}

function likedByOf(data) {
  if (!Array.isArray(data?.likedBy)) return [];
  return data.likedBy
    .map((value) => String(value || "").trim())
    .filter(Boolean);
}

function upvotesOf(data) {
  const explicit = Number(data?.upvoteCount ?? data?.upvotes);
  if (Number.isFinite(explicit) && explicit > 0) return Math.trunc(explicit);
  return likedByOf(data).length;
}

function categoryKeyOf(data) {
  return String(data?.subcategory || data?.category || "").trim();
}

function createdAtMillis(data) {
  const parsed = Date.parse(String(data?.createdAt || ""));
  return Number.isFinite(parsed) ? parsed : 0;
}

function validEmail(value) {
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(String(value || "").trim());
}

function reasonLabel(reason) {
  if (reason === "false") return "a false report";
  if (reason === "abusive") return "abusive content";
  return "spam";
}

/// Compact report shape sent to the moderation worker. Contact details and
/// other private fields never leave this worker.
function compactReport(id, data) {
  const ward = Number(data?.ward);
  return {
    id,
    category: categoryKeyOf(data),
    ward: Number.isFinite(ward) ? ward : null,
    place: String(data?.locationLabel || "").trim().slice(0, 80),
    createdAt: String(data?.createdAt || ""),
    description: String(data?.description || "")
      .replace(/\s+/g, " ")
      .trim()
      .slice(0, MAX_DESCRIPTION_IN_PROMPT),
  };
}

export function createModerationHandlers({
  projectId,
  accessToken,
  fetch: fetchImpl = (...args) => fetch(...args),
  now = Date.now,
  logger = console,
  sendEmail = async () => false,
  superAdminEmails = new Set(DEFAULT_ADMIN_EMAILS),
}) {
  async function contextFor(env) {
    const project =
      String(projectId?.(env) || env?.FIREBASE_PROJECT_ID || "").trim();
    const token = project ? await accessToken(env) : null;
    if (!project || !token) return null;
    return { project, token };
  }

  function documentName(ctx, path) {
    return `projects/${ctx.project}/databases/(default)/documents/${path}`;
  }

  function headers(ctx, jsonBody = false) {
    return {
      Authorization: `Bearer ${ctx.token}`,
      ...(jsonBody ? { "Content-Type": "application/json" } : {}),
    };
  }

  async function readDocument(ctx, path) {
    const response = await fetchImpl(
      `${FIRESTORE_BASE}/projects/${ctx.project}/databases/(default)/documents/${path}`,
      { headers: headers(ctx) },
    ).catch(() => null);
    if (!response) return { state: "error" };
    if (response.status === 404) return { state: "missing" };
    if (!response.ok) return { state: "error" };
    const document = await response.json().catch(() => null);
    if (!document) return { state: "error" };
    return {
      state: "found",
      document,
      name: document.name,
      updateTime: document.updateTime,
      data: fieldsToObject(document.fields),
    };
  }

  async function listAllDocuments(ctx, path, max = 200) {
    const items = [];
    let pageToken = "";
    while (items.length < max) {
      const remaining = max - items.length;
      const query =
        `?pageSize=${Math.min(200, remaining)}` +
        (pageToken ? `&pageToken=${encodeURIComponent(pageToken)}` : "");
      const response = await fetchImpl(
        `${FIRESTORE_BASE}/projects/${ctx.project}/databases/(default)/documents/${path}${query}`,
        { headers: headers(ctx) },
      ).catch(() => null);
      if (!response || !response.ok) return null;
      const payload = await response.json().catch(() => null);
      const documents = Array.isArray(payload?.documents)
        ? payload.documents
        : [];
      for (const document of documents) {
        items.push({
          id: String(document.name || "").split("/").pop() || "",
          name: document.name,
          updateTime: document.updateTime,
          fields: document.fields || {},
          data: fieldsToObject(document.fields),
        });
      }
      pageToken = String(payload?.nextPageToken || "");
      if (!pageToken || documents.length === 0) break;
    }
    return items;
  }

  async function listReports(ctx, limit = 200) {
    const response = await fetchImpl(
      `${FIRESTORE_BASE}/projects/${ctx.project}/databases/(default)/documents:runQuery`,
      {
        method: "POST",
        headers: headers(ctx, true),
        body: JSON.stringify({
          structuredQuery: {
            from: [{ collectionId: "reports" }],
            orderBy: [{ field: { fieldPath: "createdAt" }, direction: "DESCENDING" }],
            limit,
          },
        }),
      },
    ).catch(() => null);
    if (!response || !response.ok) return [];
    const rows = await response.json().catch(() => null);
    if (!Array.isArray(rows)) return [];
    return rows
      .filter((row) => row?.document?.name)
      .map((row) => ({
        id: String(row.document.name).split("/").pop() || "",
        name: row.document.name,
        updateTime: row.document.updateTime,
        fields: row.document.fields || {},
        data: fieldsToObject(row.document.fields),
      }));
  }

  async function listReportsPage(ctx, pageSize, pageToken) {
    const query =
      `?pageSize=${Math.min(300, Math.max(1, pageSize))}` +
      (pageToken ? `&pageToken=${encodeURIComponent(pageToken)}` : "");
    const response = await fetchImpl(
      `${FIRESTORE_BASE}/projects/${ctx.project}/databases/(default)/documents/reports${query}`,
      { headers: headers(ctx) },
    ).catch(() => null);
    if (!response || !response.ok) return null;
    const payload = await response.json().catch(() => null);
    if (!payload) return null;
    const documents = Array.isArray(payload.documents) ? payload.documents : [];
    return {
      reports: documents
        .filter((document) => document?.name)
        .map((document) => ({
          id: String(document.name).split("/").pop() || "",
          data: fieldsToObject(document.fields),
        })),
      nextPageToken: String(payload.nextPageToken || ""),
    };
  }

  async function writeCommit(ctx, writes) {
    const response = await fetchImpl(
      `${FIRESTORE_BASE}/projects/${ctx.project}/databases/(default)/documents:commit`,
      {
        method: "POST",
        headers: headers(ctx, true),
        body: JSON.stringify({ writes }),
      },
    ).catch(() => null);
    if (!response) return { ok: false, conflict: false };
    if (!response.ok) {
      const detail = await response.json().catch(() => null);
      const status = String(detail?.error?.status || "");
      const conflict =
        response.status === 409 ||
        response.status === 412 ||
        status === "FAILED_PRECONDITION" ||
        status === "ABORTED" ||
        status === "ALREADY_EXISTS";
      return { ok: false, conflict };
    }
    const payload = await response.json().catch(() => null);
    return {
      ok: true,
      results: Array.isArray(payload?.writeResults) ? payload.writeResults : [],
      commitTime: payload?.commitTime || new Date(now()).toISOString(),
    };
  }

  // ─── Callers ──────────────────────────────────────────────────────────────

  async function callerFor(request, ctx) {
    const idToken = readBearerToken(request);
    if (!idToken) {
      return { response: json({ error: "Sign in to continue." }, 401) };
    }
    const lookup = await fetchImpl(
      `${AUTH_BASE}/projects/${ctx.project}/accounts:lookup`,
      {
        method: "POST",
        headers: headers(ctx, true),
        body: JSON.stringify({ idToken }),
      },
    ).catch(() => null);
    if (!lookup || !lookup.ok) {
      return {
        response: json(
          { error: "Your session has expired. Sign in again." },
          401,
        ),
      };
    }
    const payload = await lookup.json().catch(() => null);
    const user = Array.isArray(payload?.users) ? payload.users[0] : null;
    const uid = String(user?.localId || "").trim();
    if (!uid) {
      return { response: json({ error: "Sign in to continue." }, 401) };
    }
    return {
      uid,
      email: String(user?.email || "").trim().toLowerCase(),
    };
  }

  async function isStaffManager(ctx, uid, email) {
    if (!uid && !email) return false;
    let adminEmails = superAdminEmails;
    try {
      const config = await readDocument(ctx, "config/admins");
      const configured = Array.isArray(config?.data?.emails)
        ? config.data.emails
            .map((entry) => String(entry || "").trim().toLowerCase())
            .filter(Boolean)
        : [];
      if (configured.length > 0) adminEmails = new Set(configured);
    } catch {
      // Keep the built-in list while the config document is unreadable.
    }
    if (email && adminEmails.has(email)) return true;
    if (!uid) return false;
    const officer = await readDocument(ctx, `ward_officers/${uid}`);
    if (officer.state !== "found") return false;
    const data = officer.data;
    const active = data.status === "active" || data.active === true;
    const manager =
      data.admin === true ||
      data.accountType === "ward_creator" ||
      data.role === "super_admin";
    return active && manager;
  }

  async function requireStaff(request, env) {
    const ctx = await contextFor(env);
    if (!ctx) {
      return {
        response: json({ error: "Moderation service is not configured." }, 500),
      };
    }
    const caller = await callerFor(request, ctx);
    if (caller.response) return { response: caller.response };
    const allowed = await isStaffManager(ctx, caller.uid, caller.email);
    if (!allowed) {
      return {
        response: json(
          {
            error:
              "Only a verified super-admin or an active staff manager can moderate reports.",
          },
          403,
        ),
      };
    }
    return { ctx, caller };
  }

  async function requireCitizen(request, env) {
    const ctx = await contextFor(env);
    if (!ctx) {
      return {
        response: json({ error: "Moderation service is not configured." }, 500),
      };
    }
    const caller = await callerFor(request, ctx);
    if (caller.response) return { response: caller.response };
    return { ctx, caller };
  }

  // ─── AI duplicate candidates (suggestions come from the moderation worker) ─

  function normalizeMatches(answer, candidateById) {
    const raw = Array.isArray(answer?.matches) ? answer.matches : [];
    const seen = new Set();
    const matches = [];
    for (const entry of raw) {
      if (!entry || typeof entry !== "object") continue;
      const id = String(entry.id || "").trim();
      const candidate = candidateById.get(id);
      if (!candidate || seen.has(id)) continue;
      let confidence = Number(entry.confidence);
      if (!Number.isFinite(confidence)) continue;
      if (confidence > 1 && confidence <= 100) confidence /= 100;
      confidence = Math.min(1, Math.max(0, confidence));
      if (confidence < MIN_MATCH_CONFIDENCE) continue;
      seen.add(id);
      const reason = String(entry.reason || "")
        .replace(/\s+/g, " ")
        .trim()
        .slice(0, 180);
      matches.push({ candidate, confidence, reason });
    }
    matches.sort((a, b) => b.confidence - a.confidence);
    return matches.slice(0, MAX_MATCHES);
  }

  async function findDuplicateCandidates(request, env) {
    const auth = await requireStaff(request, env);
    if (auth.response) return auth.response;
    const { ctx } = auth;

    const body = await parseJson(request);
    if (!body) return json({ error: "The request could not be read." }, 400);
    const reportId = String(body.reportId || "").trim();
    if (!REPORT_ID.test(reportId)) {
      return json({ error: "A valid report id is required." }, 400);
    }

    const target = await readDocument(ctx, `reports/${reportId}`);
    if (target.state === "missing") {
      return json({ error: "This report was not found." }, 404);
    }
    if (target.state !== "found") {
      return json({ error: "Could not load this report. Try again." }, 502);
    }

    const allReports = await listReports(ctx, 200);
    const targetCategory = categoryKeyOf(target.data);
    const candidates = allReports
      .filter((doc) => {
        if (!doc.id || doc.id === reportId) return false;
        if (!REPORT_ID.test(doc.id)) return false;
        const data = doc.data;
        if (data.mergedInto) return false;
        if (data.hidden === true) return false;
        if (String(data.status || "") === "cancelled") return false;
        return true;
      })
      .sort((a, b) => {
        const aSame = categoryKeyOf(a.data) === targetCategory ? 0 : 1;
        const bSame = categoryKeyOf(b.data) === targetCategory ? 0 : 1;
        if (aSame !== bSame) return aSame - bSame;
        return createdAtMillis(b.data) - createdAtMillis(a.data);
      })
      .slice(0, MAX_CANDIDATES);

    if (candidates.length === 0) {
      return json({ matches: [], provider: null, candidatesChecked: 0 });
    }

    const candidateById = new Map(
      candidates.map((candidate) => [
        candidate.id,
        {
          ...candidate,
          trackingCode:
            String(candidate.data.trackingCode || "").trim() ||
            trackingCodeFor(candidate.id),
        },
      ]),
    );
    const ai = await requestAiDuplicates(
      request,
      env,
      compactReport(reportId, target.data),
      candidates.map((candidate) => compactReport(candidate.id, candidate.data)),
    );
    if (!ai.ok) return json(ai.body, ai.status);
    const answer = ai.answer;
    const providerName = ai.provider;

    const matches = normalizeMatches(answer, candidateById).map((match) => {
      const candidate = match.candidate;
      const data = candidate.data;
      const ward = Number(data.ward);
      return {
        reportId: candidate.id,
        trackingCode: candidate.trackingCode,
        confidence: Math.round(match.confidence * 100) / 100,
        reason: match.reason,
        description: String(data.description || "")
          .replace(/\s+/g, " ")
          .trim()
          .slice(0, 280),
        category: categoryKeyOf(data),
        ward: Number.isFinite(ward) ? ward : null,
        createdAt: String(data.createdAt || ""),
        status: String(data.status || "reported"),
        upvoteCount: upvotesOf(data),
        likeCount: likedByOf(data).length,
      };
    });

    return json({
      matches,
      provider: providerName,
      candidatesChecked: candidates.length,
    });
  }

  async function requestAiDuplicates(
    request,
    env,
    targetCompact,
    candidatesCompact,
  ) {
    const unavailable = {
      error: "AI duplicate check is unavailable right now. Try again.",
      code: "unavailable",
    };
    const aiBase = String(
      env?.MODERATION_WORKER_URL || DEFAULT_MODERATION_WORKER_URL,
    )
      .trim()
      .replace(/\/+$/, "");
    const aiUrl = `${aiBase}/duplicate-candidates`;
    // A Worker cannot fetch another Worker on workers.dev (Cloudflare error
    // 1042). Production uses the service binding; tests inject fetchImpl.
    const aiFetch =
      typeof env?.MODERATION_AI?.fetch === "function"
        ? (url, init) => env.MODERATION_AI.fetch(url, init)
        : fetchImpl;
    const aiResponse = await aiFetch(aiUrl, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${readBearerToken(request)}`,
      },
      body: JSON.stringify({
        target: targetCompact,
        candidates: candidatesCompact,
      }),
    }).catch((error) => {
      logger.error?.("Moderation worker fetch failed", {
        url: aiUrl,
        code: String(error?.message || error),
      });
      return null;
    });
    if (!aiResponse) return { ok: false, status: 502, body: unavailable };
    if (aiResponse.status === 503) {
      const detail = await aiResponse.json().catch(() => null);
      if (detail?.code === "unconfigured") {
        return {
          ok: false,
          status: 503,
          body: {
            error:
              "AI duplicate check is not configured. Add GEMINI_API_KEY or GROQ_API_KEY to the moderation worker.",
            code: "unconfigured",
          },
        };
      }
    }
    if (!aiResponse.ok) {
      const detail = await aiResponse
        .clone()
        .text()
        .catch(() => "");
      logger.error?.("Moderation worker answered with an error", {
        url: aiUrl,
        status: aiResponse.status,
        detail: detail.slice(0, 300),
      });
      return { ok: false, status: 502, body: unavailable };
    }
    const answer = await aiResponse.json().catch(() => null);
    if (!answer || !Array.isArray(answer.matches)) {
      return { ok: false, status: 502, body: unavailable };
    }
    return {
      ok: true,
      answer,
      provider: answer.provider ? String(answer.provider) : null,
    };
  }

  // ─── Merge duplicate into primary master report ───────────────────────────

  function auditWrite(ctx, at, fields) {
    const id = `mod_${at}_${randomId(10)}`;
    const encoded = {};
    for (const [key, value] of Object.entries(fields)) {
      if (value === null || value === undefined) continue;
      if (typeof value === "number") {
        encoded[key] = Number.isInteger(value) ? intValue(value) : stringValue(value);
      } else {
        encoded[key] = stringValue(value);
      }
    }
    return {
      update: {
        name: documentName(ctx, `moderation_logs/${id}`),
        fields: {
          ...encoded,
          createdAt: timeValue(at),
        },
      },
      currentDocument: { exists: false },
    };
  }

  async function mergeDuplicate(request, env) {
    const auth = await requireStaff(request, env);
    if (auth.response) return auth.response;
    const { ctx, caller } = auth;

    const body = await parseJson(request);
    if (!body) return json({ error: "The request could not be read." }, 400);
    const primaryId = String(body.primaryReportId || "").trim();
    const duplicateId = String(body.duplicateReportId || "").trim();
    if (!REPORT_ID.test(primaryId) || !REPORT_ID.test(duplicateId)) {
      return json({ error: "Valid primary and duplicate report ids are required." }, 400);
    }
    if (primaryId === duplicateId) {
      return json({ error: "Choose two different reports to merge." }, 400);
    }

    const [primary, duplicate] = await Promise.all([
      readDocument(ctx, `reports/${primaryId}`),
      readDocument(ctx, `reports/${duplicateId}`),
    ]);
    if (primary.state === "missing" || duplicate.state === "missing") {
      return json({ error: "One of the reports was not found." }, 404);
    }
    if (primary.state !== "found" || duplicate.state !== "found") {
      return json({ error: "Could not load the reports. Try again." }, 502);
    }

    const primaryData = primary.data;
    const duplicateData = duplicate.data;
    if (duplicateData.mergedInto) {
      return json(
        { error: "This report is already merged into another report.", code: "already_merged" },
        409,
      );
    }
    if (primaryData.mergedInto) {
      return json(
        { error: "Pick a visible master report, not an already merged report." },
        409,
      );
    }
    if (primaryData.hidden === true || String(primaryData.status || "") === "cancelled") {
      return json({ error: "Choose a visible report as the primary master report." }, 409);
    }
    if (String(duplicateData.status || "") === "cancelled") {
      return json({ error: "A withdrawn report cannot be merged." }, 409);
    }

    const commentLimit = MAX_MERGED_COMMENTS + 1;
    const duplicateComments = await listAllDocuments(
      ctx,
      `reports/${duplicateId}/comments`,
      commentLimit,
    );
    if (duplicateComments === null) {
      return json({ error: "Could not read the duplicate report's comments. Try again." }, 502);
    }
    if (duplicateComments.length > MAX_MERGED_COMMENTS) {
      return json(
        {
          error:
            "This report has too many comments to merge at once. Delete some comments first.",
        },
        409,
      );
    }

    const at = now();
    const primaryLikedBy = likedByOf(primaryData);
    const duplicateLikedBy = likedByOf(duplicateData);
    const mergedSubscribers = [];
    const seenSubscriber = new Set();
    for (const uid of [...primaryLikedBy, ...duplicateLikedBy]) {
      if (seenSubscriber.has(uid)) continue;
      seenSubscriber.add(uid);
      mergedSubscribers.push(uid);
    }
    const mergedUpvoteCount = upvotesOf(primaryData) + upvotesOf(duplicateData);
    const mergedIds = [];
    const seenMerged = new Set();
    for (const value of [
      ...(Array.isArray(primaryData.mergedReportIds) ? primaryData.mergedReportIds : []),
      ...(Array.isArray(duplicateData.mergedReportIds) ? duplicateData.mergedReportIds : []),
      duplicateId,
    ]) {
      const id = String(value || "").trim();
      if (!id || seenMerged.has(id)) continue;
      seenMerged.add(id);
      mergedIds.push(id);
    }
    const primaryCode =
      String(primaryData.trackingCode || "").trim() || trackingCodeFor(primaryId);
    const duplicateCode =
      String(duplicateData.trackingCode || "").trim() ||
      trackingCodeFor(duplicateId);

    const writes = [];
    writes.push({
      update: {
        name: primary.name,
        fields: {
          upvoteCount: intValue(mergedUpvoteCount),
          likedBy: arrayValue(mergedSubscribers.map((uid) => stringValue(uid))),
          mergedReportIds: arrayValue(mergedIds.map((id) => stringValue(id))),
          updatedAt: timeValue(at),
        },
      },
      updateMask: {
        fieldPaths: ["upvoteCount", "likedBy", "mergedReportIds", "updatedAt"],
      },
      currentDocument: { updateTime: primary.updateTime },
    });
    writes.push({
      update: {
        name: duplicate.name,
        fields: {
          mergedInto: stringValue(primaryId),
          mergedIntoCode: stringValue(primaryCode),
          mergedAt: timeValue(at),
          hidden: boolValue(true),
          moderationStatus: stringValue("merged"),
        },
      },
      updateMask: {
        fieldPaths: [
          "mergedInto",
          "mergedIntoCode",
          "mergedAt",
          "hidden",
          "moderationStatus",
        ],
      },
      currentDocument: { updateTime: duplicate.updateTime },
    });

    for (const comment of duplicateComments) {
      const newId = `merge_${randomId(14)}`;
      const fields = {
        ...comment.fields,
        reportId: stringValue(primaryId),
        mergedFromReportId: stringValue(duplicateId),
      };
      writes.push({
        update: {
          name: documentName(ctx, `reports/${primaryId}/comments/${newId}`),
          fields,
        },
        currentDocument: { exists: false },
      });
    }
    for (const comment of duplicateComments) {
      writes.push({ delete: comment.name });
    }
    writes.push(
      auditWrite(ctx, at, {
        action: "merge_duplicate",
        adminId: caller.uid,
        adminEmail: caller.email,
        primaryReportId: primaryId,
        primaryTrackingCode: primaryCode,
        duplicateReportId: duplicateId,
        duplicateTrackingCode: duplicateCode,
        mergedUpvoteCount,
        mergedSubscriberCount: mergedSubscribers.length,
        mergedCommentCount: duplicateComments.length,
      }),
    );

    const committed = await writeCommit(ctx, writes);
    if (!committed.ok) {
      if (committed.conflict) {
        return json(
          { error: "These reports changed. Refresh and try again.", code: "conflict" },
          409,
        );
      }
      logger.error?.("Merge duplicate commit failed", { primaryId, duplicateId });
      return json({ error: "Could not merge the reports. Try again." }, 502);
    }

    return json({
      merged: true,
      primary: {
        reportId: primaryId,
        trackingCode: primaryCode,
        upvoteCount: mergedUpvoteCount,
        subscriberCount: mergedSubscribers.length,
        commentsMerged: duplicateComments.length,
      },
      duplicate: {
        reportId: duplicateId,
        trackingCode: duplicateCode,
        mergedInto: primaryId,
      },
    });
  }

  // ─── Flag as spam / false / abusive ───────────────────────────────────────

  async function recipientEmailFor(ctx, reportData, ownerUid) {
    const saved = String(reportData.contactEmail || "").trim();
    if (validEmail(saved)) return saved;
    if (!ownerUid) return "";
    try {
      const profile = await readDocument(ctx, `users/${ownerUid}`);
      const email = String(profile?.data?.email || profile?.data?.contactEmail || "").trim();
      if (validEmail(email)) return email;
    } catch {
      // Fall through to the Auth lookup.
    }
    try {
      const lookup = await fetchImpl(
        `${AUTH_BASE}/projects/${ctx.project}/accounts:lookup`,
        {
          method: "POST",
          headers: headers(ctx, true),
          body: JSON.stringify({ localId: [ownerUid] }),
        },
      ).catch(() => null);
      if (!lookup || !lookup.ok) return "";
      const payload = await lookup.json().catch(() => null);
      const user = Array.isArray(payload?.users) ? payload.users[0] : null;
      const email = String(user?.email || "").trim();
      return validEmail(email) ? email : "";
    } catch {
      return "";
    }
  }

  async function flagReport(request, env) {
    const auth = await requireStaff(request, env);
    if (auth.response) return auth.response;
    const { ctx, caller } = auth;

    const body = await parseJson(request);
    if (!body) return json({ error: "The request could not be read." }, 400);
    const reportId = String(body.reportId || "").trim();
    if (!REPORT_ID.test(reportId)) {
      return json({ error: "A valid report id is required." }, 400);
    }
    const reason = String(body.reason || "").trim().toLowerCase();
    if (!FLAG_REASONS.has(reason)) {
      return json({ error: "Choose a valid flag reason: spam, false or abusive." }, 400);
    }
    const note = String(body.note || "").trim().slice(0, MAX_NOTE);

    const report = await readDocument(ctx, `reports/${reportId}`);
    if (report.state === "missing") {
      return json({ error: "This report was not found." }, 404);
    }
    if (report.state !== "found") {
      return json({ error: "Could not load this report. Try again." }, 502);
    }
    const data = report.data;
    if (data.mergedInto) {
      return json(
        { error: "A merged duplicate cannot be flagged. Flag the master report instead." },
        409,
      );
    }
    if (data.hidden === true && data.moderationStatus === "flagged") {
      return json({
        flagged: true,
        alreadyFlagged: true,
        reportId,
        trackingCode: String(data.trackingCode || "").trim() || trackingCodeFor(reportId),
        reason: data.moderationReason || reason,
        warning: { inApp: false, email: "skipped" },
      });
    }

    const at = now();
    const trackingCode =
      String(data.trackingCode || "").trim() || trackingCodeFor(reportId);
    const ownerUid = ownerOf(data);
    const notificationId = `moderation_${reportId}_${at}`;
    const label = reasonLabel(reason);
    const title = `Report ${trackingCode} was hidden`;
    const message =
      `Your report ${trackingCode} was flagged as ${label} and is now hidden ` +
      "from public view. If you think this was a mistake, dispute this " +
      "decision in the app under Notifications, or reply to this email.";

    const writes = [
      {
        update: {
          name: report.name,
          fields: {
            hidden: boolValue(true),
            moderationStatus: stringValue("flagged"),
            moderationReason: stringValue(reason),
            moderationNote: note ? stringValue(note) : nullValue(),
            moderationFlaggedAt: timeValue(at),
            moderationFlaggedBy: stringValue(caller.uid),
            moderationNotificationId: stringValue(notificationId),
          },
        },
        updateMask: {
          fieldPaths: [
            "hidden",
            "moderationStatus",
            "moderationReason",
            "moderationNote",
            "moderationFlaggedAt",
            "moderationFlaggedBy",
            "moderationNotificationId",
          ],
        },
        currentDocument: { updateTime: report.updateTime },
      },
    ];
    if (ownerUid) {
      writes.push({
        update: {
          name: documentName(
            ctx,
            `users/${ownerUid}/notifications/${notificationId}`,
          ),
          fields: {
            title: stringValue(title),
            body: stringValue(message),
            type: stringValue("moderation_warning"),
            reportId: stringValue(reportId),
            trackingCode: stringValue(trackingCode),
            moderationReason: stringValue(reason),
            canDispute: boolValue(true),
            disputeStatus: stringValue("none"),
            read: boolValue(false),
            createdAt: timeValue(at),
          },
        },
        currentDocument: { exists: false },
      });
    }
    writes.push(
      auditWrite(ctx, at, {
        action: "flag_report",
        adminId: caller.uid,
        adminEmail: caller.email,
        reportId,
        trackingCode,
        reason,
        note,
        ownerUid,
      }),
    );

    const committed = await writeCommit(ctx, writes);
    if (!committed.ok) {
      if (committed.conflict) {
        return json(
          { error: "This report changed. Refresh and try again.", code: "conflict" },
          409,
        );
      }
      logger.error?.("Flag report commit failed", { reportId, reason });
      return json({ error: "Could not flag the report. Try again." }, 502);
    }

    let emailStatus = "skipped";
    const mailConfigured = Boolean(
      env?.GMAIL_MAIL_ENDPOINT && env?.GMAIL_MAIL_SECRET,
    );
    if (ownerUid) {
      const email = await recipientEmailFor(ctx, data, ownerUid);
      if (email && mailConfigured) {
        try {
          const sent = await sendEmail(env, {
            to: email,
            subject: `NagarSathi: report ${trackingCode} was flagged as ${label}`,
            text:
              `Hello,\n\n` +
              `Your report ${trackingCode} on NagarSathi was flagged as ${label} and has been hidden from public view.\n\n` +
              "You can dispute this decision:\n" +
              '1. Open NagarSathi, go to Notifications and choose "Dispute" on this warning.\n' +
              "2. Or reply to this email and explain why you think this was a mistake.\n\n" +
              "An admin will review your dispute and tell you the outcome.\n\n" +
              "NagarSathi Moderation",
          });
          emailStatus = sent ? "sent" : "failed";
        } catch (error) {
          logger.error?.("Flag warning email failed", {
            code: String(error?.message || error),
          });
          emailStatus = "failed";
        }
      }
    }

    return json({
      flagged: true,
      reportId,
      trackingCode,
      reason,
      hidden: true,
      warning: {
        inApp: Boolean(ownerUid),
        email: emailStatus,
      },
    });
  }

  // ─── Dispute a flag (report author) ───────────────────────────────────────

  async function disputeFlag(request, env) {
    const auth = await requireCitizen(request, env);
    if (auth.response) return auth.response;
    const { ctx, caller } = auth;

    const body = await parseJson(request);
    if (!body) return json({ error: "The request could not be read." }, 400);
    const reportId = String(body.reportId || "").trim();
    if (!REPORT_ID.test(reportId)) {
      return json({ error: "A valid report id is required." }, 400);
    }
    const message = String(body.message || "").trim().slice(0, MAX_DISPUTE_MESSAGE);

    const report = await readDocument(ctx, `reports/${reportId}`);
    if (report.state === "missing") {
      return json({ error: "This report was not found." }, 404);
    }
    if (report.state !== "found") {
      return json({ error: "Could not load this report. Try again." }, 502);
    }
    const data = report.data;
    if (data.mergedInto) {
      return json({ error: "A merged report cannot be disputed." }, 409);
    }
    const ownerUid = ownerOf(data);
    if (!ownerUid || ownerUid !== caller.uid) {
      return json(
        { error: "Only the author of this report can dispute this flag." },
        403,
      );
    }
    const flagged = data.moderationStatus === "flagged" || data.hidden === true;
    if (!flagged) {
      return json({ error: "This report is not flagged." }, 409);
    }
    const currentDispute = String(data.disputeStatus || "").trim().toLowerCase();
    if (currentDispute === "pending") {
      return json({
        disputed: true,
        alreadyPending: true,
        status: "pending",
        reportId,
        trackingCode: String(data.trackingCode || "").trim() || trackingCodeFor(reportId),
      });
    }
    if (currentDispute === "resolved" || currentDispute === "upheld") {
      return json(
        { error: "This dispute was already reviewed.", code: "closed" },
        409,
      );
    }

    const at = now();
    const trackingCode =
      String(data.trackingCode || "").trim() || trackingCodeFor(reportId);
    const writes = [
      {
        update: {
          name: report.name,
          fields: {
            disputeStatus: stringValue("pending"),
            disputeMessage: message ? stringValue(message) : nullValue(),
            disputedAt: timeValue(at),
          },
        },
        updateMask: {
          fieldPaths: ["disputeStatus", "disputeMessage", "disputedAt"],
        },
        currentDocument: { updateTime: report.updateTime },
      },
    ];
    const notificationId = String(data.moderationNotificationId || "").trim();
    if (/^[A-Za-z0-9_-]{1,200}$/.test(notificationId)) {
      writes.push({
        update: {
          name: documentName(
            ctx,
            `users/${ownerUid}/notifications/${notificationId}`,
          ),
          fields: {
            disputeStatus: stringValue("pending"),
            disputedAt: timeValue(at),
          },
        },
        updateMask: { fieldPaths: ["disputeStatus", "disputedAt"] },
      });
    }
    writes.push(
      auditWrite(ctx, at, {
        action: "dispute_flag",
        adminId: caller.uid,
        reportId,
        trackingCode,
        message,
      }),
    );

    const committed = await writeCommit(ctx, writes);
    if (!committed.ok) {
      if (committed.conflict) {
        return json(
          { error: "This report changed. Refresh and try again.", code: "conflict" },
          409,
        );
      }
      return json({ error: "Could not submit the dispute. Try again." }, 502);
    }

    return json({ disputed: true, status: "pending", reportId, trackingCode });
  }

  // ─── Review a dispute (admin) ─────────────────────────────────────────────

  async function resolveDispute(request, env) {
    const auth = await requireStaff(request, env);
    if (auth.response) return auth.response;
    const { ctx, caller } = auth;

    const body = await parseJson(request);
    if (!body) return json({ error: "The request could not be read." }, 400);
    const reportId = String(body.reportId || "").trim();
    if (!REPORT_ID.test(reportId)) {
      return json({ error: "A valid report id is required." }, 400);
    }
    const decision = String(body.decision || "").trim().toLowerCase();
    if (decision !== "restore" && decision !== "uphold") {
      return json({ error: "Choose restore or uphold." }, 400);
    }
    const note = String(body.note || "").trim().slice(0, MAX_NOTE);

    const report = await readDocument(ctx, `reports/${reportId}`);
    if (report.state === "missing") {
      return json({ error: "This report was not found." }, 404);
    }
    if (report.state !== "found") {
      return json({ error: "Could not load this report. Try again." }, 502);
    }
    const data = report.data;
    if (data.mergedInto) {
      return json({ error: "A merged report cannot be reviewed this way." }, 409);
    }
    if (data.moderationStatus !== "flagged" && data.hidden !== true) {
      return json({ error: "This report is not hidden by a moderation flag." }, 409);
    }

    const at = now();
    const trackingCode =
      String(data.trackingCode || "").trim() || trackingCodeFor(reportId);
    const ownerUid = ownerOf(data);
    const restore = decision === "restore";
    const disputeStatus = restore ? "resolved" : "upheld";
    const fields = {
      hidden: boolValue(!restore),
      moderationStatus: stringValue(restore ? "restored" : "flagged"),
      disputeStatus: stringValue(disputeStatus),
      disputeResolvedAt: timeValue(at),
      disputeResolutionNote: note ? stringValue(note) : nullValue(),
      disputeResolvedBy: stringValue(caller.uid),
    };
    const writes = [
      {
        update: { name: report.name, fields },
        updateMask: {
          fieldPaths: [
            "hidden",
            "moderationStatus",
            "disputeStatus",
            "disputeResolvedAt",
            "disputeResolutionNote",
            "disputeResolvedBy",
          ],
        },
        currentDocument: { updateTime: report.updateTime },
      },
    ];
    const notificationId = String(data.moderationNotificationId || "").trim();
    if (
      ownerUid &&
      /^[A-Za-z0-9_-]{1,200}$/.test(notificationId)
    ) {
      writes.push({
        update: {
          name: documentName(
            ctx,
            `users/${ownerUid}/notifications/${notificationId}`,
          ),
          fields: {
            disputeStatus: stringValue(disputeStatus),
          },
        },
        updateMask: { fieldPaths: ["disputeStatus"] },
      });
    }
    if (ownerUid) {
      const resultId = `moderation_result_${reportId}_${at}`;
      const title = restore
        ? `Report ${trackingCode} was restored`
        : `Report ${trackingCode} stays hidden`;
      const bodyText = restore
        ? `Your dispute was accepted. Report ${trackingCode} is visible in the feed again.`
        : `Your dispute was reviewed. Report ${trackingCode} stays hidden.` +
          (note ? ` Note: ${note}` : "");
      writes.push({
        update: {
          name: documentName(
            ctx,
            `users/${ownerUid}/notifications/${resultId}`,
          ),
          fields: {
            title: stringValue(title),
            body: stringValue(bodyText),
            type: stringValue("moderation_warning"),
            reportId: stringValue(reportId),
            trackingCode: stringValue(trackingCode),
            moderationReason: stringValue(String(data.moderationReason || "spam")),
            canDispute: boolValue(false),
            disputeStatus: stringValue(disputeStatus),
            read: boolValue(false),
            createdAt: timeValue(at),
          },
        },
        currentDocument: { exists: false },
      });
    }
    writes.push(
      auditWrite(ctx, at, {
        action: "resolve_dispute",
        adminId: caller.uid,
        adminEmail: caller.email,
        reportId,
        trackingCode,
        decision,
        note,
      }),
    );

    const committed = await writeCommit(ctx, writes);
    if (!committed.ok) {
      if (committed.conflict) {
        return json(
          { error: "This report changed. Refresh and try again.", code: "conflict" },
          409,
        );
      }
      return json({ error: "Could not save the decision. Try again." }, 502);
    }

    return json({
      resolved: true,
      reportId,
      trackingCode,
      decision,
      hidden: !restore,
      disputeStatus,
    });
  }

  // ─── Batch duplicate scan (all reports at once) ───────────────────────────

  const scanStores = new WeakMap();

  function storeForEnv(env) {
    if (!env?.DB) return null;
    let store = scanStores.get(env.DB);
    if (!store) {
      store = createDuplicateScanStore(env.DB);
      scanStores.set(env.DB, store);
    }
    return store;
  }

  function scanItemFromReport(id, data) {
    const rawWard = data?.ward;
    const ward =
      rawWard === null || rawWard === undefined || rawWard === ""
        ? null
        : Number(rawWard);
    return {
      id,
      code: String(data?.trackingCode || "").trim() || trackingCodeFor(id),
      category: categoryKeyOf(data),
      ward: Number.isFinite(ward) ? Math.trunc(ward) : null,
      place: String(data?.locationLabel || "")
        .replace(/\s+/g, " ")
        .trim()
        .slice(0, 80),
      description: String(data?.description || "")
        .replace(/\s+/g, " ")
        .trim()
        .slice(0, MAX_DESCRIPTION_IN_PROMPT),
      createdAt: String(data?.createdAt || ""),
    };
  }

  function reportIsScannable(id, data) {
    if (!REPORT_ID.test(id)) return false;
    if (data?.mergedInto) return false;
    if (data?.hidden === true) return false;
    if (String(data?.status || "") === "cancelled") return false;
    return true;
  }

  function scanItemText(item) {
    return `${item.place || ""} ${item.description || ""}`.trim();
  }

  function scanItemFromRow(row) {
    return {
      id: String(row.id || ""),
      code: String(row.code || ""),
      category: String(row.category || ""),
      ward:
        row.ward === null || row.ward === undefined ? null : Number(row.ward),
      place: String(row.place || ""),
      description: String(row.description || ""),
      createdAt: String(row.created_at || ""),
    };
  }

  function compactScanItem(item) {
    const ward = Number(item.ward);
    return {
      id: item.id,
      category: item.category,
      ward:
        item.ward === null || item.ward === undefined || !Number.isFinite(ward)
          ? null
          : ward,
      place: String(item.place || "").slice(0, 80),
      createdAt: String(item.createdAt || ""),
      description: String(item.description || "").slice(
        0,
        MAX_DESCRIPTION_IN_PROMPT,
      ),
    };
  }

  function publicScanState(state) {
    if (!state) return null;
    return {
      status: String(state.status || "idle"),
      scanned: Number(state.scanned) || 0,
      pairsFound: Number(state.pairs_found) || 0,
      aiChecks: Number(state.ai_checks) || 0,
      provider: state.provider ? String(state.provider) : null,
      error: state.error ? String(state.error) : null,
      startedAt: state.started_at
        ? new Date(Number(state.started_at)).toISOString()
        : null,
      updatedAt: state.updated_at
        ? new Date(Number(state.updated_at)).toISOString()
        : null,
    };
  }

  function publicPair(row) {
    const readWard = (value) => {
      if (value === null || value === undefined) return null;
      const parsed = Number(value);
      return Number.isFinite(parsed) ? parsed : null;
    };
    return {
      pairId: String(row.pair_id || ""),
      confidence: Math.round((Number(row.confidence) || 0) * 100) / 100,
      reason: String(row.reason || ""),
      category: String(row.category || ""),
      reportA: {
        reportId: String(row.id_a || ""),
        trackingCode: String(row.code_a || ""),
        description: String(row.desc_a || ""),
        ward: readWard(row.ward_a),
        createdAt: String(row.created_a || ""),
      },
      reportB: {
        reportId: String(row.id_b || ""),
        trackingCode: String(row.code_b || ""),
        description: String(row.desc_b || ""),
        ward: readWard(row.ward_b),
        createdAt: String(row.created_b || ""),
      },
    };
  }

  async function startDuplicateScan(request, env) {
    const auth = await requireStaff(request, env);
    if (auth.response) return auth.response;
    const store = storeForEnv(env);
    if (!store) {
      return json({ error: "Duplicate scan storage is not configured." }, 500);
    }
    await store.reset(now());
    const state = await store.getState();
    return json({ scan: publicScanState(state), pairs: [], openCount: 0 });
  }

  async function stepDuplicateScan(request, env) {
    const auth = await requireStaff(request, env);
    if (auth.response) return auth.response;
    const { ctx } = auth;
    const store = storeForEnv(env);
    if (!store) {
      return json({ error: "Duplicate scan storage is not configured." }, 500);
    }

    const state = await store.getState();
    if (!state) {
      return json(
        { error: "Start a duplicate scan first.", code: "not_started" },
        409,
      );
    }
    if (state.status !== "running" && state.status !== "error") {
      const openCount = await store.countPairs("open");
      return json({ scan: publicScanState(state), openCount });
    }

    let pending = [];
    try {
      const parsed = JSON.parse(String(state.pending || "[]"));
      if (Array.isArray(parsed)) pending = parsed;
    } catch {
      pending = [];
    }
    let cursor = String(state.cursor || "");
    let pageDone = Number(state.page_done) === 1;
    let scanned = Number(state.scanned) || 0;
    let pairsFound = Number(state.pairs_found) || 0;
    let aiChecks = Number(state.ai_checks) || 0;
    let stepAiChecks = 0;
    let provider = state.provider || null;
    let status = "running";
    let error = null;

    if (pending.length === 0 && !pageDone) {
      const page = await listReportsPage(ctx, SCAN_PAGE_SIZE, cursor);
      if (!page) {
        status = "error";
        error = "Could not read reports from Firestore. Try again.";
      } else {
        pending = page.reports
          .filter((entry) => reportIsScannable(entry.id, entry.data))
          .map((entry) => scanItemFromReport(entry.id, entry.data));
        cursor = page.nextPageToken;
        pageDone = page.nextPageToken === "";
      }
    }

    while (status === "running" && pending.length > 0) {
      const item = pending[0];
      const rows = await store.candidateItems({
        category: item.category,
        ward: item.ward,
        excludeId: item.id,
        limit: SCAN_CANDIDATE_POOL,
      });
      const itemText = scanItemText(item);
      const candidates = [];
      for (const row of rows) {
        const candidate = scanItemFromRow(row);
        if (candidate.id === item.id) continue;
        if (!candidate.category || candidate.category !== item.category) {
          continue;
        }
        if (
          item.ward !== null &&
          candidate.ward !== null &&
          item.ward !== candidate.ward
        ) {
          continue;
        }
        const score = textSimilarity(itemText, scanItemText(candidate));
        if (score < PREFILTER_THRESHOLD) continue;
        candidates.push({ ...candidate, score });
      }
      candidates.sort((a, b) => {
        if (b.score !== a.score) return b.score - a.score;
        return (
          createdAtMillis({ createdAt: b.createdAt }) -
          createdAtMillis({ createdAt: a.createdAt })
        );
      });
      const shortlist = candidates.slice(0, SCAN_MAX_CANDIDATES);

      if (shortlist.length > 0) {
        if (stepAiChecks >= SCAN_MAX_AI_CHECKS_PER_STEP) break;
        const ai = await requestAiDuplicates(
          request,
          env,
          compactScanItem(item),
          shortlist.map(compactScanItem),
        );
        if (!ai.ok) {
          status = "error";
          error = String(
            ai.body?.error ||
              "AI duplicate check is unavailable right now. Try again.",
          );
          break;
        }
        aiChecks += 1;
        stepAiChecks += 1;
        provider = ai.provider || provider;
        const candidateById = new Map(
          shortlist.map((candidate) => [candidate.id, candidate]),
        );
        const matches = normalizeMatches(ai.answer, candidateById);
        const at = now();
        for (const match of matches) {
          const other = match.candidate;
          const itemMillis = createdAtMillis({ createdAt: item.createdAt });
          const otherMillis = createdAtMillis({ createdAt: other.createdAt });
          const itemFirst =
            itemMillis < otherMillis ||
            (itemMillis === otherMillis && item.id.localeCompare(other.id) <= 0);
          const first = itemFirst ? item : other;
          const second = itemFirst ? other : item;
          const inserted = await store.insertPair({
            pairId: `${first.id}|${second.id}`,
            idA: first.id,
            codeA: first.code,
            descA: first.description.slice(0, 240),
            wardA: first.ward,
            createdA: first.createdAt,
            idB: second.id,
            codeB: second.code,
            descB: second.description.slice(0, 240),
            wardB: second.ward,
            createdB: second.createdAt,
            category: item.category,
            confidence: match.confidence,
            reason: match.reason,
            createdAt: at,
          });
          if (inserted) pairsFound += 1;
        }
      }

      await store.addItem(item);
      pending.shift();
      scanned += 1;
    }

    if (status === "running" && pending.length === 0 && pageDone) {
      status = "done";
    }

    const nextState = {
      status,
      cursor,
      page_done: pageDone ? 1 : 0,
      pending: JSON.stringify(pending),
      scanned,
      pairs_found: pairsFound,
      ai_checks: aiChecks,
      provider,
      error,
      updated_at: now(),
    };
    await store.saveState(nextState);
    const saved = await store.getState();
    const openCount = await store.countPairs("open");
    return json({
      scan: publicScanState(saved || { ...nextState, id: 1 }),
      openCount,
    });
  }

  async function duplicateScanStatus(request, env) {
    const auth = await requireStaff(request, env);
    if (auth.response) return auth.response;
    const store = storeForEnv(env);
    if (!store) {
      return json({ error: "Duplicate scan storage is not configured." }, 500);
    }
    const state = await store.getState();
    if (!state) return json({ scan: null, pairs: [], openCount: 0 });
    const pairs = await store.listPairs("open", SCAN_OPEN_PAIRS_LIMIT);
    const openCount = await store.countPairs("open");
    return json({
      scan: publicScanState(state),
      pairs: pairs.map(publicPair),
      openCount,
    });
  }

  async function resolveDuplicatePair(request, env) {
    const auth = await requireStaff(request, env);
    if (auth.response) return auth.response;
    const store = storeForEnv(env);
    if (!store) {
      return json({ error: "Duplicate scan storage is not configured." }, 500);
    }
    const body = await parseJson(request);
    if (!body) return json({ error: "The request could not be read." }, 400);
    const pairId = String(body.pairId || "").trim();
    if (!/^[A-Za-z0-9_-]{3,128}\|[A-Za-z0-9_-]{3,128}$/.test(pairId)) {
      return json({ error: "A valid pair id is required." }, 400);
    }
    const outcome = String(body.outcome || "").trim().toLowerCase();
    if (outcome !== "merged" && outcome !== "dismissed") {
      return json({ error: "Choose merged or dismissed." }, 400);
    }
    await store.resolvePair(pairId, outcome);
    return json({ resolved: true, pairId, outcome });
  }

  return {
    findDuplicateCandidates,
    mergeDuplicate,
    flagReport,
    disputeFlag,
    resolveDispute,
    startDuplicateScan,
    stepDuplicateScan,
    duplicateScanStatus,
    resolveDuplicatePair,
  };
}
