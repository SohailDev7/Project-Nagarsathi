// US-27 Phase 2: a ward officer moves a report forward, and the owner is told.
//
// Firestore rules let staff write `status` directly, but a direct write cannot
// send a push and cannot record the timeline, so this module is the only app
// path for a status change. It checks the caller's Firebase ID token, then the
// officer's stored ward, then writes three documents in one atomic commit:
//
//   1. reports/{id}                  status + updatedAt
//   2. reports/{id}/timeline/{phase} the citizen-facing milestone
//   3. notification_outbox/{jobId}   the push job, retried by the cron
//
// The push itself is best effort and happens after the commit. A failure keeps
// the job `pending`, so the cron sweeps it instead of losing the alert.
//
// Nothing here logs a service-account key, an OAuth token or a device token.

import {
  decryptAnonymousIdentity,
  identitySecret,
  identityTagForUid,
} from "./anonymous_identity.js";

const FIRESTORE_BASE = "https://firestore.googleapis.com/v1";
const AUTH_BASE = "https://identitytoolkit.googleapis.com/v1";
const FCM_BASE = "https://fcm.googleapis.com/v1";

const REPORT_ID = /^[A-Za-z0-9_-]{3,128}$/;
const OUTBOX_COLLECTION = "notification_outbox";
const DEVICES_COLLECTION = "devices";

// Destination status flow (US-21/US-32). Each status lists the moves the
// ward may make next. A skip, a backwards move, `cancelled` or an unknown
// stored status is refused. The legacy `under_review` status stays supported.
const STATUS_FLOW = new Map([
  ["reported", ["under_review", "accepted", "rejected", "resolved"]],
  [
    "under_review",
    ["accepted", "rejected", "assigned", "in_progress", "resolved"],
  ],
  ["accepted", ["assigned", "in_progress", "resolved"]],
  ["rejected", ["under_review", "accepted"]],
  ["assigned", ["in_progress", "resolved"]],
  ["in_progress", ["resolved", "assigned"]],
  ["resolved_pending", ["resolved", "assigned", "in_progress"]],
  ["resolved", ["in_progress", "assigned"]],
  [
    "disputed",
    [
      "disputed",
      "assigned",
      "in_progress",
      "reinspection_scheduled",
      "escalated",
      "resolved",
    ],
  ],
  ["reinspection_scheduled", ["in_progress", "assigned", "resolved"]],
  ["escalated", ["in_progress", "assigned", "resolved"]],
]);

// Status -> timeline phase. The destination timeline has four phases:
// submitted, assigned, in_progress and resolved. `accepted` and legacy
// `under_review` both mean the ward has taken the case.
const STATUS_PHASE = new Map([
  ["under_review", "assigned"],
  ["accepted", "assigned"],
  ["assigned", "assigned"],
  ["in_progress", "in_progress"],
  ["resolved_pending", "in_progress"],
  ["disputed", "in_progress"],
  ["reinspection_scheduled", "in_progress"],
  ["escalated", "in_progress"],
  ["resolved", "resolved"],
  ["rejected", "submitted"],
]);

const PHASE_NOTE = new Map([
  ["assigned", "Report accepted by the ward."],
  ["in_progress", "Field work started on this report."],
  ["resolved", "Report marked as resolved."],
]);

const STATUS_NOTE = new Map([
  ["disputed", "Citizen re-opened this report; ward review restarted."],
  ["reinspection_scheduled", "Ward scheduled a field re-inspection."],
  ["escalated", "Dispute escalated to the municipality."],
  ["resolved_pending", "Field work finished; awaiting ward approval."],
]);

// How often a failed device is retried, in seconds. The cron runs every five
// minutes, so the first step is already the cron granularity.
const RETRY_DELAYS_SECONDS = [60, 300, 900, 3600, 21600];
const MAX_DEVICE_ATTEMPTS = 5;
const MAX_JOB_AGE_MS = 24 * 60 * 60 * 1000;

// Cloudflare's free plan allows 50 subrequests per invocation. A sweep of 3
// jobs costs up to 2 queries + 3 x (2 commits + 10 sends) = 38, which leaves
// room for the FCM access token. A single status change costs about 20.
const MAX_DEVICES_PER_RUN = 10;
const MAX_JOBS_PER_SWEEP = 3;
const LEASE_MS = 120 * 1000;
const NOTIFICATION_CHANNEL = "app_updates";

// US-27 Phase 3: official staff comments. The comment text is capped on the
// server, and the push carries only a short one-line excerpt of it.
const OFFICIAL_COMMENTS_COLLECTION = "official_comments";
const COMMENT_MAX_LENGTH = 1000;
const COMMENT_ID = /^[A-Za-z0-9_-]{8,64}$/;

// US-38: emergency responder alerts. These jobs live in the same outbox as
// report status jobs, so the existing cron retry, device tracking and service
// account push path are reused.
const EMERGENCY_TYPE = "emergency_hazard";
const EMERGENCY_CHANNEL = "emergency_alerts";
const RESPONDER_DEVICES_ROOT = "responder_devices";
const EMERGENCY_MAX_RECIPIENTS = 10;

// US-38 Stage 3: responder "On My Way" responses and municipal audit trail.
const EMERGENCY_ON_WAY_TYPE = "emergency_on_way";
const EMERGENCY_DISPATCHES_COLLECTION = "emergency_dispatches";
// Rough urban emergency travel speed (about 30 km/h) used for the ETA estimate.
const EMERGENCY_SPEED_METERS_PER_MINUTE = 500;
const EMERGENCY_ETA_MAX_MINUTES = 240;
// Short excerpt length kept for push copy helpers.
const COMMENT_EXCERPT_LENGTH = 120;

// US-32 assignment and progress fields accepted with a status transition. The
// worker writes them in the same service-account commit as the status, so the
// app never needs a direct Firestore write that security rules could reject.
const ASSIGNED_TEAM = /^[a-z][a-z0-9_]{1,31}$/;
const PROGRESS_NOTE_MIN = 5;
const PROGRESS_NOTE_MAX = 280;

// US-27 Phase 4: supporter fan-out. One fan-out job pages through the report's
// `likedBy` list and creates one small delivery job per supporter. Each
// supporter costs 2 reads (profile + devices), so a batch of 6 costs about 15
// subrequests: 3 fan-out jobs in one sweep stay under the 50 limit.
const FANOUT_TYPE = "report_fanout";
const SUPPORTERS_BATCH_SIZE = 6;
// US-27 review: the supporter list is snapshotted at event time into bounded
// chunk documents in the same atomic commit as the event. A chunk holds at
// most 500 UIDs (well below the 1 MiB Firestore document limit), and the
// report's own `likedBy` field caps the total list, so the number of chunks
// stays far below the 500-write commit limit and the Worker subrequest budget.
const SNAPSHOT_COLLECTION = "notification_snapshots";
const SNAPSHOT_CHUNK_SIZE = 500;
const SUPPORTER_EVENT_TYPES = new Set([
  "report_status_supporter",
  "report_comment_supporter",
  "report_status_watcher",
]);
// The app stores the push preference under NotificationChannel.push.key.
const NOTIFICATION_PREF_KEY = "push";
const EMAIL_CHANNEL_KEY = "email";
// Status transitions that trigger an email update. Every status a ward can move
// a report to gets an email, the same way the resolved update already works.
const EMAIL_STATUS_TRANSITIONS = new Set([
  "under_review",
  "accepted",
  "rejected",
  "assigned",
  "in_progress",
  "resolved_pending",
  "disputed",
  "reinspection_scheduled",
  "escalated",
  "resolved",
]);

const DISPUTE_RESPONSE_MAX = 1000;
const REINSPECTION_NOTE_MAX = 300;
const ESCALATION_REASON_MAX = 120;
const ESCALATION_NOTE_MAX = 500;
const RESOLUTION_NOTE_MIN = 5;
const RESOLUTION_NOTE_MAX = 1000;
const MAX_RESOLUTION_PHOTOS = 5;
const ISO_DATE = /^\d{4}-\d{2}-\d{2}$/;
const TIME_24H = /^([01]\d|2[0-3]):[0-5]\d$/;

// A staff record must say exactly `staff`. `admin` is refused on purpose:
// this endpoint advances a ward's work, not staff administration. Super admins
// are recognised by their verified email plus `config/admins` instead.
const OFFICER_ROLE = "staff";

// Municipality dashboard accounts. Keep in step with the app's
// StaffAuthService municipality email list.
const MUNICIPALITY_ACCOUNT_EMAILS = new Map([
  ["kmcmunicipality@nagarsathi.com", "KMC"],
  ["lmcmunicipality@nagarsathi.com", "LMC"],
]);

function municipalityAccountFor(email) {
  return (
    MUNICIPALITY_ACCOUNT_EMAILS.get(
      String(email || "")
        .trim()
        .toLowerCase(),
    ) || ""
  );
}

// The only status moves a field worker may make: start work and mark resolved.
const WORKER_STATUSES = new Set(["in_progress", "resolved"]);
const ASSIGNED_WORKER_ID = /^\d{6}$/;

// Known spellings of the two municipalities. Ward numbers stay strict.
/// Great-circle distance in metres between two GPS points.
function haversineMeters(lat1, lng1, lat2, lng2) {
  const toRad = (value) => (Number(value) * Math.PI) / 180;
  const earthRadius = 6371000;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(toRad(lat1)) *
      Math.cos(toRad(lat2)) *
      Math.sin(dLng / 2) *
      Math.sin(dLng / 2);
  return earthRadius * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

/// Approximate travel ETA in minutes from the responder's current GPS point to
/// the emergency report. Returns null when either point is missing or invalid,
/// so callers can record the response without an ETA.
function computeEtaMinutes(reportLat, reportLng, responderLat, responderLng) {
  const rLat = Number(reportLat);
  const rLng = Number(reportLng);
  const xLat = Number(responderLat);
  const xLng = Number(responderLng);
  if (
    !Number.isFinite(rLat) ||
    !Number.isFinite(rLng) ||
    !Number.isFinite(xLat) ||
    !Number.isFinite(xLng) ||
    rLat < -90 ||
    rLat > 90 ||
    rLng < -180 ||
    rLng > 180 ||
    xLat < -90 ||
    xLat > 90 ||
    xLng < -180 ||
    xLng > 180
  ) {
    return null;
  }
  const meters = haversineMeters(xLat, xLng, rLat, rLng);
  if (!Number.isFinite(meters)) return null;
  const minutes = Math.ceil(meters / EMERGENCY_SPEED_METERS_PER_MINUTE);
  return Math.max(1, Math.min(EMERGENCY_ETA_MAX_MINUTES, minutes));
}

function municipalityKey(value) {
  const text = String(value || "").trim().toUpperCase();
  if (!text) return "";
  if (text === "KMC" || text === "KTM" || text.includes("KATHMANDU")) {
    return "KMC";
  }
  if (text === "LMC" || text.includes("LALITPUR")) return "LMC";
  return text;
}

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

function stringValue(value) {
  return { stringValue: String(value) };
}

function intValue(value) {
  return { integerValue: String(Math.trunc(Number(value) || 0)) };
}

function timeValue(millis) {
  return { timestampValue: new Date(millis).toISOString() };
}

/// The short code the citizen reads out, e.g. `NS-MGK31S`.
///
/// Must match `lib/utils/tracking_code.dart`: FNV-1a over the report id, then
/// base 32 with the letters I, L, O and U removed. It is derived, never stored.
/// Both sides are pinned to the same known value in their tests:
/// `rep_1` -> `NS-MGK31S`.
function trackingCodeFor(reportId) {
  const alphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";
  let hash = 0x811c9dc5;
  for (const unit of String(reportId).split("").map((c) => c.charCodeAt(0))) {
    hash ^= unit;
    hash = Math.imul(hash, 0x01000193) >>> 0;
  }
  let value = hash;
  let code = "";
  for (let index = 0; index < 6; index += 1) {
    code += alphabet[value % alphabet.length];
    value = Math.floor(value / alphabet.length);
  }
  return `NS-${code}`;
}

/// One safe line of an official comment for the push body: whitespace runs
/// collapse to one space, and long text is cut at [max] with an ellipsis. The
/// stored comment keeps the full text; only the notification is shortened.
/// Short, stable key for one report state (its stored updateTime). Two status
/// transitions on the same report therefore get different outbox and history
/// ids, while a retried request sees the new status and returns unchanged.
function eventStamp(updateTime, fallbackAt) {
  const parsed = Date.parse(String(updateTime || ""));
  const millis = Number.isFinite(parsed) ? parsed : fallbackAt;
  return Math.trunc(Number(millis) || 0).toString(36);
}

/// Appends one public progress note without replacing older notes.
function progressNoteTransform(note, callerEmail, at) {
  return {
    fieldPath: "progressNotes",
    appendMissingElements: {
      values: [
        {
          mapValue: {
            fields: {
              id: stringValue(`note_${at.toString(36)}`),
              body: stringValue(note),
              createdAt: stringValue(new Date(at).toISOString()),
              author: stringValue(callerEmail || "Ward officer"),
            },
          },
        },
      ],
    },
  };
}

function safeExcerpt(text, max = COMMENT_EXCERPT_LENGTH) {
  const flat = String(text || "")
    .replace(/\s+/g, " ")
    .trim();
  if (flat.length <= max) return flat;
  return `${flat.slice(0, max - 1).trimEnd()}…`;
}

/// Short stable key for a device token, used as a map key so a token is never
/// printed in a log or a response. FCM tokens are long and may hold characters
/// Firestore map keys dislike; a hash avoids both problems.
async function deviceKey(token) {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(String(token)),
  );
  return Array.from(new Uint8Array(digest))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("")
    .slice(0, 20);
}

/// Reads a stored timestamp, or `null` when the field is missing or unreadable.
/// A missing field must never be treated as "due now".
function timestampMillis(value) {
  if (value === null || value === undefined) return null;
  if (typeof value === "number") return Number.isFinite(value) ? value : null;
  const text = String(value).trim();
  if (!text) return null;
  const parsed = Date.parse(text);
  return Number.isFinite(parsed) ? parsed : null;
}

/// Firestore returns a stored timestamp as an ISO string, while a job built in
/// this run still holds a number. Accept both.
function toMillis(value, fallback = 0) {
  if (typeof value === "number" && Number.isFinite(value)) return value;
  const parsed = Date.parse(String(value || ""));
  return Number.isFinite(parsed) ? parsed : fallback;
}

/// Supporters are the citizen UIDs in `report.likedBy`. The report owner is
/// left out here: the owner gets their own notification job, so they never get
/// a second "report you supported" copy. Duplicate or blank entries are dropped.
function supporterUids(report, ownerUid) {
  const raw = Array.isArray(report?.likedBy) ? report.likedBy : [];
  const owner = String(ownerUid || "").trim();
  const seen = new Set();
  const result = [];
  for (const value of raw) {
    const uid = String(value || "").trim();
    if (!uid || uid === owner || seen.has(uid)) continue;
    seen.add(uid);
    result.push(uid);
  }
  return result;
}

/// Citizens who pressed "Notify me" on a report (`reports/{id}/watchers`). The
/// owner and the supporters are left out: they already get their own copy of
/// the same status update. Blank or duplicate entries are dropped.
function watcherRecipientUids(rows, ownerUid, supporters) {
  const skip = new Set([String(ownerUid || "").trim(), ...(supporters || [])]);
  const seen = new Set();
  const result = [];
  for (const row of Array.isArray(rows) ? rows : []) {
    const uid = String(row?.data?.uid || row?.id || "").trim();
    if (!uid || skip.has(uid) || seen.has(uid)) continue;
    seen.add(uid);
    result.push(uid);
  }
  return result;
}

/// Mirrors `UserProfile.fromFirestore`: a missing or empty `notificationChannels`
/// list means push is on. Push is off only when the list names other channels
/// and leaves out `push`.
function pushDisabledFor(userData) {
  const raw = userData?.notificationChannels;
  if (!Array.isArray(raw) || raw.length === 0) return false;
  const channels = raw.map((entry) =>
    String(entry || "")
      .trim()
      .toLowerCase(),
  );
  return !channels.includes(NOTIFICATION_PREF_KEY);
}

// Email is opt-in through the citizen's channel list. An account with no
// stored channels keeps the old default of push only, but a missing list is
// treated as "not yet chosen", so legacy accounts can still receive updates.
function emailEnabledFor(userData) {
  const raw = userData?.notificationChannels;
  if (!Array.isArray(raw) || raw.length === 0) return true;
  const channels = raw.map((entry) =>
    String(entry || "")
      .trim()
      .toLowerCase(),
  );
  return channels.includes(EMAIL_CHANNEL_KEY);
}

function isValidEmail(value) {
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(String(value || "").trim());
}

function retryDelayMillis(attempts) {
  const index = Math.min(Math.max(attempts, 0), RETRY_DELAYS_SECONDS.length - 1);
  return RETRY_DELAYS_SECONDS[index] * 1000;
}

export function createReportStatusHandlers({
  projectId,
  accessToken,
  messagingAccessToken,
  superAdminEmails = new Set(),
  fetch: fetchImpl = (...args) => fetch(...args),
  now = Date.now,
  logger = console,
  sendMail,
  mail,
  mailer,
  email,
  sendEmail,
} = {}) {
  const mailCandidates = [sendMail, mail, mailer, email, sendEmail].filter(
    (value) => typeof value === "function",
  );
  // Temporary diagnostics for status emails. Only enum labels, booleans and a
  // short reason code leave this log: no address, id, token, header or content.
  const sendStatusEmail = async (env, message, diag = null) => {
    if (mailCandidates.length > 0) {
      const candidate = mailCandidates[0];
      if (diag) diag.gmailAttempted = true;
      try {
        const result =
          candidate.length >= 2
            ? await candidate(env, message)
            : await candidate(message);
        if (diag) {
          diag.appsScriptStatus = Number.isFinite(result?.httpStatus)
            ? result.httpStatus
            : null;
          diag.appsScriptSent =
            typeof result?.sent === "boolean" ? result.sent : null;
        }
        return result;
      } catch (error) {
        logger?.error?.("Status email failed", {
          code: String(error?.message || error),
        });
        if (diag) diag.reason = "failed";
        return { ok: false, error: String(error?.message || error) };
      }
    }
    if (env?.GMAIL_MAIL_ENDPOINT && env?.GMAIL_MAIL_SECRET) {
      if (diag) diag.gmailAttempted = true;
      try {
        const response = await fetchImpl(env.GMAIL_MAIL_ENDPOINT, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            apiKey: env.GMAIL_MAIL_SECRET,
            to: message.to,
            subject: message.subject,
            text: message.text,
            html: message.html,
          }),
        });
        if (diag) diag.appsScriptStatus = response.status;
        if (!response.ok) {
          const detail = await response.text().catch(() => "");
          if (diag) diag.appsScriptSent = false;
          return { ok: false, detail };
        }
        // Same contract as the OTP sender: Apps Script answers HTTP 200 with
        // `{ error }` on a rejected key or recipient, so only `sent: true`
        // means the message was handed to Gmail.
        const mailPayload = await response.json().catch(() => null);
        if (diag) diag.appsScriptSent = mailPayload?.sent === true;
        if (!mailPayload || mailPayload.sent !== true) {
          return {
            ok: false,
            error: mailPayload?.error || "The email could not be sent.",
          };
        }
        return { ok: true };
      } catch (error) {
        logger?.error?.("Status email failed", {
          code: String(error?.message || error),
        });
        if (diag) diag.reason = "failed";
        return { ok: false, error: String(error?.message || error) };
      }
    }
    if (diag) diag.reason = "failed";
    return { ok: false, skipped: true };
  };

  function safeStatusForLog(status) {
    const value = String(status || "")
      .trim()
      .toLowerCase();
    return value === "reported" ||
      value === "cancelled" ||
      STATUS_PHASE.has(value)
      ? value
      : "unknown";
  }

  function logStatusEmailDiagnostic(current, target, fields = {}) {
    logger?.info?.("Status email diagnostic", {
      transition: `${safeStatusForLog(current)}->${safeStatusForLog(target)}`,
      emailBranch: false,
      recipientFound: false,
      gmailAttempted: false,
      appsScriptStatus: null,
      appsScriptSent: null,
      emailState: "skipped",
      reason: null,
      ...fields,
    });
  }
  async function contextFor(env) {
    const project = projectId(env);
    const token = project ? await accessToken(env) : null;
    if (!project || !token) return null;
    return { project, token };
  }

  function safeOrigin(request) {
    try {
      return new URL(request.url).origin;
    } catch {
      return "";
    }
  }

  function firstReportPhoto(report) {
    const thumbnails = Array.isArray(report?.photoThumbnails)
      ? report.photoThumbnails
      : [];
    const photos = Array.isArray(report?.photoUrls) ? report.photoUrls : [];
    for (const value of [...thumbnails, ...photos]) {
      const url = String(value || "").trim();
      if (url) return url;
    }
    return String(report?.photoUrl || report?.photoThumbnail || "").trim();
  }

  function officialResponseText(progressNote, report, status) {
    const note = String(progressNote || "").trim();
    if (note) return note;
    if (status === "disputed") {
      const response = String(report?.officerResponse || "").trim();
      if (response) return response;
    }
    if (status === "reinspection_scheduled") {
      const date = String(report?.reinspectionDate || "").trim();
      const time = String(report?.reinspectionTime || "").trim();
      const text = String(report?.reinspectionNote || "").trim();
      if (date && time && text) {
        return `Re-inspection scheduled for ${date} at ${time}: ${text}`;
      }
    }
    if (status === "escalated") {
      const reason = String(report?.escalationReason || "").trim();
      const text = String(report?.escalationNote || "").trim();
      if (reason || text) {
        return [reason, text].filter(Boolean).join(": ");
      }
    }
    if (status === "resolved") {
      const resolution = String(report?.resolutionNote || "").trim();
      if (resolution) return resolution;
    }
    const notes = Array.isArray(report?.progressNotes)
      ? report.progressNotes
      : [];
    const last = notes.length ? notes[notes.length - 1] : null;
    const body = String(last?.body || last?.text || "").trim();
    if (body) return body;
    return PHASE_NOTE.get(status) || STATUS_NOTE.get(status) || statusLabelFor(status);
  }

  function trackingLinkFor(request, reportId) {
    const origin = safeOrigin(request);
    const base = origin || "https://nagarsathi-push.sohailk2064.workers.dev";
    return `${base}/r/${encodeURIComponent(String(reportId || "").trim())}`;
  }

  function isValidUrl(value) {
    const text = String(value || "").trim();
    return /^https?:\/\//i.test(text);
  }

  function escapeHtml(value) {
    return String(value || "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");
  }

  async function ownerEmailAddress(ctx, uid, env) {
    if (!uid) return "";
    const profile = await readDocument(ctx, `users/${uid}`);
    if (profile.state === "found") {
      for (const field of ["email", "emailAddress", "mail"]) {
        const value = String(profile.data?.[field] || "").trim();
        if (isValidEmail(value)) return value;
      }
    }
    if (ctx?.project && ctx?.token) {
      try {
        const response = await fetchImpl(
          `${AUTH_BASE}/projects/${ctx.project}/accounts:lookup`,
          {
            method: "POST",
            headers: {
              Authorization: `Bearer ${ctx.token}`,
              "Content-Type": "application/json",
            },
            body: JSON.stringify({ localId: [uid] }),
          },
        );
        if (response.ok) {
          const payload = await response.json().catch(() => null);
          const user = Array.isArray(payload?.users)
            ? payload.users[0]
            : null;
          const value = String(user?.email || "").trim();
          if (isValidEmail(value)) return value;
        }
      } catch {
        // Email lookup is best effort.
      }
    }
    return "";
  }

  function base64UrlEncode(text) {
    const bytes = new TextEncoder().encode(String(text || ""));
    let binary = "";
    for (const byte of bytes) binary += String.fromCharCode(byte);
    return btoa(binary)
      .replace(/\+/g, "-")
      .replace(/\//g, "_")
      .replace(/=+$/g, "");
  }

  function base64UrlDecode(text) {
    const normalized = String(text || "")
      .replace(/-/g, "+")
      .replace(/_/g, "/");
    const padded = normalized + "=".repeat((4 - (normalized.length % 4)) % 4);
    const binary = atob(padded);
    const bytes = Uint8Array.from(binary, (char) => char.charCodeAt(0));
    return new TextDecoder().decode(bytes);
  }

  async function hmacSha256Base64Url(secret, value) {
    const key = await crypto.subtle.importKey(
      "raw",
      new TextEncoder().encode(String(secret || "")),
      { name: "HMAC", hash: "SHA-256" },
      false,
      ["sign"],
    );
    const signature = await crypto.subtle.sign(
      "HMAC",
      key,
      new TextEncoder().encode(String(value || "")),
    );
    const bytes = new Uint8Array(signature);
    let binary = "";
    for (const byte of bytes) binary += String.fromCharCode(byte);
    return btoa(binary)
      .replace(/\+/g, "-")
      .replace(/\//g, "_")
      .replace(/=+$/g, "");
  }

  async function signPreferenceToken(env, uid) {
    const secret = String(
      env?.GMAIL_MAIL_SECRET || env?.OTP_PEPPER || "",
    ).trim();
    const payload = {
      uid: String(uid || "").trim(),
      exp: Number(now()) + 365 * 24 * 60 * 60 * 1000,
    };
    const encoded = base64UrlEncode(JSON.stringify(payload));
    if (!secret) return encoded;
    const signature = await hmacSha256Base64Url(secret, encoded);
    return `${encoded}.${signature}`;
  }

  async function verifyPreferenceToken(env, token) {
    const value = String(token || "").trim();
    if (!value) return "";
    const parts = value.split(".");
    if (parts.length !== 2) return "";
    const [encoded, signature] = parts;
    const secret = String(
      env?.GMAIL_MAIL_SECRET || env?.OTP_PEPPER || "",
    ).trim();
    if (!secret) return "";
    const expected = await hmacSha256Base64Url(secret, encoded);
    if (signature !== expected) return "";
    try {
      const payload = JSON.parse(base64UrlDecode(encoded));
      if (Number(payload?.exp || 0) < Number(now())) return "";
      return String(payload?.uid || "").trim();
    } catch {
      return "";
    }
  }

  async function unsubscribeLink(env, uid, request) {
    const origin = safeOrigin(request);
    const base =
      origin || "https://nagarsathi-push.sohailk2064.workers.dev";
    const token = await signPreferenceToken(env, uid);
    return `${base}/email-preferences?token=${encodeURIComponent(token)}&action=unsubscribe`;
  }

  function statusBadge(status) {
    const label = statusLabelFor(status);
    const color =
      status === "resolved"
        ? "#2E7D0B"
        : status === "in_progress"
          ? "#E8730C"
          : status === "accepted"
            ? "#1CB0F6"
            : "#57685A";
    return `<span style="display:inline-block;padding:6px 12px;border-radius:999px;background:${color};color:#ffffff;font-size:12px;font-weight:800;letter-spacing:.3px;">${escapeHtml(
      label,
    )}</span>`;
  }

  function buildStatusEmail({
    status,
    trackingCode,
    photoUrl,
    officialResponse,
    trackingLink,
    unsubscribeUrl,
  }) {
    const label = statusLabelFor(status);
    const badge = statusBadge(status);
    const safePhoto = isValidUrl(photoUrl) ? photoUrl.trim() : "";
    const photoHtml = safePhoto
      ? `<img src="${escapeHtml(safePhoto)}" alt="Report photo" width="100%" style="display:block;width:100%;max-width:560px;height:auto;border-radius:14px;border:1px solid #DCEAD0;" />`
      : `<div style="padding:18px;border-radius:14px;background:#F1F8EC;border:1px solid #DCEAD0;color:#5B7166;font-size:13px;font-weight:700;">No photo available for this report.</div>`;
    const responseText = String(officialResponse || "").trim();
    const subject = `Report ${trackingCode} update: ${label}`;
    const text = [
      `Your report ${trackingCode} is now ${label}.`,
      "",
      `Status: ${label}`,
      responseText ? `Official response: ${responseText}` : "",
      safePhoto ? `Photo: ${safePhoto}` : "",
      `Track your report: ${trackingLink}`,
      "",
      `Manage email preferences or unsubscribe: ${unsubscribeUrl}`,
    ]
      .filter(Boolean)
      .join("\n");
    const html = `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>${escapeHtml(subject)}</title>
<style>
@media (max-width:600px){.wrap{padding:16px !important}.card{padding:18px !important}.title{font-size:20px !important}}
</style>
</head>
<body style="margin:0;padding:0;background:#F2F9EB;font-family:Arial,Helvetica,sans-serif;color:#12321F;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#F2F9EB;">
<tr><td align="center" class="wrap" style="padding:24px;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:560px;background:#ffffff;border:1px solid #DCEAD0;border-radius:22px;overflow:hidden;">
<tr><td class="card" style="padding:24px;">
<p style="margin:0 0 12px;font-size:12px;font-weight:800;text-transform:uppercase;letter-spacing:.9px;color:#7C8E84;">NagarSathi report update</p>
<h1 class="title" style="margin:0 0 12px;font-size:22px;line-height:1.28;font-weight:800;color:#12321F;">Report ${escapeHtml(
      trackingCode,
    )}</h1>
<div style="margin:0 0 16px;">${badge}</div>
<p style="margin:0 0 16px;font-size:15px;line-height:1.6;color:#1B3B28;">Your report status is now <strong>${escapeHtml(
      label,
    )}</strong>.</p>
<div style="margin:0 0 16px;">${photoHtml}</div>
${
  responseText
    ? `<div style="margin:0 0 16px;padding:14px;border-radius:14px;background:#F1F8EC;border:1px solid #DCEAD0;">
<p style="margin:0 0 6px;font-size:11px;font-weight:800;text-transform:uppercase;letter-spacing:.9px;color:#7C8E84;">Official response</p>
<p style="margin:0;font-size:14px;line-height:1.5;color:#1B3B28;overflow-wrap:anywhere;">${escapeHtml(
        responseText,
      )}</p>
</div>`
    : ""
}
<p style="margin:0 0 8px;font-size:13px;font-weight:700;color:#5B7166;">Direct tracking link</p>
<p style="margin:0 0 18px;"><a href="${escapeHtml(
      trackingLink,
    )}" style="color:#14472A;font-weight:800;word-break:break-all;">${escapeHtml(
      trackingLink,
    )}</a></p>
<p style="margin:0;font-size:12px;line-height:1.5;color:#5B7166;">Manage email preferences or <a href="${escapeHtml(
      unsubscribeUrl,
    )}" style="color:#14472A;">unsubscribe</a>.</p>
</td></tr>
</table>
</td></tr>
</table>
</body>
</html>`;
    return { subject, text, html };
  }

  function buildCommentEmail({
    trackingCode,
    authorName,
    commentText,
    trackingLink,
    unsubscribeUrl,
  }) {
    const author =
      String(authorName || "").trim() || "Ward Officer";
    const comment = String(commentText || "").trim();
    const subject = `New official comment on report ${trackingCode}`;
    const text = [
      `Your report ${trackingCode} has a new official comment from ${author}.`,
      "",
      `Comment: ${comment}`,
      `Track your report: ${trackingLink}`,
      "",
      `Manage email preferences or unsubscribe: ${unsubscribeUrl}`,
    ].join("\n");
    const html = `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>${escapeHtml(subject)}</title>
<style>
@media (max-width:600px){.wrap{padding:16px !important}.card{padding:18px !important}.title{font-size:20px !important}}
</style>
</head>
<body style="margin:0;padding:0;background:#F2F9EB;font-family:Arial,Helvetica,sans-serif;color:#12321F;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#F2F9EB;">
<tr><td align="center" class="wrap" style="padding:24px;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:560px;background:#ffffff;border:1px solid #DCEAD0;border-radius:22px;overflow:hidden;">
<tr><td class="card" style="padding:24px;">
<p style="margin:0 0 12px;font-size:12px;font-weight:800;text-transform:uppercase;letter-spacing:.9px;color:#7C8E84;">NagarSathi official comment</p>
<h1 class="title" style="margin:0 0 12px;font-size:22px;line-height:1.28;font-weight:800;color:#12321F;">Report ${escapeHtml(
      trackingCode,
    )}</h1>
<p style="margin:0 0 16px;font-size:15px;line-height:1.6;color:#1B3B28;">${escapeHtml(
      author,
    )} added an official comment to your report.</p>
<div style="margin:0 0 16px;padding:14px;border-radius:14px;background:#F1F8EC;border:1px solid #DCEAD0;">
<p style="margin:0 0 6px;font-size:11px;font-weight:800;text-transform:uppercase;letter-spacing:.9px;color:#7C8E84;">Official comment</p>
<p style="margin:0;font-size:14px;line-height:1.5;color:#1B3B28;overflow-wrap:anywhere;">${escapeHtml(
      comment,
    )}</p>
</div>
<p style="margin:0 0 8px;font-size:13px;font-weight:700;color:#5B7166;">Direct tracking link</p>
<p style="margin:0 0 18px;"><a href="${escapeHtml(
      trackingLink,
    )}" style="color:#14472A;font-weight:800;word-break:break-all;">${escapeHtml(
      trackingLink,
    )}</a></p>
<p style="margin:0;font-size:12px;line-height:1.5;color:#5B7166;">Manage email preferences or <a href="${escapeHtml(
      unsubscribeUrl,
    )}" style="color:#14472A;">unsubscribe</a>.</p>
</td></tr>
</table>
</td></tr>
</table>
</body>
</html>`;
    return { subject, text, html };
  }

  function htmlResponse(html, status = 200) {
    return new Response(String(html || ""), {
      status,
      headers: { "Content-Type": "text/html; charset=utf-8" },
    });
  }

  function documentName(project, path) {
    return `projects/${project}/databases/(default)/documents/${path}`;
  }

  async function readDocument(ctx, path) {
    const response = await fetchImpl(
      `${FIRESTORE_BASE}/projects/${ctx.project}/databases/(default)/documents/${path}`,
      { headers: { Authorization: `Bearer ${ctx.token}` } },
    ).catch(() => null);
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

  async function listDocuments(ctx, path) {
    const response = await fetchImpl(
      `${FIRESTORE_BASE}/projects/${ctx.project}/databases/(default)/documents/${path}?pageSize=100`,
      { headers: { Authorization: `Bearer ${ctx.token}` } },
    ).catch(() => null);
    if (!response || !response.ok) return null;
    const payload = await response.json().catch(() => null);
    const documents = Array.isArray(payload?.documents) ? payload.documents : [];
    return documents.map((document) => ({
      id: String(document.name || "").split("/").pop() || "",
      name: document.name,
      updateTime: document.updateTime,
      data: fieldsToObject(document.fields),
    }));
  }

  /// Asks Firestore for documents whose [fieldPath] timestamp is at or before
  /// [millis]. A single-field range needs no composite index, and due jobs
  /// outside the first page are still found because the filter runs in
  /// Firestore, not after the fact.
  async function queryDueJobs(ctx, fieldPath, millis, limit) {
    const response = await fetchImpl(
      `${FIRESTORE_BASE}/projects/${ctx.project}/databases/(default)/documents:runQuery`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${ctx.token}`,
        },
        body: JSON.stringify({
          structuredQuery: {
            from: [{ collectionId: OUTBOX_COLLECTION }],
            where: {
              fieldFilter: {
                field: { fieldPath },
                op: "LESS_THAN_OR_EQUAL",
                value: { timestampValue: new Date(millis).toISOString() },
              },
            },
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
        name: row.document.name,
        updateTime: row.document.updateTime,
        data: fieldsToObject(row.document.fields),
      }));
  }

  /// The caller's uid comes from Identity Toolkit, never from the request body.
  async function callerFor(request, ctx) {
    const idToken = readBearerToken(request);
    if (!idToken) {
      return { response: json({ error: "Sign in as a ward officer." }, 401) };
    }

    const lookup = await fetchImpl(
      `${AUTH_BASE}/projects/${ctx.project}/accounts:lookup`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${ctx.token}`,
        },
        body: JSON.stringify({ idToken }),
      },
    ).catch(() => null);
    if (!lookup || !lookup.ok) {
      return {
        response: json({ error: "Your session has expired. Sign in again." }, 401),
      };
    }

    const payload = await lookup.json().catch(() => null);
    const user = Array.isArray(payload?.users) ? payload.users[0] : null;
    if (!user?.localId) {
      return { response: json({ error: "Sign in as a ward officer." }, 401) };
    }

    return {
      uid: String(user.localId),
      email: String(user.email || "").trim().toLowerCase(),
    };
  }

  /// Super admins are chosen by the stored config, never by the request.
  /// `config/admins` wins when it is readable; the built-in list is the
  /// fallback while that document is missing.
  async function isSuperAdmin(ctx, email) {
    if (!email) return false;
    const config = await readDocument(ctx, "config/admins");
    const configured = (config?.data?.emails || [])
      .map((entry) => String(entry || "").trim().toLowerCase())
      .filter(Boolean);
    if (configured.length > 0) return configured.includes(email);
    return superAdminEmails.has(email);
  }

  /// An assigned field worker passes: active `field_workers` account whose
  /// workerId matches the report's `assignedWorkerId`. A worker is not tied to
  /// a ward, and may only start work or mark the report resolved.
  function workerForReport(workerData, report, target) {
    if (!workerData) return "Your worker record was not found.";
    const active =
      typeof workerData.active === "boolean"
        ? workerData.active
        : workerData.status === "active";
    if (!active) return "This worker account is not active.";
    if (!WORKER_STATUSES.has(target)) {
      return "Your account cannot change reports to this status.";
    }
    const workerId = String(workerData.workerId || "").trim();
    const assignedWorkerId = String(report.assignedWorkerId || "").trim();
    if (!workerId || !assignedWorkerId || workerId !== assignedWorkerId) {
      return "This report is not assigned to you.";
    }
    return null;
  }

  /// An ordinary active ward officer passes: role `staff`, active, and the
  /// report sits in their ward. The manager flag is deliberately not required.
  function officerForWard(staffData, report) {
    if (!staffData) return "Your staff record was not found.";
    const active = staffData.status === "active" || staffData.active === true;
    if (!active) return "This staff account is not active.";
    const role = staffData.role;
    if (role && role !== OFFICER_ROLE) {
      return "Your account cannot change reports.";
    }

    const ward = Number(staffData.assignedWard ?? staffData.ward);
    const reportWard = Number(report.ward);
    if (!Number.isFinite(ward) || !Number.isFinite(reportWard)) {
      return "This report has no ward on record.";
    }
    if (ward !== reportWard) {
      return "This report belongs to another ward.";
    }

    const staffMunicipality = municipalityKey(staffData.municipality);
    const reportMunicipality = municipalityKey(report.municipality);
    if (
      staffMunicipality &&
      reportMunicipality &&
      staffMunicipality !== reportMunicipality
    ) {
      return "This report belongs to another municipality.";
    }
    return null;
  }

  async function ownerOf(report, reportId, env) {
    for (const field of ["reporterId", "userId", "authorId"]) {
      const value = String(report[field] || "").trim();
      if (value) return value;
    }
    // US-35: an anonymous report stores only the encrypted identity, so the
    // backend decrypts it to reach the owner for notifications.
    const cipher = String(report.identityCipher || "").trim();
    if (cipher) {
      const identity = await decryptAnonymousIdentity(
        identitySecret(env),
        cipher,
        `report:${reportId}`,
      );
      const uid = String(identity?.uid || "").trim();
      if (uid) return uid;
    }
    return "";
  }

  /// Reads the owner's registered devices. The document id is the FCM token,
  /// so a token appears here once even after a re-registration.
  async function deviceTokensFor(ctx, uid) {
    if (!uid) return [];
    const tokens = [];
    const seen = new Set();
    const add = (value) => {
      const token = String(value || "").trim();
      if (!token || seen.has(token)) return;
      seen.add(token);
      tokens.push(token);
    };

    const rows = await listDocuments(ctx, `users/${uid}/${DEVICES_COLLECTION}`);
    for (const row of rows || []) {
      add(row.data?.token || row.id);
    }
    if (tokens.length > 0) return tokens;

    // Legacy fallback: the app's original registration writes
    // `users/{uid}.fcmTokens`, which is where the initial report notification
    // still goes. A device that only has that list must receive status pushes
    // too, until its next sign-in saves a `devices/{token}` row.
    const profile = await readDocument(ctx, `users/${uid}`);
    const legacy = profile.state === "found" ? profile.data?.fcmTokens : null;
    if (Array.isArray(legacy)) {
      for (const value of legacy) add(value);
    }
    return tokens;
  }

  async function writeCommit(ctx, writes) {
    const response = await fetchImpl(
      `${FIRESTORE_BASE}/projects/${ctx.project}/databases/(default)/documents:commit`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${ctx.token}`,
        },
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
        response.status === 400 ||
        status === "FAILED_PRECONDITION" ||
        status === "ABORTED" ||
        status === "ALREADY_EXISTS";
      return { ok: false, conflict };
    }
    const payload = await response.json().catch(() => null);
    const results = Array.isArray(payload?.writeResults)
      ? payload.writeResults
      : [];
    return {
      ok: true,
      // One result per write, in the same order. Callers must pick their own
      // document, never the first one.
      results,
      commitTime: payload?.commitTime || new Date(now()).toISOString(),
      raw: payload,
    };
  }

  function devicesMapValue(entries) {
    const fields = {};
    for (const entry of entries) {
      fields[entry.key] = {
        mapValue: {
          fields: {
            token: stringValue(entry.token),
            state: stringValue(entry.state || "pending"),
            attempts: intValue(entry.attempts || 0),
          },
        },
      };
    }
    return { mapValue: { fields } };
  }

  function statusLabelFor(status) {
    switch (status) {
      case "reported":
        return "reported";
      case "under_review":
        return "under review";
      case "accepted":
        return "accepted by the ward";
      case "rejected":
        return "not accepted by the ward";
      case "assigned":
        return "assigned to a field team";
      case "in_progress":
        return "in progress";
      case "resolved_pending":
        return "awaiting ward approval";
      case "disputed":
        return "re-opened by the citizen";
      case "reinspection_scheduled":
        return "re-inspection scheduled";
      case "escalated":
        return "escalated to the municipality";
      case "resolved":
        return "resolved";
      default:
        return "updated";
    }
  }

  /// A field worker may only start an assigned report and then resolve it.
  /// The worker account must be active and match the report's assigned id.
  function workerForReport(workerData, report) {
    const worker = workerData || {};
    const active = worker.active === true || worker.status === "active";
    if (!active) return "This worker account is not active.";
    const workerId = String(worker.workerId || "").trim();
    const assignedWorkerId = String(report?.assignedWorkerId || "").trim();
    if (!workerId || !assignedWorkerId || workerId !== assignedWorkerId) {
      return "This report is assigned to another field worker.";
    }
    return null;
  }

  function emergencyCategoryLabel(value) {
    const key = String(value || "").trim().toLowerCase();
    if (key.includes("live_wire") || key.includes("live")) return "Live wire";
    if (key.includes("gas")) return "Gas leak";
    if (key.includes("collapse")) return "Structural collapse";
    const cleaned = key.replace(/^emergency_/, "").replace(/_/g, " ").trim();
    return cleaned || "Hazard";
  }

  function emergencyNotificationCopy({ title, body }) {
    const cleanTitle = String(title || "").trim();
    const cleanBody = String(body || "").trim();
    return {
      title: (cleanTitle || "EMERGENCY HAZARD").slice(0, 120),
      body: (cleanBody || "Emergency response needed. Tap to respond.").slice(0, 240),
    };
  }

  function notificationCopy({ type, trackingCode, status, excerpt, etaMinutes }) {
    if (type === EMERGENCY_ON_WAY_TYPE) {
      const eta = Number(etaMinutes);
      const hasEta = etaMinutes !== null && etaMinutes !== undefined && Number.isFinite(eta) && eta > 0;
      return {
        title: "EMERGENCY: Responder on the way",
        body: hasEta
          ? `A responder is on the way to ${trackingCode}. Estimated arrival: about ${Math.trunc(eta)} minutes. This is an estimate, not a guaranteed arrival time.`
          : `A responder is on the way to ${trackingCode}. Estimated arrival time is not available right now.`,
      };
    }
    if (type === "report_comment") {
      const line = String(excerpt || "").trim();
      return {
        title: `New official comment on report ${trackingCode}`,
        body: line
          ? `Official comment: ${line}`
          : "An official comment was added to your report.",
      };
    }
    if (type === "report_comment_supporter") {
      const line = String(excerpt || "").trim();
      return {
        title: `New official comment on report ${trackingCode}`,
        body: line
          ? `A report you supported got an official comment: ${line}`
          : "A report you supported got a new official comment.",
      };
    }
    const line = String(excerpt || "").trim();
    if (type === "report_status" && status === "disputed" && line) {
      return {
        title: `Report ${trackingCode} update`,
        body: `Ward response: ${line}`,
      };
    }
    if (type === "report_status_supporter") {
      return {
        title: `Report ${trackingCode} update`,
        body:
          status === "disputed" && line
            ? `A report you supported got a ward response: ${line}`
            : `A report you supported is now ${statusLabelFor(status)}.`,
      };
    }
    if (type === "report_status_watcher") {
      return {
        title: `Report ${trackingCode} update`,
        body:
          status === "disputed" && line
            ? `A report you follow got a ward response: ${line}`
            : `A report you follow is now ${statusLabelFor(status)}.`,
      };
    }
    return {
      title: `Report ${trackingCode} update`,
      body: `Your report is now ${statusLabelFor(status)}.`,
    };
  }

  /// Sends one message. A 404 means the token is dead and must be dropped; any
  /// other failure is worth retrying. Only the status code leaves this call.
  ///
  /// `forceRefresh` asks for a new OAuth token after a 401/403, used once.
  async function sendPush(
    env,
    ctx,
    {
      type = "report_status",
      token,
      reportId,
      status,
      phase,
      trackingCode,
      excerpt,
      commentId,
      notificationId,
      title,
      body,
      category,
      severity,
      latitude,
      longitude,
      etaMinutes,
    },
    { forceRefresh = false } = {},
  ) {
    const access = forceRefresh
      ? await messagingAccessToken(env, true)
      : await messagingAccessToken(env);
    if (!access) return { ok: false, retry: true, code: "no-access-token" };

    const knownTypes = new Set([
      "report_status",
      "report_comment",
      "report_status_supporter",
      "report_comment_supporter",
      "report_status_watcher",
      EMERGENCY_TYPE,
      EMERGENCY_ON_WAY_TYPE,
    ]);
    const kind = knownTypes.has(type) ? type : "report_status";
    const emergency = kind === EMERGENCY_TYPE;
    const copy = emergency
      ? emergencyNotificationCopy({ title, body })
      : notificationCopy({ type: kind, trackingCode, status, excerpt, etaMinutes });
    // Only the fields the app needs leave the worker. A comment push carries
    // no comment text beyond the short excerpt that is already in the body,
    // and no push carries a UID, a name or any other supporter's data.
    const data = { type: kind, reportId, trackingCode };
    if (notificationId) data.notificationId = String(notificationId);
    if (emergency) {
      data.emergency = "1";
      data.title = copy.title;
      data.body = copy.body;
      if (category) data.category = String(category);
      if (severity) data.severity = String(severity);
      if (latitude) data.latitude = String(latitude);
      if (longitude) data.longitude = String(longitude);
    } else if (
      kind === "report_comment" ||
      kind === "report_comment_supporter"
    ) {
      if (commentId) data.commentId = commentId;
    } else {
      data.status = status;
      data.phase = phase;
    }
    // Emergency alerts are data-only so the app builds the local notification
    // with full-screen intent on the dedicated emergency_alerts channel. A
    // notification block cannot carry a full-screen intent.
    const fcmMessage = emergency
      ? {
          token,
          data,
          android: { priority: "high" },
        }
      : {
          token,
          notification: { title: copy.title, body: copy.body },
          data,
          android: {
            priority: "high",
            notification: { channel_id: NOTIFICATION_CHANNEL },
          },
        };
    const response = await fetchImpl(
      `${FCM_BASE}/projects/${ctx.project}/messages:send`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${access}`,
        },
        body: JSON.stringify({ message: fcmMessage }),
      },
    ).catch(() => null);
    if (!response) return { ok: false, retry: true, code: "network" };
    if (response.ok) return { ok: true };

    const detail = await response.json().catch(() => null);
    const errorStatus = String(detail?.error?.status || "");
    const message = String(detail?.error?.message || "");
    const invalid =
      response.status === 404 ||
      errorStatus === "UNREGISTERED" ||
      errorStatus === "NOT_FOUND" ||
      (errorStatus === "INVALID_ARGUMENT" && /token/i.test(message));
    return {
      ok: false,
      invalid,
      retry: !invalid,
      authInvalid: response.status === 401 || response.status === 403,
      code: `status-${response.status}`,
    };
  }

  /// Delivers one outbox job, tracking each device separately.
  ///
  /// A short lease stops two runs from sending the same job at once. The lease
  /// is claimed with the document's updateTime, so a second claimer fails.
  ///
  /// Delivery is at-least-once, never exactly once. FCM has no idempotency key,
  /// so if the worker dies after FCM accepts a message but before the final
  /// write lands, that one device can receive the alert twice. The trade-off is
  /// deliberate: a rare duplicate is better than a lost alert.
  async function deliverJob(env, ctx, job) {
    const at = now();
    const devices = job.data.devices || {};
    const entries = Object.entries(devices).map(([key, value]) => ({
      key,
      token: String(value?.token || ""),
      state: String(value?.state || "pending"),
      attempts: Number(value?.attempts || 0),
      lastCode: value?.lastCode || null,
    }));

    const pending = entries.filter((entry) => entry.state === "pending");
    if (pending.length === 0) {
      // Every device is settled but the job never closed, most likely because a
      // run died between the send and the final write. Close it, so the sweep
      // stops picking it forever without sending anything again.
      // A terminal job keeps neither timestamp: listing a field in the mask
      // without a value deletes it (Firestore Write.updateMask).
      await writeCommit(ctx, [
        {
          update: {
            name: job.name,
            fields: { state: stringValue("done") },
          },
          updateMask: { fieldPaths: ["state", "nextAttemptAt", "leaseUntil"] },
        },
      ]);
      return { skipped: true, settled: true };
    }

    // Pending and sending jobs hold exactly one timestamp each, so neither
    // range query can be filled by jobs of the other state. Leaving
    // `nextAttemptAt` out of the fields while it is in the mask deletes it.
    const lease = await writeCommit(ctx, [
      {
        update: {
          name: job.name,
          fields: {
            state: stringValue("sending"),
            leaseUntil: timeValue(at + LEASE_MS),
          },
        },
        updateMask: { fieldPaths: ["state", "leaseUntil", "nextAttemptAt"] },
        currentDocument: { updateTime: job.updateTime },
      },
    ]);
    if (!lease.ok) return { skipped: true };

    let notified = 0;
    let failed = 0;
    const deletions = [];

    for (const entry of pending.slice(0, MAX_DEVICES_PER_RUN)) {
      const payload = {
        type: String(job.data.type || "report_status"),
        token: entry.token,
        reportId: job.data.reportId,
        status: job.data.status,
        phase: job.data.phase,
        trackingCode: job.data.trackingCode,
        excerpt: job.data.excerpt,
        commentId: job.data.commentId,
        notificationId: job.data.notificationId,
        title: job.data.title,
        body: job.data.body,
        category: job.data.category,
        severity: job.data.severity,
        latitude: job.data.latitude,
        longitude: job.data.longitude,
        etaMinutes: job.data.etaMinutes,
      };
      let result = await sendPush(env, ctx, payload);
      // A rejected OAuth token gets one fresh attempt, never a loop.
      if (result.authInvalid) {
        result = await sendPush(env, ctx, payload, { forceRefresh: true });
      }

      if (result.ok) {
        entry.state = "sent";
        notified += 1;
        continue;
      }

      entry.attempts += 1;
      entry.lastCode = result.code;
      if (result.invalid) {
        entry.state = "invalid";
        deletions.push(entry.token);
      } else if (entry.attempts >= MAX_DEVICE_ATTEMPTS) {
        entry.state = "invalid";
      } else {
        entry.state = "pending";
        failed += 1;
      }
    }

    const age = at - toMillis(job.data.createdAt, at);
    const stillPending = entries.some((entry) => entry.state === "pending");
    const expired = age > MAX_JOB_AGE_MS;
    const attempts = Number(job.data.attempts || 0) + 1;
    const state_ = stillPending && !expired ? "pending" : expired ? "failed" : "done";

    const fields = {
      state: stringValue(state_),
      attempts: intValue(attempts),
      devices: devicesMapValue(entries),
    };
    if (state_ === "pending") {
      fields.nextAttemptAt = timeValue(at + retryDelayMillis(attempts));
    }

    const updates = [
      {
        update: { name: job.name, fields },
        updateMask: {
          // `leaseUntil` is never sent, so this deletes it. `nextAttemptAt` is
          // deleted for terminal jobs for the same reason.
          fieldPaths: [
            "state",
            "attempts",
            "nextAttemptAt",
            "leaseUntil",
            "devices",
          ],
        },
      },
    ];

    const deviceRoot = String(job.data.deviceRoot || "users");
    for (const token of deletions) {
      // The token IS the document id. It may hold `:`, which is legal in an id
      // and must not be URL-encoded, or the delete aims at a different name.
      updates.push({
        delete: documentName(
          ctx.project,
          `${deviceRoot}/${job.data.ownerUid}/${DEVICES_COLLECTION}/${token}`,
        ),
      });
    }

    await writeCommit(ctx, updates);
    if (stillPending && expired) {
      logger.error?.("Push job gave up after 24h", {
        type: String(job.data.type || "report_status"),
        reportId: job.data.reportId,
      });
    }
    return { notified, failed };
  }

  /// Queries one collection with a single equality filter. Returns null on a
  /// failed read so a dispatch never treats an error as "no responders".
  async function queryDocumentsByField(
    ctx,
    collectionId,
    fieldPath,
    value,
    limit = 20,
  ) {
    const response = await fetchImpl(
      `${FIRESTORE_BASE}/projects/${ctx.project}/databases/(default)/documents:runQuery`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${ctx.token}`,
        },
        body: JSON.stringify({
          structuredQuery: {
            from: [{ collectionId }],
            where: {
              fieldFilter: {
                field: { fieldPath },
                op: "EQUAL",
                value,
              },
            },
            limit,
          },
        }),
      },
    ).catch(() => null);
    if (!response || !response.ok) return null;
    const rows = await response.json().catch(() => null);
    if (!Array.isArray(rows)) return null;
    return rows
      .filter((row) => row?.document?.name)
      .map((row) => ({
        id: String(row.document.name).split("/").pop() || "",
        updateTime: row.document.updateTime,
        data: fieldsToObject(row.document.fields),
      }));
  }

  /// Reads one responder's device tokens. Returns null on a failed read so a
  /// dispatch never treats a Firestore error as "no devices" and stays silent.
  async function authUidsForOfficer(ctx, data) {
    const result = [];
    const email = String(data?.email || "").trim().toLowerCase();
    let phone = String(data?.phoneNumber || data?.phone || "").trim();
    // Normalise Nepali numbers to E.164 so Identity Toolkit can look them up.
    const digits = phone.replace(/[^\d]/g, "");
    if (phone && !phone.startsWith("+")) {
      if (digits.length === 10 && digits.startsWith("9")) {
        phone = "+977" + digits;
      } else if (digits.length === 13 && digits.startsWith("977")) {
        phone = "+" + digits;
      }
    }
    const lookups = [];
    if (email) lookups.push({ email: [email] });
    if (phone) lookups.push({ phoneNumber: [phone] });
    for (const body of lookups) {
      try {
        const response = await fetchImpl(
          `${AUTH_BASE}/projects/${ctx.project}/accounts:lookup`,
          {
            method: "POST",
            headers: {
              Authorization: `Bearer ${ctx.token}`,
              "Content-Type": "application/json",
            },
            body: JSON.stringify(body),
          },
        );
        if (!response || !response.ok) continue;
        const payload = await response.json().catch(() => null);
        const users = Array.isArray(payload?.users) ? payload.users : [];
        for (const user of users) {
          const localId = String(user?.localId || "").trim();
          if (localId) result.push(localId);
        }
      } catch (_) {
        // Best effort: fall back to the stored ids.
      }
    }
    return result;
  }

  async function responderTokensFor(ctx, uid) {
    if (!uid) return [];
    const candidates = responderCandidateUids.get(uid) || [uid];
    const tokens = [];
    const seen = new Set();
    let sawError = false;
    let sawDevices = false;
    for (const candidate of candidates) {
      if (!candidate) continue;
      const rows = await listDocuments(
        ctx,
        `${RESPONDER_DEVICES_ROOT}/${candidate}/${DEVICES_COLLECTION}`,
      );
      if (rows === null) {
        sawError = true;
        continue;
      }
      for (const row of rows) {
        const token = String(row.data?.token || row.id || "").trim();
        if (!token || seen.has(token)) continue;
        seen.add(token);
        tokens.push(token);
        sawDevices = true;
      }
    }
    if (sawError && tokens.length === 0 && !sawDevices) return null;
    return tokens;
  }

  /// Active ward officers of the report's ward plus its assigned active field
  /// worker. Workers are not ward-bound, so only the assigned worker is added.
  /// When [workerOnly] is true, only the assigned field worker is selected, so
  /// an assignment does not re-alert ward officers who were alerted at
  /// submission.
  // US-38: a responder may be registered under a different Firebase UID than
  // the stored ward_officer/field_worker document id (for example when the
  // officer signs in with phone OTP). Keep every candidate uid so the device
  // store can be resolved instead of silently matching zero recipients.
  const responderCandidateUids = new Map();
  async function emergencyResponderUids(ctx, report, workerOnly = false) {
    const uids = new Set();
    const ward = Number(report.ward);
    const reportMunicipality = municipalityKey(report.municipality);
    if (!workerOnly && Number.isFinite(ward)) {
      const officers = await queryDocumentsByField(
        ctx,
        "ward_officers",
        "assignedWard",
        { integerValue: String(Math.trunc(ward)) },
      );
      if (officers === null) return null;
      for (const row of officers) {
        const data = row.data || {};
        const active = data.status === "active" || data.active === true;
        if (!active) continue;
        const role = data.role;
        if (role && role !== OFFICER_ROLE) continue;
        const officerMunicipality = municipalityKey(data.municipality);
        if (
          officerMunicipality &&
          reportMunicipality &&
          officerMunicipality !== reportMunicipality
        ) {
          continue;
        }
        const primaryUid = String(data.uid || row.id || "").trim();
        if (primaryUid) {
          uids.add(primaryUid);
          const authUids = await authUidsForOfficer(ctx, data);
          const candidates = [
            ...new Set([
              String(data.uid || "").trim(),
              String(row.id || "").trim(),
              ...authUids,
            ]),
          ].filter(Boolean);
          responderCandidateUids.set(primaryUid, candidates.length ? candidates : [primaryUid]);
        }
      }
    }

    const workerId = String(report.assignedWorkerId || "").trim();
    if (workerId) {
      const workers = await queryDocumentsByField(
        ctx,
        "field_workers",
        "workerIdLower",
        { stringValue: workerId.toLowerCase() },
        1,
      );
      if (workers === null) return null;
      for (const row of workers) {
        const data = row.data || {};
        const active =
          typeof data.active === "boolean"
            ? data.active
            : data.status === "active";
        if (!active) continue;
        if (String(data.workerId || "").trim() !== workerId) continue;
        const primaryUid = String(data.uid || row.id || "").trim();
        if (primaryUid) {
          uids.add(primaryUid);
          const authUids = await authUidsForOfficer(ctx, data);
          const candidates = [
            ...new Set([
              String(data.uid || "").trim(),
              String(row.id || "").trim(),
              ...authUids,
            ]),
          ].filter(Boolean);
          responderCandidateUids.set(primaryUid, candidates.length ? candidates : [primaryUid]);
        }
      }
    }

    return [...uids].slice(0, EMERGENCY_MAX_RECIPIENTS);
  }

  /// Shared responder-dispatch core (US-38). Computes the responder set for
  /// one emergency report, creates an idempotent outbox job per responder,
  /// and delivers through FCM. Safe to call more than once: an existing job
  /// for a responder is skipped, so repeated calls never duplicate a push.
  ///
  /// Returns { ok, duplicate, dispatched, recipients, notified, failed } or
  /// { ok: false, error } on a hard failure.
  async function dispatchEmergencyResponders(env, ctx, reportId, report, options = {}) {
    const workerOnly = Boolean(options?.workerOnly);
    const responderUids = await emergencyResponderUids(ctx, report, workerOnly);
    if (responderUids === null) {
      return { ok: false, error: "Could not load responders." };
    }

    const trackingCode = trackingCodeFor(reportId);
    const at = now();
    const severity = String(report.severity || report.priority || "critical");
    const category = String(report.subcategory || report.category || "");
    const title = `EMERGENCY: ${emergencyCategoryLabel(category)}`;
    const wardLabel = report.ward ? `Ward ${report.ward}` : "Your area";
    const bodyText = `${wardLabel} • Severity: ${severity}. Tap to respond.`;
    const latitude = report.latitude ?? "";
    const longitude = report.longitude ?? "";

    const writes = [];
    const jobs = [];
    let existingJobs = 0;
    for (const uid of responderUids) {
      const tokens = await responderTokensFor(ctx, uid);
      if (tokens === null) {
        logger.error?.("Emergency responder device read failed", { reportId });
        return { ok: false, error: "Could not load responder devices." };
      }
      if (tokens.length === 0) {
        logger.error?.("Emergency responder has no registered devices", {
          reportId,
        });
        continue;
      }
      const jobId = `emergency_${reportId}_${await deviceKey(uid)}`;
      const existing = await readDocument(
        ctx,
        `${OUTBOX_COLLECTION}/${jobId}`,
      );
      if (existing.state === "found") {
        existingJobs += 1;
        continue;
      }

      const devices = [];
      for (const token of tokens) {
        devices.push({
          key: await deviceKey(token),
          token,
          state: "pending",
          attempts: 0,
        });
      }
      const fields = {
        type: stringValue(EMERGENCY_TYPE),
        reportId: stringValue(reportId),
        trackingCode: stringValue(trackingCode),
        ownerUid: stringValue(uid),
        deviceRoot: stringValue(RESPONDER_DEVICES_ROOT),
        title: stringValue(title),
        body: stringValue(bodyText),
        category: stringValue(category),
        severity: stringValue(severity),
        latitude: stringValue(String(latitude)),
        longitude: stringValue(String(longitude)),
        state: stringValue("pending"),
        attempts: intValue(0),
        createdAt: timeValue(at),
        nextAttemptAt: timeValue(at),
        devices: devicesMapValue(devices),
      };
      const writeIndex = writes.length;
      writes.push({
        update: {
          name: documentName(ctx.project, `${OUTBOX_COLLECTION}/${jobId}`),
          fields,
        },
        currentDocument: { exists: false },
      });
      jobs.push({
        writeIndex,
        name: documentName(ctx.project, `${OUTBOX_COLLECTION}/${jobId}`),
        data: {
          type: EMERGENCY_TYPE,
          reportId,
          trackingCode,
          ownerUid: uid,
          deviceRoot: RESPONDER_DEVICES_ROOT,
          title,
          body: bodyText,
          category,
          severity,
          latitude: String(latitude),
          longitude: String(longitude),
          state: "pending",
          attempts: 0,
          createdAt: at,
          devices: Object.fromEntries(
            devices.map((entry) => [
              entry.key,
              { token: entry.token, state: "pending", attempts: 0 },
            ]),
          ),
        },
      });
    }

    if (jobs.length === 0) {
      if (existingJobs === 0) {
        logger.error?.("Emergency dispatch found no responder devices", {
          reportId,
          recipients: responderUids.length,
        });
      }
      return {
        ok: true,
        duplicate: existingJobs > 0,
        dispatched: 0,
        recipients: responderUids.length,
        notified: 0,
        failed: 0,
      };
    }

    const committed = await writeCommit(ctx, writes);
    if (!committed.ok) {
      if (committed.conflict) {
        return {
          ok: true,
          duplicate: true,
          dispatched: 0,
          recipients: responderUids.length,
          notified: 0,
          failed: 0,
        };
      }
      logger.error?.("Emergency dispatch commit failed", { reportId });
      return { ok: false, error: "Could not dispatch responders." };
    }

    let notified = 0;
    let failed = 0;
    for (const job of jobs) {
      const updateTime =
        committed.results?.[job.writeIndex]?.updateTime || committed.commitTime;
      const sent = await deliverJob(env, ctx, {
        ...job,
        updateTime,
      }).catch((error) => {
        logger.error?.("Emergency push failed", {
          code: String(error?.message || error),
        });
        return { skipped: true };
      });
      if (!sent.skipped) {
        notified += sent.notified || 0;
        failed += sent.failed || 0;
      }
    }

    return {
      ok: true,
      duplicate: false,
      dispatched: jobs.length,
      recipients: responderUids.length,
      notified,
      failed,
    };
  }


      async function dispatchEmergency(request, env) {
    const ctx = await contextFor(env);
    if (!ctx) {
      return json(
        { error: "Emergency dispatch is not available right now." },
        500,
      );
    }

    const caller = await callerFor(request, ctx);
    if (caller.response) return caller.response;

    const body = await parseJson(request);
    if (!body || typeof body !== "object" || Array.isArray(body)) {
      return json({ error: "The request could not be read." }, 400);
    }

    const reportId = String(body.reportId || "").trim();
    if (!REPORT_ID.test(reportId)) {
      return json({ error: "A valid report id is required." }, 400);
    }

    const loaded = await readDocument(ctx, "reports/" + reportId);
    if (loaded.state === "missing") {
      return json({ error: "This report is no longer available." }, 404);
    }
    if (loaded.state !== "found") {
      return json({ error: "Could not load this report. Try again." }, 502);
    }
    const report = loaded.data;
    if (report.isEmergency !== true) {
      return json({ error: "This report is not an emergency." }, 400);
    }

    const ownerUid = await ownerOf(report, reportId, env);
    let authorized =
      Boolean(ownerUid) && caller.uid === ownerUid;
    // US-35/US-38: an anonymous report stores a keyed identity tag. Verify
    // ownership from that tag as well, so a citizen can still dispatch even
    // if the sealed identity cannot be decrypted (for example after a queued
    // offline submission or a changed binding). The tag is only reproducible
    // with the server secret and the caller's verified UID.
    if (!authorized && report.isAnonymous === true) {
      const storedTag = String(report.identityTag || "").trim();
      if (storedTag) {
        const callerTag = await identityTagForUid(
          identitySecret(env),
          caller.uid,
        );
        authorized = Boolean(callerTag) && callerTag === storedTag;
      }
    }
    if (!authorized) {
      authorized = await isSuperAdmin(ctx, caller.email);
    }
    if (!authorized) {
      const staff = await readDocument(ctx, "ward_officers/" + caller.uid);
      if (staff.state === "found") {
        authorized = !officerForWard(staff.data, report);
      } else {
        const worker = await readDocument(ctx, "field_workers/" + caller.uid);
        authorized =
          worker.state === "found" &&
          !workerForReport(worker.data, report, "in_progress");
      }
    }
    if (!authorized) {
      return json(
        { error: "You cannot dispatch responders for this report." },
        403,
      );
    }

    const result = await dispatchEmergencyResponders(env, ctx, reportId, report);
    if (!result.ok) {
      return json({ error: result.error || "Could not dispatch responders. Try again." }, 502);
    }
    // A dispatch that reached no responder device is not a success: the
    // caller must keep it queued and retry later instead of treating the
    // missing delivery as completed.
    if (!result.duplicate && (result.notified || 0) === 0) {
      return json(
        {
          error: "No responder device received the alert. Try again.",
          reportId,
          duplicate: result.duplicate,
          dispatched: result.dispatched,
          recipients: result.recipients,
          notified: result.notified,
          failed: result.failed,
        },
        502,
      );
    }
    return json({
      ok: true,
      reportId,
      duplicate: result.duplicate,
      dispatched: result.dispatched,
      recipients: result.recipients,
      notified: result.notified,
      failed: result.failed,
    });
  }

  /// US-38 Stage 3: the assigned field worker or an authorized ward officer
  /// marks themselves "On My Way" to an emergency report.
  ///
  /// The caller's uid and role come from the verified ID token and the stored
  /// staff/worker records, never from the request body. The handler records one
  /// audit entry per (report, responder), calculates an approximate ETA from
  /// the responder's GPS fix when it is available, updates the report, and
  /// notifies the citizen. Repeated requests return the saved result and send
  /// nothing again.
  async function onMyWay(request, env) {
    const ctx = await contextFor(env);
    if (!ctx) {
      return json(
        { error: "Emergency response is not available right now." },
        500,
      );
    }

    const caller = await callerFor(request, ctx);
    if (caller.response) return caller.response;

    const body = await parseJson(request);
    if (!body || typeof body !== "object" || Array.isArray(body)) {
      return json({ error: "The request could not be read." }, 400);
    }

    const reportId = String(body.reportId || "").trim();
    if (!REPORT_ID.test(reportId)) {
      return json({ error: "A valid report id is required." }, 400);
    }

    const loaded = await readDocument(ctx, `reports/${reportId}`);
    if (loaded.state === "missing") {
      return json({ error: "This report is no longer available." }, 404);
    }
    if (loaded.state !== "found") {
      return json({ error: "Could not load this report. Try again." }, 502);
    }
    const report = loaded.data;
    if (report.isEmergency !== true) {
      return json({ error: "This report is not an emergency." }, 400);
    }

    const status = String(report.status || "").trim().toLowerCase();
    if (status === "cancelled") {
      return json(
        { error: "This report was withdrawn and cannot change.", code: "cancelled" },
        409,
      );
    }
    if (status === "resolved") {
      return json(
        { error: "This report is already resolved.", code: "resolved" },
        409,
      );
    }

    // Verify the responder role from the stored records. Only an active ward
    // officer of the report's ward, or the assigned active field worker,
    // passes.
    let responderRole = null;
    let responderName = "";
    const staff = await readDocument(ctx, `ward_officers/${caller.uid}`);
    if (staff.state === "error") {
      return json({ error: "Could not verify your responder account." }, 502);
    }
    if (staff.state === "found" && !officerForWard(staff.data, report)) {
      responderRole = "ward_officer";
      responderName = String(
        staff.data?.name || staff.data?.fullName || "Ward officer",
      ).trim();
    }
    if (!responderRole) {
      const worker = await readDocument(ctx, `field_workers/${caller.uid}`);
      if (worker.state === "error") {
        return json(
          { error: "Could not verify your responder account." },
          502,
        );
      }
      if (
        worker.state === "found" &&
        !workerForReport(worker.data, report, "in_progress")
      ) {
        responderRole = "field_worker";
        responderName = String(
          worker.data?.name || worker.data?.fullName || "Field worker",
        ).trim();
      }
    }
    if (!responderRole) {
      return json(
        { error: "You cannot respond to this emergency report." },
        403,
      );
    }

    const auditKey = await deviceKey(caller.uid);
    const auditId = `dispatch_${reportId}_${auditKey}`;
    const auditPath = `${EMERGENCY_DISPATCHES_COLLECTION}/${auditId}`;
    const existing = await readDocument(ctx, auditPath);
    if (existing.state === "found") {
      const savedEta = existing.data?.etaMinutes;
      return json({
        ok: true,
        reportId,
        duplicate: true,
        responderRole: String(
          existing.data?.responderRole || responderRole,
        ),
        etaMinutes: typeof savedEta === "number" ? savedEta : null,
      });
    }
    if (existing.state !== "missing") {
      return json({ error: "Could not check your response. Try again." }, 502);
    }

    // Accept a GPS fix only when both coordinates are valid. Missing or bad
    // values simply mean no ETA; the response itself is still recorded.
    let responderLat = null;
    let responderLng = null;
    if (
      body.latitude !== undefined &&
      body.latitude !== null &&
      body.longitude !== undefined &&
      body.longitude !== null
    ) {
      const lat = Number(body.latitude);
      const lng = Number(body.longitude);
      if (
        Number.isFinite(lat) &&
        Number.isFinite(lng) &&
        lat >= -90 &&
        lat <= 90 &&
        lng >= -180 &&
        lng <= 180
      ) {
        responderLat = lat;
        responderLng = lng;
      }
    }
    const etaMinutes =
      responderLat !== null && responderLng !== null
        ? computeEtaMinutes(
            report.latitude,
            report.longitude,
            responderLat,
            responderLng,
          )
        : null;

    const trackingCode = trackingCodeFor(reportId);
    const ownerUid = await ownerOf(report, reportId, env);
    const tokens = await deviceTokensFor(ctx, ownerUid);
    const devices = [];
    for (const token of tokens) {
      devices.push({
        key: await deviceKey(token),
        token,
        state: "pending",
        attempts: 0,
      });
    }

    const at = now();
    const reportFields = {
      onMyWayBy: stringValue(caller.uid),
      onMyWayRole: stringValue(responderRole),
      onMyWayAt: timeValue(at),
      updatedAt: timeValue(at),
    };
    const reportMask = [
      "onMyWayBy",
      "onMyWayRole",
      "onMyWayAt",
      "updatedAt",
    ];
    if (responderName) {
      reportFields.onMyWayResponderName = stringValue(responderName);
      reportMask.push("onMyWayResponderName");
    }
    if (etaMinutes !== null) {
      reportFields.onMyWayEtaMinutes = intValue(etaMinutes);
      reportMask.push("onMyWayEtaMinutes");
    } else {
      // A missing field in the mask deletes any older estimate.
      reportMask.push("onMyWayEtaMinutes");
    }

    const auditFields = {
      reportId: stringValue(reportId),
      trackingCode: stringValue(trackingCode),
      responderUid: stringValue(caller.uid),
      responderRole: stringValue(responderRole),
      respondedAt: timeValue(at),
      createdAt: timeValue(at),
      status: stringValue("on_the_way"),
    };
    if (responderName) {
      auditFields.responderName = stringValue(responderName);
    }
    if (etaMinutes !== null) {
      auditFields.etaMinutes = intValue(etaMinutes);
    }
    if (responderLat !== null && responderLng !== null) {
      auditFields.responderLatitude = { doubleValue: responderLat };
      auditFields.responderLongitude = { doubleValue: responderLng };
    }

    const writes = [
      {
        update: {
          name: documentName(ctx.project, `reports/${reportId}`),
          fields: reportFields,
        },
        updateMask: { fieldPaths: reportMask },
        currentDocument: { updateTime: loaded.document.updateTime },
      },
      {
        update: {
          name: documentName(ctx.project, auditPath),
          fields: auditFields,
        },
        currentDocument: { exists: false },
      },
    ];

    const jobId = `emergency_on_way_${reportId}_${auditKey}`;
    const jobName = documentName(ctx.project, `${OUTBOX_COLLECTION}/${jobId}`);
    let ownerHistoryWrite = null;
    if (ownerUid) {
      const pendingJob = devices.length > 0;
      const jobFields = {
        type: stringValue(EMERGENCY_ON_WAY_TYPE),
        reportId: stringValue(reportId),
        trackingCode: stringValue(trackingCode),
        ownerUid: stringValue(ownerUid),
        state: stringValue(pendingJob ? "pending" : "done"),
        attempts: intValue(0),
        createdAt: timeValue(at),
        devices: devicesMapValue(devices),
      };
      if (etaMinutes !== null) {
        jobFields.etaMinutes = intValue(etaMinutes);
      }
      if (pendingJob) jobFields.nextAttemptAt = timeValue(at);
      writes.push({
        update: { name: jobName, fields: jobFields },
        currentDocument: { exists: false },
      });
      ownerHistoryWrite = historyWriteFor(ctx, ownerUid, jobId, {
        copy: notificationCopy({
          type: EMERGENCY_ON_WAY_TYPE,
          trackingCode,
          etaMinutes,
        }),
        data: {
          type: EMERGENCY_ON_WAY_TYPE,
          reportId,
          trackingCode,
        },
        at,
      });
      writes.push(ownerHistoryWrite);
    }

    const committed = await writeCommit(ctx, writes);
    if (!committed.ok) {
      if (committed.conflict) {
        const raced = await readDocument(ctx, auditPath);
        if (raced.state === "found") {
          const savedEta = raced.data?.etaMinutes;
          return json({
            ok: true,
            reportId,
            duplicate: true,
            responderRole: String(raced.data?.responderRole || responderRole),
            etaMinutes: typeof savedEta === "number" ? savedEta : null,
          });
        }
        return json(
          { error: "This report changed. Refresh and try again.", code: "conflict" },
          409,
        );
      }
      logger.error?.("Emergency on-my-way commit failed", { reportId });
      return json({ error: "Could not save your response. Try again." }, 502);
    }

    let notification = { state: "done", notified: 0, failed: 0 };
    if (ownerUid && devices.length > 0) {
      const jobWriteIndex = writes.findIndex(
        (write) => write.update?.name === jobName,
      );
      const jobUpdateTime =
        committed.results?.[jobWriteIndex]?.updateTime || committed.commitTime;
      const job = {
        name: jobName,
        updateTime: jobUpdateTime,
        data: {
          type: EMERGENCY_ON_WAY_TYPE,
          reportId,
          trackingCode,
          ownerUid,
          etaMinutes: etaMinutes === null ? undefined : etaMinutes,
          state: "pending",
          attempts: 0,
          createdAt: at,
          devices: Object.fromEntries(
            devices.map((entry) => [
              entry.key,
              { token: entry.token, state: "pending", attempts: 0 },
            ]),
          ),
        },
      };
      const sent = await deliverJob(env, ctx, job).catch((error) => {
        logger.error?.("On-my-way push failed", {
          code: String(error?.message || error),
        });
        return { skipped: true };
      });
      notification = sent.skipped
        ? { state: "pending", notified: 0, failed: 0 }
        : {
            state: sent.failed > 0 ? "pending" : "done",
            notified: sent.notified || 0,
            failed: sent.failed || 0,
          };
    }

    return json({
      ok: true,
      reportId,
      duplicate: false,
      responderRole,
      etaMinutes,
      estimated: etaMinutes !== null,
      notification,
    });
  }

  async function updateStatus(request, env) {
    const ctx = await contextFor(env);
    if (!ctx) {
      return json({ error: "Report changes are not available right now." }, 500);
    }

    const caller = await callerFor(request, ctx);
    if (caller.response) return caller.response;
    const callerMunicipality = municipalityAccountFor(caller.email);

    const body = await parseJson(request);
    if (!body) return json({ error: "The change could not be read." }, 400);

    const reportId = String(body.reportId || "").trim();
    if (!REPORT_ID.test(reportId)) {
      return json({ error: "A valid report id is required." }, 400);
    }

    const target = String(body.status || "").trim();
    if (!STATUS_PHASE.has(target)) {
      return json({ error: "Choose a valid report status." }, 400);
    }
    if (callerMunicipality && target !== "resolved") {
      return json(
        { error: "A municipality account can only close an escalated report." },
        403,
      );
    }

    const assignedTeam =
      typeof body.assignedTeam === "string" ? body.assignedTeam.trim() : "";
    const progressNote =
      typeof body.progressNote === "string" ? body.progressNote.trim() : "";
    const officerResponse =
      typeof body.officerResponse === "string" ? body.officerResponse.trim() : "";
    const hasOfficerResponseAction =
      body.officerResponse !== undefined ||
      body.officerResponsePhotos !== undefined;
    let officerResponsePhotos = [];
    if (body.officerResponsePhotos !== undefined) {
      if (!Array.isArray(body.officerResponsePhotos)) {
        return json({ error: "Response photos must be a list." }, 400);
      }
      officerResponsePhotos = body.officerResponsePhotos.map((value) =>
        typeof value === "string" ? value.trim() : "",
      );
    }
    const reinspectionDate =
      typeof body.reinspectionDate === "string"
        ? body.reinspectionDate.trim()
        : "";
    const reinspectionTime =
      typeof body.reinspectionTime === "string"
        ? body.reinspectionTime.trim()
        : "";
    const reinspectionNote =
      typeof body.reinspectionNote === "string"
        ? body.reinspectionNote.trim()
        : "";
    const hasReinspectionAction =
      body.reinspectionDate !== undefined ||
      body.reinspectionTime !== undefined ||
      body.reinspectionNote !== undefined;
    const escalationReason =
      typeof body.escalationReason === "string"
        ? body.escalationReason.trim()
        : "";
    const escalationNote =
      typeof body.escalationNote === "string" ? body.escalationNote.trim() : "";
    const hasEscalationAction =
      body.escalationReason !== undefined || body.escalationNote !== undefined;
    const resolutionNote =
      typeof body.resolutionNote === "string" ? body.resolutionNote.trim() : "";
    let resolutionPhotos = [];
    if (body.resolutionPhotos !== undefined) {
      if (!Array.isArray(body.resolutionPhotos)) {
        return json({ error: "Resolution photos must be a list." }, 400);
      }
      resolutionPhotos = body.resolutionPhotos.map((value) =>
        typeof value === "string" ? value.trim() : "",
      );
    }
    const hasResolutionProof =
      body.resolutionNote !== undefined || body.resolutionPhotos !== undefined;

    if (assignedTeam && target !== "assigned") {
      return json(
        { error: "Assignment details only apply when assigning a report." },
        400,
      );
    }
    if (assignedTeam && !ASSIGNED_TEAM.test(assignedTeam)) {
      return json({ error: "Choose a valid maintenance team." }, 400);
    }
    if (progressNote) {
      if (target !== "assigned" && target !== "in_progress") {
        return json(
          {
            error:
              "A progress note can be added with an assignment or a start of work.",
          },
          400,
        );
      }
      if (
        progressNote.length < PROGRESS_NOTE_MIN ||
        progressNote.length > PROGRESS_NOTE_MAX
      ) {
        return json(
          {
            error: `A progress note must be ${PROGRESS_NOTE_MIN}-${PROGRESS_NOTE_MAX} characters.`,
          },
          400,
        );
      }
    }

    if (hasOfficerResponseAction) {
      if (target !== "disputed") {
        return json(
          { error: "A dispute response only applies to a disputed report." },
          400,
        );
      }
      if (
        officerResponse.length < 5 ||
        officerResponse.length > DISPUTE_RESPONSE_MAX
      ) {
        return json(
          {
            error: `Write a response between 5 and ${DISPUTE_RESPONSE_MAX} characters.`,
          },
          400,
        );
      }
      if (
        officerResponsePhotos.length < 1 ||
        officerResponsePhotos.length > 5 ||
        officerResponsePhotos.some((value) => !/^https:\/\//i.test(value))
      ) {
        return json(
          {
            error:
              "Attach 1-5 photo links with an https address to answer a dispute.",
          },
          400,
        );
      }
    }

    if (hasReinspectionAction) {
      if (target !== "reinspection_scheduled") {
        return json(
          {
            error:
              "Re-inspection details only apply when scheduling a re-inspection.",
          },
          400,
        );
      }
      if (!ISO_DATE.test(reinspectionDate) ||
        !Number.isFinite(Date.parse(`${reinspectionDate}T00:00:00Z`))) {
        return json({ error: "Choose a valid re-inspection date." }, 400);
      }
      if (!TIME_24H.test(reinspectionTime)) {
        return json({ error: "Choose a valid re-inspection time." }, 400);
      }
      if (
        reinspectionNote.length < 5 ||
        reinspectionNote.length > REINSPECTION_NOTE_MAX
      ) {
        return json(
          {
            error: `A re-inspection note must be 5-${REINSPECTION_NOTE_MAX} characters.`,
          },
          400,
        );
      }
    } else if (target === "reinspection_scheduled") {
      return json(
        { error: "Re-inspection date, time and note are required." },
        400,
      );
    }

    if (hasEscalationAction) {
      if (target !== "escalated") {
        return json(
          { error: "Escalation details only apply when escalating a report." },
          400,
        );
      }
      if (
        escalationReason.length < 3 ||
        escalationReason.length > ESCALATION_REASON_MAX
      ) {
        return json(
          {
            error: `Choose an escalation reason up to ${ESCALATION_REASON_MAX} characters.`,
          },
          400,
        );
      }
      if (
        escalationNote.length < 5 ||
        escalationNote.length > ESCALATION_NOTE_MAX
      ) {
        return json(
          {
            error: `An escalation note must be 5-${ESCALATION_NOTE_MAX} characters.`,
          },
          400,
        );
      }
    } else if (target === "escalated") {
      return json(
        { error: "An escalation reason and note are required." },
        400,
      );
    }

    if (target === "resolved") {
      if (
        resolutionNote.length < RESOLUTION_NOTE_MIN ||
        resolutionNote.length > RESOLUTION_NOTE_MAX
      ) {
        return json(
          {
            error: `Add a resolution note between ${RESOLUTION_NOTE_MIN} and ${RESOLUTION_NOTE_MAX} characters.`,
          },
          400,
        );
      }
      if (
        !callerMunicipality &&
        (resolutionPhotos.length < 1 ||
          resolutionPhotos.length > MAX_RESOLUTION_PHOTOS ||
          resolutionPhotos.some((value) => !/^https:\/\//i.test(value)))
      ) {
        return json(
          {
            error:
              "Attach 1-5 resolution photos with an https address to resolve a report.",
          },
          400,
        );
      }
    } else if (hasResolutionProof) {
      return json(
        { error: "Resolution proof only applies when resolving a report." },
        400,
      );
    }

    const loaded = await readDocument(ctx, `reports/${reportId}`);
    if (loaded.state === "missing") {
      return json({ error: "This report is no longer available." }, 404);
    }
    if (loaded.state !== "found") {
      return json({ error: "Could not load this report. Try again." }, 502);
    }
    const report = loaded.data;
    const current = String(report.status || "reported")
      .trim()
      .toLowerCase();

    const admin = await isSuperAdmin(ctx, caller.email);
    if (callerMunicipality) {
      const reportMunicipality = municipalityKey(report.municipality) || "KMC";
      if (reportMunicipality !== callerMunicipality) {
        return json({ error: "This report belongs to another municipality." }, 403);
      }
      if (current !== "escalated") {
        return json(
          {
            error: "Only an escalated report can be closed by the municipality.",
            code: "invalid_transition",
          },
          409,
        );
      }
    } else if (!admin) {
      const staff = await readDocument(ctx, `ward_officers/${caller.uid}`);
      if (staff.state !== "found") {
        return json({ error: "Your staff record was not found." }, 403);
      }
      const refused = officerForWard(staff.data, report);
      if (refused) return json({ error: refused }, 403);
    }

    const trackingCode = trackingCodeFor(reportId);

    if (current === "cancelled") {
      logStatusEmailDiagnostic(current, target, { reason: "cancelled" });
      return json(
        { error: "This report was withdrawn and cannot change.", code: "cancelled" },
        409,
      );
    }

    // A dispute response keeps the report in `disputed`; the action fields
    // still need to be written even though current === target.
    if (current === target && !hasOfficerResponseAction) {
      logStatusEmailDiagnostic(current, target, { reason: "unchanged" });
      return json({
        report: { id: reportId, status: current, trackingCode },
        notification: { state: "unchanged", notified: 0, failed: 0 },
        email: { state: "unchanged", sent: false },
      });
    }

    if (!(STATUS_FLOW.get(current) || []).includes(target)) {
      logStatusEmailDiagnostic(current, target, { reason: "invalid-transition" });
      return json(
        {
          error: "This report cannot move to that status from here.",
          code: "invalid_transition",
        },
        409,
      );
    }

    const phase = STATUS_PHASE.get(target);
    const ownerUid = await ownerOf(report, reportId, env);
    const supporters = supporterUids(report, ownerUid);
    const watcherRows = await listDocuments(
      ctx,
      `reports/${reportId}/watchers`,
    );
    const watchers = watcherRecipientUids(watcherRows, ownerUid, supporters);
    const tokens = await deviceTokensFor(ctx, ownerUid);

    const devices = [];
    for (const token of tokens) {
      devices.push({
        key: await deviceKey(token),
        token,
        state: "pending",
        attempts: 0,
      });
    }

    // The baseline "Submitted" step has no writer yet; add it once, but never
    // replace a milestone that an earlier release already stored.
    const timeline = await listDocuments(ctx, `reports/${reportId}/timeline`);
    const timelineRows = Array.isArray(timeline) ? timeline : [];
    const hasSubmitted = timelineRows.some(
      (row) => String(row.data?.phase || "") === "submitted",
    );
    // After the citizen re-opens a report, the ward's next steps belong to a
    // second timeline cycle. They use their own milestone documents so the
    // first resolution and the re-opened resolution stay as separate nodes.
    const reopenCount = Number(report.reopenCount || 0);
    const inReopenCycle = reopenCount > 0;
    const milestoneCycle = inReopenCycle ? 2 : 1;
    const milestoneId = inReopenCycle ? `${phase}_reopened` : phase;
    const existingMilestone = timelineRows.find((row) => row.id === milestoneId);

    const at = now();
    const stamp = eventStamp(loaded.document.updateTime, at);
    // One id per report state, target status and transition, so `under_review`,
    // `accepted` and `assigned` never collide on the same job or history row.
    const jobId = `report_status_${reportId}_${target}_${stamp}`;
    const jobName = documentName(ctx.project, `${OUTBOX_COLLECTION}/${jobId}`);

    const responseExcerpt =
      target === "disputed" && hasOfficerResponseAction && officerResponse
        ? safeExcerpt(officerResponse)
        : undefined;

    // Supporter fan-out rides on the same outbox. The job id is fixed per
    // event, so the same status event can never queue two fan-outs.
    let ownerHistoryWrite = null;
    if (ownerUid) {
      ownerHistoryWrite = historyWriteFor(ctx, ownerUid, jobId, {
        copy: notificationCopy({
          type: "report_status",
          trackingCode,
          status: target,
          excerpt: responseExcerpt,
        }),
        data: {
          type: "report_status",
          reportId,
          trackingCode,
          status: target,
          phase,
        },
        at,
      });
    }
    let fanoutJob = null;
    let fanoutWrite = null;
    let snapshotWrites = [];
    if (supporters.length > 0) {
      const fanoutId = `${jobId}_fanout`;
      const fanoutName = documentName(
        ctx.project,
        `${OUTBOX_COLLECTION}/${fanoutId}`,
      );
      snapshotWrites = snapshotWritesFor(ctx, jobId, supporters, at);
      const fanoutData = fanoutJobData({
        eventType: "report_status_supporter",
        reportId,
        status: target,
        phase,
        trackingCode,
        excerpt: responseExcerpt,
        ownerUid,
        totalSupporters: supporters.length,
        snapshotChunks: snapshotWrites.length,
        createdAt: at,
      });
      fanoutWrite = {
        update: { name: fanoutName, fields: fanoutJobFields(fanoutData) },
        currentDocument: { exists: false },
      };
      fanoutJob = { name: fanoutName, data: fanoutData };
    }
    // "Notify me" followers get their own fan-out with their own copy.
    let watcherFanoutJob = null;
    let watcherFanoutWrite = null;
    if (watchers.length > 0) {
      const watcherFanoutId = `${jobId}_watchers_fanout`;
      const watcherFanoutName = documentName(
        ctx.project,
        `${OUTBOX_COLLECTION}/${watcherFanoutId}`,
      );
      const watcherSnapshots = snapshotWritesFor(
        ctx,
        `${jobId}_watchers`,
        watchers,
        at,
      );
      snapshotWrites = [...snapshotWrites, ...watcherSnapshots];
      const watcherFanoutData = fanoutJobData({
        eventType: "report_status_watcher",
        reportId,
        status: target,
        phase,
        trackingCode,
        excerpt: responseExcerpt,
        ownerUid,
        totalSupporters: watchers.length,
        snapshotChunks: watcherSnapshots.length,
        createdAt: at,
      });
      watcherFanoutWrite = {
        update: {
          name: watcherFanoutName,
          fields: fanoutJobFields(watcherFanoutData),
        },
        currentDocument: { exists: false },
      };
      watcherFanoutJob = {
        name: watcherFanoutName,
        data: watcherFanoutData,
      };
    }

    // Status fields and their transforms. The update mask only names direct
    // fields; a masked field with no value (empty assignedStaff) is deleted.
    const reportFields = { status: stringValue(target) };
    const reportMask = ["status"];
    const reportTransforms = [
      { fieldPath: "updatedAt", setToServerValue: "REQUEST_TIME" },
    ];
    if (target === "disputed" && hasOfficerResponseAction) {
      reportFields.officerResponse = stringValue(officerResponse);
      reportFields.officerResponsePhotos = {
        arrayValue: {
          values: officerResponsePhotos.map((value) => stringValue(value)),
        },
      };
      reportFields.officerRespondedAt = timeValue(at);
      reportMask.push(
        "officerResponse",
        "officerResponsePhotos",
        "officerRespondedAt",
      );
      reportTransforms.push(
        progressNoteTransform(officerResponse, caller.email, at),
      );
    }
    if (target === "reinspection_scheduled") {
      reportFields.reinspectionDate = stringValue(reinspectionDate);
      reportFields.reinspectionTime = stringValue(reinspectionTime);
      reportFields.reinspectionNote = stringValue(reinspectionNote);
      reportFields.reinspectionScheduledAt = timeValue(at);
      reportMask.push(
        "reinspectionDate",
        "reinspectionTime",
        "reinspectionNote",
        "reinspectionScheduledAt",
      );
      reportTransforms.push(
        progressNoteTransform(
          `Re-inspection scheduled for ${reinspectionDate} at ${reinspectionTime}: ${reinspectionNote}`,
          caller.email,
          at,
        ),
      );
    }
    if (target === "escalated") {
      reportFields.escalationReason = stringValue(escalationReason);
      reportFields.escalationNote = stringValue(escalationNote);
      reportFields.escalatedAt = timeValue(at);
      reportMask.push(
        "escalationReason",
        "escalationNote",
        "escalatedAt",
      );
      reportTransforms.push(
        progressNoteTransform(
          `Escalated: ${escalationReason}. ${escalationNote}`,
          caller.email,
          at,
        ),
      );
    }
    if (target === "resolved") {
      reportFields.resolutionNote = stringValue(resolutionNote);
      reportFields.resolutionPhotos = {
        arrayValue: {
          values: resolutionPhotos.map((value) => stringValue(value)),
        },
      };
      reportFields.resolvedAt = timeValue(at);
      reportMask.push("resolutionNote", "resolutionPhotos", "resolvedAt");
      // Keep the first resolution time so the timeline can still show the
      // first "Resolved" node after the report is re-opened and resolved again.
      if (!inReopenCycle && !report.firstResolvedAt) {
        reportFields.firstResolvedAt = timeValue(at);
        reportMask.push("firstResolvedAt");
      }
    }
    if (target === "assigned") {
      if (assignedTeam) {
        reportFields.assignedTeam = stringValue(assignedTeam);
        reportMask.push("assignedTeam");
      }
      reportTransforms.push({
        fieldPath: "assignedAt",
        setToServerValue: "REQUEST_TIME",
      });
      if (progressNote) {
        reportTransforms.push(
          progressNoteTransform(progressNote, caller.email, at),
        );
      }
    }
    if (target === "in_progress") {
      reportTransforms.push({
        fieldPath: "inProgressAt",
        setToServerValue: "REQUEST_TIME",
      });
      if (progressNote) {
        reportTransforms.push(
          progressNoteTransform(progressNote, caller.email, at),
        );
      }
    }

    const timelineNote =
      target === "disputed" && hasOfficerResponseAction
        ? officerResponse
        : target === "reinspection_scheduled"
          ? `Re-inspection scheduled for ${reinspectionDate} at ${reinspectionTime}: ${reinspectionNote}`
          : target === "escalated"
            ? `Escalated: ${escalationReason}. ${escalationNote}`
            : target === "resolved"
              ? resolutionNote
              : STATUS_NOTE.get(target) || PHASE_NOTE.get(phase) || "";

    const milestoneWrite = {
      update: {
        name: documentName(
          ctx.project,
          `reports/${reportId}/timeline/${encodeURIComponent(milestoneId)}`,
        ),
        fields: {
          phase: stringValue(phase),
          occurredAt: timeValue(at),
          officerDesignation: stringValue("Ward Officer"),
          note: stringValue(timelineNote),
          cycle: intValue(milestoneCycle),
        },
      },
      updateMask: {
        fieldPaths: [
          "phase",
          "occurredAt",
          "officerDesignation",
          "note",
          "cycle",
        ],
      },
      // A repeated phase in the same cycle (under_review -> assigned) updates
      // the one milestone document instead of failing the whole commit.
      ...(existingMilestone
        ? existingMilestone.updateTime
          ? { currentDocument: { updateTime: existingMilestone.updateTime } }
          : {}
        : { currentDocument: { exists: false } }),
    };

    const writes = [
      {
        update: {
          name: documentName(ctx.project, `reports/${reportId}`),
          fields: reportFields,
        },
        updateMask: { fieldPaths: reportMask },
        updateTransforms: reportTransforms,
        currentDocument: { updateTime: loaded.document.updateTime },
      },
      milestoneWrite,
    ];

    if (!hasSubmitted) {
      const createdAt = Date.parse(String(report.createdAt || ""));
      writes.push({
        update: {
          name: documentName(
            ctx.project,
            `reports/${reportId}/timeline/submitted`,
          ),
          fields: {
            phase: stringValue("submitted"),
            occurredAt: timeValue(
              Number.isFinite(createdAt) ? createdAt : at,
            ),
            officerDesignation: stringValue("Citizen"),
          },
        },
        currentDocument: { exists: false },
      });
    }

    if (target === "escalated") {
      const alertPath = `admin_alerts/${reportId}`;
      const existingAlert = await readDocument(ctx, alertPath);
      const alertFields = {
        reportId: stringValue(reportId),
        status: stringValue("open"),
        ward: intValue(report.ward || 0),
        municipality: stringValue(report.municipality || ""),
        trackingCode: stringValue(trackingCode),
        reason: stringValue(escalationReason),
        note: stringValue(escalationNote),
        escalatedBy: stringValue(caller.uid),
        escalatedByEmail: stringValue(caller.email || ""),
        ownerUid: stringValue(ownerUid),
        createdAt: timeValue(at),
      };
      writes.push({
        update: {
          name: documentName(ctx.project, alertPath),
          fields: alertFields,
        },
        updateMask: { fieldPaths: Object.keys(alertFields) },
        ...(existingAlert.state === "found" && existingAlert.document.updateTime
          ? { currentDocument: { updateTime: existingAlert.document.updateTime } }
          : { currentDocument: { exists: false } }),
      });
    }

    // Department quality assurance: every dispute step lands in one shared
    // log so the admin console can report re-opened cases, officer replies,
    // re-inspections, escalations and how fast the ward answered.
    const qaEvent =
      target === "disputed" && hasOfficerResponseAction
        ? "responded"
        : target === "reinspection_scheduled"
          ? "reinspection_scheduled"
          : target === "escalated"
            ? "escalated"
            : target === "resolved" && Number(report.reopenCount || 0) > 0
              ? "resolved_after_dispute"
              : "";
    if (qaEvent) {
      const qaId = `${reportId}_${qaEvent}_${stamp}`;
      const reopenedAtMs = Date.parse(String(report.reopenedAt || ""));
      const responseHours = Number.isFinite(reopenedAtMs)
        ? Math.max(0, Math.round(((at - reopenedAtMs) / 3600000) * 100) / 100)
        : null;
      const qaFields = {
        reportId: stringValue(reportId),
        event: stringValue(qaEvent),
        department: stringValue(report.desk || report.category || "general"),
        category: stringValue(report.subcategory || report.category || ""),
        ward: intValue(report.ward || 0),
        municipality: stringValue(report.municipality || ""),
        trackingCode: stringValue(trackingCode),
        actorUid: stringValue(caller.uid),
        actorEmail: stringValue(caller.email || ""),
        createdAt: timeValue(at),
      };
      if (Number.isFinite(reopenedAtMs)) {
        qaFields.reopenedAt = timeValue(reopenedAtMs);
        qaFields.responseHours = { doubleValue: responseHours };
        qaFields.answeredWithinWindow = {
          booleanValue: responseHours <= 24,
        };
      }
      writes.push({
        update: {
          name: documentName(
            ctx.project,
            `department_qa/${encodeURIComponent(qaId)}`,
          ),
          fields: qaFields,
        },
        currentDocument: { exists: false },
      });
    }

    const pendingJob = devices.length > 0;
    const jobFields = {
      type: stringValue("report_status"),
      reportId: stringValue(reportId),
      status: stringValue(target),
      phase: stringValue(phase),
      trackingCode: stringValue(trackingCode),
      ownerUid: stringValue(ownerUid),
      state: stringValue(pendingJob ? "pending" : "done"),
      attempts: intValue(0),
      createdAt: timeValue(at),
      devices: devicesMapValue(devices),
    };
    if (responseExcerpt) jobFields.excerpt = stringValue(responseExcerpt);
    // Only a pending job carries a retry time. A done job carries neither
    // timestamp; a sending job later gets only `leaseUntil`.
    if (pendingJob) jobFields.nextAttemptAt = timeValue(at);

    writes.push({
      update: { name: jobName, fields: jobFields },
      currentDocument: { exists: false },
    });
    if (ownerHistoryWrite) writes.push(ownerHistoryWrite);
    writes.push(...snapshotWrites);
    if (fanoutWrite) writes.push(fanoutWrite);
    if (watcherFanoutWrite) writes.push(watcherFanoutWrite);

    const committed = await writeCommit(ctx, writes);
    if (!committed.ok) {
      if (committed.conflict) {
        return json(
          { error: "This report changed. Refresh and try again.", code: "conflict" },
          409,
        );
      }
      logger.error?.("Report status commit failed", { reportId, status: target });
      return json({ error: "Could not save the change. Try again." }, 502);
    }

    // The lease precondition must be the outbox document's own updateTime.
    // Using the report's (write 0) would claim the wrong document.
    const jobWriteIndex = writes.findIndex(
      (write) => write.update?.name === jobName,
    );
    const jobUpdateTime =
      committed.results?.[jobWriteIndex]?.updateTime || committed.commitTime;

    let notification = { state: "done", notified: 0, failed: 0 };
    if (devices.length > 0) {
      const job = {
        name: jobName,
        updateTime: jobUpdateTime,
        data: {
          reportId,
          status: target,
          phase,
          trackingCode,
          ...(responseExcerpt ? { excerpt: responseExcerpt } : {}),
          ownerUid,
          state: "pending",
          attempts: 0,
          createdAt: at,
          devices: Object.fromEntries(
            devices.map((entry) => [
              entry.key,
              { token: entry.token, state: "pending", attempts: 0 },
            ]),
          ),
        },
      };
      const sent = await deliverJob(env, ctx, job).catch((error) => {
        logger.error?.("Immediate push failed", {
          code: String(error?.message || error),
        });
        return { skipped: true };
      });
      notification = sent.skipped
        ? { state: "pending", notified: 0, failed: 0 }
        : {
            state: sent.failed > 0 ? "pending" : "done",
            notified: sent.notified || 0,
            failed: sent.failed || 0,
          };
    }

    // US-28: email updates are independent of push delivery. A failed mail
    // call is logged and reported, but it never blocks the status change.
    let emailResult = { state: "skipped", sent: false };
    const emailDiag = {};
    if (EMAIL_STATUS_TRANSITIONS.has(target) && ownerUid) {
      emailDiag.emailBranch = true;
      const ownerProfile = await readDocument(ctx, `users/${ownerUid}`);
      const ownerData =
        ownerProfile.state === "found" ? ownerProfile.data : null;
      if (!emailEnabledFor(ownerData)) {
        emailResult = { state: "disabled", sent: false };
        emailDiag.reason = "disabled";
      } else {
        const recipient = await ownerEmailAddress(ctx, ownerUid, env);
        if (!isValidEmail(recipient)) {
          emailResult = { state: "no-recipient", sent: false };
          emailDiag.reason = "no-recipient";
        } else {
          emailDiag.recipientFound = true;
          const photoUrl = firstReportPhoto(report);
          const reportForCopy = {
            ...report,
            status: target,
            ...(officerResponse ? { officerResponse } : {}),
            ...(reinspectionDate
              ? { reinspectionDate, reinspectionTime, reinspectionNote }
              : {}),
            ...(escalationReason ? { escalationReason, escalationNote } : {}),
            ...(resolutionNote ? { resolutionNote, resolutionPhotos } : {}),
          };
          const responseText = officialResponseText(
            progressNote,
            reportForCopy,
            target,
          );
          const link = trackingLinkFor(request, reportId);
          const manageUrl = await unsubscribeLink(env, ownerUid, request);
          const content = buildStatusEmail({
            status: target,
            trackingCode,
            photoUrl,
            officialResponse: responseText,
            trackingLink: link,
            unsubscribeUrl: manageUrl,
          });
          try {
            const result = await sendStatusEmail(
              env,
              {
                to: recipient,
                subject: content.subject,
                text: content.text,
                html: content.html,
              },
              emailDiag,
            );
            const mailOk =
              result === true ||
              result?.ok === true ||
              result?.sent === true ||
              result?.success === true;
            emailResult = mailOk
              ? { state: "sent", sent: true }
              : {
                  state: "failed",
                  sent: false,
                  error: result?.error || result?.detail || null,
                };
            if (!mailOk && !emailDiag.reason) {
              emailDiag.reason = result?.skipped
                ? "failed"
                : "endpoint-rejected";
            }
          } catch (error) {
            logger?.error?.("Status email failed", {
              reportId,
              status: target,
              code: String(error?.message || error),
            });
            emailResult = { state: "failed", sent: false };
            if (!emailDiag.reason) emailDiag.reason = "failed";
          }
        }
      }
    }
    logStatusEmailDiagnostic(current, target, {
      ...emailDiag,
      emailState: emailResult.state,
    });

    // Start the first supporter batch now; the cron finishes the rest and
    // delivers the child jobs. A failure here leaves the job for the sweep.
    if (fanoutJob) {
      const fanoutIndex = writes.findIndex(
        (write) => write.update?.name === fanoutJob.name,
      );
      const fanoutUpdateTime =
        committed.results?.[fanoutIndex]?.updateTime || committed.commitTime;
      await processFanoutJob(env, ctx, {
        ...fanoutJob,
        updateTime: fanoutUpdateTime,
      }).catch((error) => {
        logger.error?.("Supporter fan-out start failed", {
          code: String(error?.message || error),
        });
      });
    }
    // "Notify me" followers start with the first batch too.
    if (watcherFanoutJob) {
      const watcherIndex = writes.findIndex(
        (write) => write.update?.name === watcherFanoutJob.name,
      );
      const watcherUpdateTime =
        committed.results?.[watcherIndex]?.updateTime || committed.commitTime;
      await processFanoutJob(env, ctx, {
        ...watcherFanoutJob,
        updateTime: watcherUpdateTime,
      }).catch((error) => {
        logger.error?.("Watcher fan-out start failed", {
          code: String(error?.message || error),
        });
      });
    }

    // US-38: when an emergency report is assigned to a field worker, dispatch
    // the loud alert to that worker too. Ward officers were alerted at
    // submission; this adds only the newly assigned worker. Idempotent per
    // responder uid, so repeated or reassigned requests never duplicate.
    const nextWorkerId = String(
      body.assignedWorkerId || report.assignedWorkerId || "",
    ).trim();
    if (
      target === "assigned" &&
      report.isEmergency === true &&
      ASSIGNED_WORKER_ID.test(nextWorkerId)
    ) {
      const dispatchReport = { ...report, assignedWorkerId: nextWorkerId };
      await dispatchEmergencyResponders(env, ctx, reportId, dispatchReport, {
        workerOnly: true,
      }).catch(
        (error) => {
          logger.error?.("Emergency dispatch after assignment failed", {
            code: String(error?.message || error),
          });
        },
      );
    }

    return json({
      report: { id: reportId, status: target, trackingCode, phase },
      notification,
      email: emailResult,
    });
  }

  function fanoutJobData({
    eventType,
    reportId,
    status,
    phase,
    commentId,
    trackingCode,
    excerpt,
    ownerUid,
    totalSupporters,
    snapshotChunks,
    createdAt,
  }) {
    const data = {
      type: FANOUT_TYPE,
      eventType,
      reportId,
      trackingCode,
      ownerUid,
      totalSupporters,
      snapshotChunks,
      cursor: 0,
      state: "pending",
      attempts: 0,
      createdAt,
    };
    if (status !== undefined) data.status = status;
    if (phase !== undefined) data.phase = phase;
    if (commentId !== undefined) data.commentId = commentId;
    if (excerpt !== undefined) data.excerpt = excerpt;
    return data;
  }

  /// US-27 Phase 5: one recipient-scoped history row under
  /// `users/{uid}/notifications/{historyId}`. The Worker writes it inside the
  /// same commit as the notification, so a retried request finds the fixed id
  /// and writes nothing again. Only the copy and ids are stored, never a token.
  function historyWriteFor(ctx, uid, historyId, { copy, data, at }) {
    const fields = {
      title: stringValue(copy.title),
      body: stringValue(copy.body),
      type: stringValue(data.type),
      reportId: stringValue(data.reportId),
      trackingCode: stringValue(data.trackingCode || ""),
      read: { booleanValue: false },
      createdAt: timeValue(at),
    };
    if (data.commentId) fields.commentId = stringValue(data.commentId);
    if (data.status) fields.status = stringValue(data.status);
    if (data.phase) fields.phase = stringValue(data.phase);
    return {
      update: {
        name: documentName(
          ctx.project,
          `users/${uid}/notifications/${historyId}`,
        ),
        fields,
      },
      currentDocument: { exists: false },
    };
  }

  /// Stable snapshot of the supporter UIDs at event time, split into bounded
  /// chunk documents. The writes go in the event commit together with the
  /// fan-out job, so a retry of the event finds the fixed ids and changes
  /// nothing. Later `likedBy` edits cannot shift the cursor or miss a supporter.
  function snapshotWritesFor(ctx, eventKey, uids, at) {
    const writes = [];
    for (let index = 0; index < uids.length; index += SNAPSHOT_CHUNK_SIZE) {
      const chunk = uids.slice(index, index + SNAPSHOT_CHUNK_SIZE);
      writes.push({
        update: {
          name: documentName(
            ctx.project,
            `${SNAPSHOT_COLLECTION}/${eventKey}_c_${Math.floor(index / SNAPSHOT_CHUNK_SIZE)}`,
          ),
          fields: {
            eventId: stringValue(eventKey),
            chunkIndex: intValue(index / SNAPSHOT_CHUNK_SIZE),
            createdAt: timeValue(at),
            uids: {
              arrayValue: { values: chunk.map((uid) => stringValue(uid)) },
            },
          },
        },
        currentDocument: { exists: false },
      });
    }
    return writes;
  }

  function fanoutJobFields(data) {
    const fields = {
      type: stringValue(FANOUT_TYPE),
      eventType: stringValue(data.eventType),
      reportId: stringValue(data.reportId),
      trackingCode: stringValue(data.trackingCode),
      ownerUid: stringValue(data.ownerUid),
      totalSupporters: intValue(data.totalSupporters),
      snapshotChunks: intValue(data.snapshotChunks),
      cursor: intValue(0),
      state: stringValue("pending"),
      attempts: intValue(0),
      createdAt: timeValue(data.createdAt),
      nextAttemptAt: timeValue(data.createdAt),
    };
    if (data.status !== undefined) fields.status = stringValue(data.status);
    if (data.phase !== undefined) fields.phase = stringValue(data.phase);
    if (data.commentId !== undefined) fields.commentId = stringValue(data.commentId);
    if (data.excerpt !== undefined) fields.excerpt = stringValue(data.excerpt);
    return fields;
  }

  /// Advances one supporter fan-out batch.
  ///
  /// The report is read again here, so a long `likedBy` list never has to fit
  /// in the event request. Each batch reads at most
  /// [SUPPORTERS_BATCH_SIZE] profiles and their devices, then writes one child
  /// delivery job per supporter who has push on and at least one device. Child
  /// ids use the supporter's index in the filtered list, and the cursor moves
  /// in the same commit, so a retry never creates a second job for one index.
  async function processFanoutJob(env, ctx, job) {
    const at = now();
    const data = job.data || {};
    const reportId = String(data.reportId || "").trim();
    const eventType = String(data.eventType || "");
    const ownerUid = String(data.ownerUid || "").trim();
    const cursor = Math.max(0, Number(data.cursor || 0));
    const attempts = Number(data.attempts || 0) + 1;
    const fanoutId = String(job.name || "").split("/").pop() || "fanout";

    // Claim the short lease with the document's own updateTime.
    const lease = await writeCommit(ctx, [
      {
        update: {
          name: job.name,
          fields: {
            state: stringValue("sending"),
            leaseUntil: timeValue(at + LEASE_MS),
          },
        },
        updateMask: { fieldPaths: ["state", "leaseUntil", "nextAttemptAt"] },
        currentDocument: { updateTime: job.updateTime },
      },
    ]);
    if (!lease.ok) return { skipped: true };

    // A fan-out older than a day is given up, like a delivery job.
    const age = at - toMillis(data.createdAt, at);
    if (age > MAX_JOB_AGE_MS) {
      await writeCommit(ctx, [
        {
          update: {
            name: job.name,
            fields: { state: stringValue("failed"), attempts: intValue(attempts) },
          },
          updateMask: {
            fieldPaths: ["state", "attempts", "nextAttemptAt", "leaseUntil"],
          },
        },
      ]);
      return { skipped: true, expired: true };
    }

    const releasePending = () =>
      writeCommit(ctx, [
        {
          update: {
            name: job.name,
            fields: {
              state: stringValue("pending"),
              attempts: intValue(attempts),
              nextAttemptAt: timeValue(at + retryDelayMillis(attempts)),
            },
          },
          updateMask: {
            fieldPaths: ["state", "attempts", "nextAttemptAt", "leaseUntil"],
          },
        },
      ]);

    if (!reportId || !SUPPORTER_EVENT_TYPES.has(eventType)) {
      await writeCommit(ctx, [
        {
          update: {
            name: job.name,
            fields: { state: stringValue("done"), attempts: intValue(attempts) },
          },
          updateMask: {
            fieldPaths: ["state", "attempts", "nextAttemptAt", "leaseUntil"],
          },
        },
      ]);
      return { skipped: true };
    }

    // US-27 review: read the supporter snapshot captured at event time, not
    // the live report, so a later like/unlike cannot shift indexes or skip a
    // supporter. Only the chunks for this small batch are read.
    const eventKey = fanoutId.replace(/_fanout$/, "");
    const snapshotChunks = Number(data.snapshotChunks || 0);
    const totalSupporters = Math.max(0, Number(data.totalSupporters || 0));
    const start = Math.min(cursor, totalSupporters);
    const windowEnd = Math.min(start + SUPPORTERS_BATCH_SIZE, totalSupporters);
    const batch = [];
    if (windowEnd > start) {
      const firstChunk = Math.floor(start / SNAPSHOT_CHUNK_SIZE);
      const lastChunk = Math.floor((windowEnd - 1) / SNAPSHOT_CHUNK_SIZE);
      for (let chunkIndex = firstChunk; chunkIndex <= lastChunk; chunkIndex += 1) {
        if (chunkIndex >= snapshotChunks) {
          await releasePending();
          return { skipped: true };
        }
        const chunk = await readDocument(
          ctx,
          `${SNAPSHOT_COLLECTION}/${eventKey}_c_${chunkIndex}`,
        );
        if (
          chunk.state !== "found" ||
          !Array.isArray(chunk.data?.uids) ||
          (chunk.data?.eventId && String(chunk.data.eventId) !== eventKey)
        ) {
          // Keep the fan-out; the next sweep tries the same batch again.
          await releasePending();
          return { skipped: true };
        }
        const chunkStart = chunkIndex * SNAPSHOT_CHUNK_SIZE;
        for (let offset = 0; offset < chunk.data.uids.length; offset += 1) {
          const index = chunkStart + offset;
          if (index < start || index >= windowEnd) continue;
          const uid = String(chunk.data.uids[offset] || "").trim();
          if (!uid || uid === ownerUid) continue;
          batch.push({ uid, index });
        }
      }
    }
    const trackingCode = String(data.trackingCode || trackingCodeFor(reportId));

    const children = [];
    let created = 0;
    for (const entry of batch) {
      const uid = entry.uid;
      const index = entry.index;
      const profile = await readDocument(ctx, `users/${uid}`);
      const pushAllowed =
        profile.state === "found" && !pushDisabledFor(profile.data);
      let tokens = [];
      if (pushAllowed) {
        tokens = await deviceTokensFor(ctx, uid);
      }

      let childWrite = null;
      if (pushAllowed && tokens.length > 0) {
        const devices = [];
        for (const token of tokens) {
          devices.push({
            key: await deviceKey(token),
            token,
            state: "pending",
            attempts: 0,
          });
        }

        const childFields = {
          type: stringValue(eventType),
          reportId: stringValue(reportId),
          trackingCode: stringValue(trackingCode),
          ownerUid: stringValue(uid),
          state: stringValue("pending"),
          attempts: intValue(0),
          createdAt: timeValue(at),
          nextAttemptAt: timeValue(at),
          devices: devicesMapValue(devices),
        };
        if (data.status !== undefined) {
          childFields.status = stringValue(data.status);
        }
        if (data.phase !== undefined) {
          childFields.phase = stringValue(data.phase);
        }
        if (data.commentId !== undefined) {
          childFields.commentId = stringValue(data.commentId);
        }
        if (data.excerpt !== undefined) {
          childFields.excerpt = stringValue(data.excerpt);
        }

        childWrite = {
          update: {
            name: documentName(
              ctx.project,
              `${OUTBOX_COLLECTION}/${fanoutId}_s_${index}`,
            ),
            fields: childFields,
          },
          // One job per supporter index, even if a batch is ever retried.
          currentDocument: { exists: false },
        };
        created += 1;
      }
      // History is independent of push: every supporter in the snapshot gets
      // one row, even when push is off or no device exists. The row and any
      // push job share one atomic commit and fixed ids, so a retry cannot
      // duplicate either. Push is still sent only to allowed devices.
      const historyWrite = historyWriteFor(ctx, uid, `${eventKey}_s_${index}`, {
        copy: notificationCopy({
          type: eventType,
          trackingCode,
          status: data.status,
          excerpt: data.excerpt,
        }),
        data: {
          type: eventType,
          reportId,
          trackingCode,
          commentId: data.commentId,
          status: data.status,
          phase: data.phase,
        },
        at,
      });
      children.push({ childWrite, historyWrite });
    }
    const writes = children.flatMap((child) => [
      ...(child.childWrite ? [child.childWrite] : []),
      child.historyWrite,
    ]);

    const nextCursor = windowEnd;
    const finished = nextCursor >= totalSupporters;
    const fanoutUpdate = {
      update: {
        name: job.name,
        fields: {
          state: stringValue(finished ? "done" : "pending"),
          cursor: intValue(nextCursor),
          totalSupporters: intValue(totalSupporters),
          attempts: intValue(attempts),
          ...(finished ? {} : { nextAttemptAt: timeValue(at) }),
        },
      },
      updateMask: {
        fieldPaths: [
          "state",
          "cursor",
          "totalSupporters",
          "attempts",
          "nextAttemptAt",
          "leaseUntil",
        ],
      },
    };

    let committed = await writeCommit(ctx, [...writes, fanoutUpdate]);
    if (!committed.ok && committed.conflict && children.length > 0) {
      // A child from an earlier attempt already exists. Keep only the child
      // job and history rows that are still missing, then move the cursor in
      // the same commit, so a retry neither duplicates nor loses a supporter.
      const stillMissing = [];
      for (const child of children) {
        // A push job and its history row are written together, so checking the
        // child job is enough to decide for both. A history-only supporter has
        // no child job, so check the history row itself.
        const guardWrite = child.childWrite || child.historyWrite;
        const relative = String(guardWrite.update?.name || "")
          .split("/documents/")
          .pop();
        const existing = await readDocument(ctx, relative);
        if (existing.state !== "found") {
          if (child.childWrite) stillMissing.push(child.childWrite);
          stillMissing.push(child.historyWrite);
        }
      }
      committed = await writeCommit(ctx, [...stillMissing, fanoutUpdate]);
    }
    if (!committed.ok) {
      await releasePending();
      return { skipped: true };
    }
    return { created, finished, nextCursor };
  }

  /// US-27 Phase 3: an active ward officer adds an official comment, and the
  /// report owner is told.
  ///
  /// The caller is identified by the Firebase ID token only; a uid, role or
  /// ward in the request body is ignored. The comment and its outbox job go in
  /// one atomic commit, so a duplicate request with the same `commentId` finds
  /// the stored comment and sends nothing again.
  async function addComment(request, env) {
    const ctx = await contextFor(env);
    if (!ctx) {
      return json({ error: "Comments are not available right now." }, 500);
    }

    const caller = await callerFor(request, ctx);
    if (caller.response) return caller.response;

    const body = await parseJson(request);
    if (!body || typeof body !== "object" || Array.isArray(body)) {
      return json({ error: "The comment could not be read." }, 400);
    }

    const reportId = String(body.reportId || "").trim();
    if (!REPORT_ID.test(reportId)) {
      return json({ error: "A valid report id is required." }, 400);
    }

    const commentId = String(body.commentId || "").trim();
    if (!COMMENT_ID.test(commentId)) {
      return json({ error: "A valid comment id is required." }, 400);
    }

    const rawText = body.text;
    if (typeof rawText !== "string") {
      return json({ error: "Write a comment first." }, 400);
    }
    const text = rawText.trim();
    if (!text) {
      return json({ error: "Write a comment first." }, 400);
    }
    if (text.length > COMMENT_MAX_LENGTH) {
      return json(
        { error: `Comments can be up to ${COMMENT_MAX_LENGTH} characters.` },
        400,
      );
    }

    const loaded = await readDocument(ctx, `reports/${reportId}`);
    if (loaded.state === "missing") {
      return json({ error: "This report is no longer available." }, 404);
    }
    if (loaded.state !== "found") {
      return json({ error: "Could not load this report. Try again." }, 502);
    }
    const report = loaded.data;

    const admin = await isSuperAdmin(ctx, caller.email);
    let authorName = "";
    if (!admin) {
      const staff = await readDocument(ctx, `ward_officers/${caller.uid}`);
      if (staff.state !== "found") {
        return json({ error: "Your staff record was not found." }, 403);
      }
      const refused = officerForWard(staff.data, report);
      if (refused) return json({ error: refused }, 403);
      authorName = String(
        staff.data?.name || staff.data?.fullName || "Ward Officer",
      ).trim();
    } else {
      authorName = caller.email || "Super Admin";
    }

    if (String(report.status || "").trim() === "cancelled") {
      return json(
        { error: "This report was withdrawn and cannot change.", code: "cancelled" },
        409,
      );
    }

    const commentPath = `reports/${reportId}/${OFFICIAL_COMMENTS_COLLECTION}/${commentId}`;
    const existing = await readDocument(ctx, commentPath);
    if (existing.state === "found") {
      // Same request again: return the saved comment and send nothing new.
      if (
        String(existing.data?.authorUid || "") === caller.uid &&
        String(existing.data?.text || "") === text
      ) {
        return json({
          comment: {
            id: commentId,
            reportId,
            createdAt: existing.data?.createdAt || null,
          },
          notification: { state: "unchanged", notified: 0, failed: 0 },
          email: { state: "unchanged", sent: false },
        });
      }
      return json(
        { error: "This comment already exists.", code: "conflict" },
        409,
      );
    }
    if (existing.state !== "missing") {
      return json({ error: "Could not save the comment. Try again." }, 502);
    }

    const trackingCode = trackingCodeFor(reportId);
    const excerpt = safeExcerpt(text);
    const ownerUid = await ownerOf(report, reportId, env);
    const supporters = supporterUids(report, ownerUid);
    const tokens = await deviceTokensFor(ctx, ownerUid);

    const devices = [];
    for (const token of tokens) {
      devices.push({
        key: await deviceKey(token),
        token,
        state: "pending",
        attempts: 0,
      });
    }

    const at = now();
    const jobId = `report_comment_${reportId}_${commentId}`;
    const jobName = documentName(ctx.project, `${OUTBOX_COLLECTION}/${jobId}`);

    // Supporter fan-out for this comment, fixed per comment id.
    let ownerHistoryWrite = null;
    if (ownerUid) {
      ownerHistoryWrite = historyWriteFor(ctx, ownerUid, jobId, {
        copy: notificationCopy({
          type: "report_comment",
          trackingCode,
          excerpt,
        }),
        data: {
          type: "report_comment",
          reportId,
          trackingCode,
          commentId,
        },
        at,
      });
    }
    let fanoutJob = null;
    let fanoutWrite = null;
    let snapshotWrites = [];
    if (supporters.length > 0) {
      const fanoutId = `${jobId}_fanout`;
      const fanoutName = documentName(
        ctx.project,
        `${OUTBOX_COLLECTION}/${fanoutId}`,
      );
      snapshotWrites = snapshotWritesFor(ctx, jobId, supporters, at);
      const fanoutData = fanoutJobData({
        eventType: "report_comment_supporter",
        reportId,
        commentId,
        trackingCode,
        excerpt,
        ownerUid,
        totalSupporters: supporters.length,
        snapshotChunks: snapshotWrites.length,
        createdAt: at,
      });
      fanoutWrite = {
        update: { name: fanoutName, fields: fanoutJobFields(fanoutData) },
        currentDocument: { exists: false },
      };
      fanoutJob = { name: fanoutName, data: fanoutData };
    }

    const writes = [
      {
        update: {
          name: documentName(ctx.project, commentPath),
          fields: {
            reportId: stringValue(reportId),
            authorUid: stringValue(caller.uid),
            authorName: stringValue(authorName || "Ward Officer"),
            text: stringValue(text),
            createdAt: timeValue(at),
          },
        },
        // A second writer with the same commentId cannot overwrite the first.
        currentDocument: { exists: false },
      },
    ];

    const pendingJob = devices.length > 0;
    const jobFields = {
      type: stringValue("report_comment"),
      reportId: stringValue(reportId),
      commentId: stringValue(commentId),
      trackingCode: stringValue(trackingCode),
      excerpt: stringValue(excerpt),
      ownerUid: stringValue(ownerUid),
      state: stringValue(pendingJob ? "pending" : "done"),
      attempts: intValue(0),
      createdAt: timeValue(at),
      devices: devicesMapValue(devices),
    };
    if (pendingJob) jobFields.nextAttemptAt = timeValue(at);

    writes.push({
      update: { name: jobName, fields: jobFields },
      currentDocument: { exists: false },
    });
    if (ownerHistoryWrite) writes.push(ownerHistoryWrite);
    writes.push(...snapshotWrites);
    if (fanoutWrite) writes.push(fanoutWrite);

    const committed = await writeCommit(ctx, writes);
    if (!committed.ok) {
      if (committed.conflict) {
        return json(
          { error: "This comment changed. Refresh and try again.", code: "conflict" },
          409,
        );
      }
      logger.error?.("Official comment commit failed", { reportId });
      return json({ error: "Could not save the comment. Try again." }, 502);
    }

    const jobWriteIndex = writes.findIndex(
      (write) => write.update?.name === jobName,
    );
    const jobUpdateTime =
      committed.results?.[jobWriteIndex]?.updateTime || committed.commitTime;

    let notification = { state: "done", notified: 0, failed: 0 };
    if (devices.length > 0) {
      const job = {
        name: jobName,
        updateTime: jobUpdateTime,
        data: {
          type: "report_comment",
          reportId,
          commentId,
          trackingCode,
          excerpt,
          ownerUid,
          state: "pending",
          attempts: 0,
          createdAt: at,
          devices: Object.fromEntries(
            devices.map((entry) => [
              entry.key,
              { token: entry.token, state: "pending", attempts: 0 },
            ]),
          ),
        },
      };
      const sent = await deliverJob(env, ctx, job).catch((error) => {
        logger.error?.("Immediate comment push failed", {
          code: String(error?.message || error),
        });
        return { skipped: true };
      });
      notification = sent.skipped
        ? { state: "pending", notified: 0, failed: 0 }
        : {
            state: sent.failed > 0 ? "pending" : "done",
            notified: sent.notified || 0,
            failed: sent.failed || 0,
          };
    }

    // US-28: an official comment also emails the report owner through the same
    // Gmail path the status update uses. A failed mail call is reported and
    // never blocks the saved comment. A duplicate comment request returns above
    // before reaching this point, so the same comment never emails twice.
    let commentEmail = { state: "skipped", sent: false };
    if (ownerUid) {
      const ownerProfile = await readDocument(ctx, `users/${ownerUid}`);
      const ownerData =
        ownerProfile.state === "found" ? ownerProfile.data : null;
      if (!emailEnabledFor(ownerData)) {
        commentEmail = { state: "disabled", sent: false };
      } else {
        const recipient = await ownerEmailAddress(ctx, ownerUid, env);
        if (!isValidEmail(recipient)) {
          commentEmail = { state: "no-recipient", sent: false };
        } else {
          const link = trackingLinkFor(request, reportId);
          const manageUrl = await unsubscribeLink(env, ownerUid, request);
          const content = buildCommentEmail({
            trackingCode,
            authorName,
            commentText: text,
            trackingLink: link,
            unsubscribeUrl: manageUrl,
          });
          try {
            const result = await sendStatusEmail(env, {
              to: recipient,
              subject: content.subject,
              text: content.text,
              html: content.html,
            });
            const mailOk =
              result === true ||
              result?.ok === true ||
              result?.sent === true ||
              result?.success === true;
            commentEmail = mailOk
              ? { state: "sent", sent: true }
              : {
                  state: "failed",
                  sent: false,
                  error: result?.error || result?.detail || null,
                };
          } catch (error) {
            logger?.error?.("Comment email failed", {
              reportId,
              code: String(error?.message || error),
            });
            commentEmail = { state: "failed", sent: false };
          }
        }
      }
    }

    if (fanoutJob) {
      const fanoutIndex = writes.findIndex(
        (write) => write.update?.name === fanoutJob.name,
      );
      const fanoutUpdateTime =
        committed.results?.[fanoutIndex]?.updateTime || committed.commitTime;
      await processFanoutJob(env, ctx, {
        ...fanoutJob,
        updateTime: fanoutUpdateTime,
      }).catch((error) => {
        logger.error?.("Supporter fan-out start failed", {
          code: String(error?.message || error),
        });
      });
    }

    return json({
      comment: { id: commentId, reportId, createdAt: new Date(at).toISOString() },
      notification,
      email: commentEmail,
    });
  }

  /// Cron sweep: resume jobs the immediate send could not finish.
  ///
  /// Two single-field queries keep this free of a composite index. A job whose
  /// lease expired is picked up again, which covers a run that died midway.
  async function retryPending(env) {
    const ctx = await contextFor(env);
    if (!ctx) return;

    const at = now();
    const [pendingDue, sendingDue] = await Promise.all([
      queryDueJobs(ctx, "nextAttemptAt", at, MAX_JOBS_PER_SWEEP),
      queryDueJobs(ctx, "leaseUntil", at, MAX_JOBS_PER_SWEEP),
    ]);

    const due = [];
    const seen = new Set();
    for (const job of [...pendingDue, ...sendingDue]) {
      if (seen.has(job.name)) continue;
      const state = String(job.data.state || "");
      // A job whose own timestamp is missing is not due. Guessing "now" would
      // send a job that was never scheduled or never leased.
      let isDue = false;
      if (state === "sending") {
        const lease = timestampMillis(job.data.leaseUntil);
        isDue = lease !== null && lease <= at;
      } else if (state === "pending") {
        const next = timestampMillis(job.data.nextAttemptAt);
        isDue = next !== null && next <= at;
      }
      if (!isDue) continue;
      seen.add(job.name);
      due.push(job);
    }

    // Fair sweep: one supporter fan-out batch plus up to two delivery jobs. A
    // long fan-out therefore cannot starve the pushes its earlier batches
    // created, and the subrequest budget stays bounded.
    const fanouts = due.filter((job) => job.data?.type === FANOUT_TYPE);
    const deliveries = due.filter((job) => job.data?.type !== FANOUT_TYPE);
    const chosen = [];
    if (fanouts.length > 0) chosen.push(fanouts[0]);
    for (const job of deliveries) {
      if (chosen.length >= MAX_JOBS_PER_SWEEP) break;
      chosen.push(job);
    }

    for (const job of chosen) {
      try {
        if (job.data?.type === FANOUT_TYPE) {
          await processFanoutJob(env, ctx, job);
        } else {
          await deliverJob(env, ctx, job);
        }
      } catch (error) {
        logger.error?.("Push job retry failed", {
          code: String(error?.message || error),
        });
      }
    }
  }

  /// Every unexpected failure becomes JSON, never an HTML worker error page.
  async function safeUpdateStatus(request, env) {
    try {
      return await updateStatus(request, env);
    } catch (error) {
      logger.error?.("Report status request failed", {
        code: String(error?.message || error),
      });
      return json(
        { error: "Something went wrong. Try again.", code: "server_error" },
        500,
      );
    }
  }

  /// Municipality dashboard actions: add a note for the ward, or move an
  /// escalated report to another ward. The caller must be one of the
  /// municipality accounts and the report must belong to that municipality.
  async function municipalityAction(request, env) {
    const ctx = await contextFor(env);
    if (!ctx) {
      return json({ error: "Report changes are not available right now." }, 500);
    }

    const caller = await callerFor(request, ctx);
    if (caller.response) return caller.response;
    const callerMunicipality = municipalityAccountFor(caller.email);
    if (!callerMunicipality) {
      return json({ error: "Only a municipality account can do this." }, 403);
    }

    const body = await parseJson(request);
    if (!body || typeof body !== "object" || Array.isArray(body)) {
      return json({ error: "The change could not be read." }, 400);
    }

    const reportId = String(body.reportId || "").trim();
    if (!REPORT_ID.test(reportId)) {
      return json({ error: "A valid report id is required." }, 400);
    }

    const action = String(body.action || "").trim();
    if (action !== "note" && action !== "reassign") {
      return json({ error: "Choose a valid action." }, 400);
    }

    const note = typeof body.note === "string" ? body.note.trim() : "";
    if (note.length < 5 || note.length > 500) {
      return json(
        { error: "Write a note between 5 and 500 characters." },
        400,
      );
    }

    const loaded = await readDocument(ctx, `reports/${reportId}`);
    if (loaded.state === "missing") {
      return json({ error: "This report is no longer available." }, 404);
    }
    if (loaded.state !== "found") {
      return json({ error: "Could not load this report. Try again." }, 502);
    }
    const report = loaded.data;

    const reportMunicipality = municipalityKey(report.municipality) || "KMC";
    if (reportMunicipality !== callerMunicipality) {
      return json({ error: "This report belongs to another municipality." }, 403);
    }
    if (String(report.status || "").trim() === "cancelled") {
      return json(
        { error: "This report was withdrawn and cannot change.", code: "cancelled" },
        409,
      );
    }
    if (action === "reassign" && String(report.status || "").trim() !== "escalated") {
      return json(
        {
          error: "Only an escalated report can be moved to another ward.",
          code: "invalid_transition",
        },
        409,
      );
    }

    const at = now();
    const fields = {};
    const fieldPaths = [];
    let timelineNote = note;
    if (action === "note") {
      fields.lastMunicipalityNoteAt = timeValue(at);
      fieldPaths.push("lastMunicipalityNoteAt");
    } else {
      const toWard = Number(body.toWard);
      const fromWard = Number(report.ward);
      if (!Number.isInteger(toWard) || toWard < 1 || toWard > 40) {
        return json({ error: "Choose a valid ward." }, 400);
      }
      if (!Number.isFinite(fromWard) || fromWard === toWard) {
        return json({ error: "Pick a different ward." }, 400);
      }
      fields.status = stringValue("reported");
      fields.ward = intValue(toWard);
      fields.reassignedFromWard = intValue(fromWard);
      fields.transferNote = stringValue(note);
      fields.reassignedAt = timeValue(at);
      fieldPaths.push(
        "status",
        "ward",
        "reassignedFromWard",
        "transferNote",
        "reassignedAt",
      );
      timelineNote = `Moved to Ward ${toWard}: ${note}`;
    }

    const committed = await writeCommit(ctx, [
      {
        update: {
          name: documentName(ctx.project, `reports/${reportId}`),
          fields,
        },
        updateMask: { fieldPaths },
        updateTransforms: [
          { fieldPath: "updatedAt", setToServerValue: "REQUEST_TIME" },
          progressNoteTransform(timelineNote, caller.email, at),
        ],
        currentDocument: { updateTime: loaded.document.updateTime },
      },
    ]);
    if (!committed.ok) {
      if (committed.conflict) {
        return json(
          { error: "This report changed. Refresh and try again.", code: "conflict" },
          409,
        );
      }
      return json({ error: "Could not save the change. Try again." }, 502);
    }

    return json({ ok: true, report: { id: reportId, action } });
  }

  /// Every unexpected failure becomes JSON, never an HTML worker error page.
  async function safeMunicipalityAction(request, env) {
    try {
      return await municipalityAction(request, env);
    } catch (error) {
      logger.error?.("Municipality action failed", {
        code: String(error?.message || error),
      });
      return json(
        { error: "Something went wrong. Try again.", code: "server_error" },
        500,
      );
    }
  }

  /// Every unexpected failure becomes JSON, never an HTML worker error page.
  async function safeDispatchEmergency(request, env) {
    try {
      return await dispatchEmergency(request, env);
    } catch (error) {
      logger.error?.("Emergency dispatch request failed", {
        code: String(error?.message || error),
      });
      return json(
        { error: "Something went wrong. Try again.", code: "server_error" },
        500,
      );
    }
  }

  /// Every unexpected failure becomes JSON, never an HTML worker error page.
  async function safeAddComment(request, env) {
    try {
      return await addComment(request, env);
    } catch (error) {
      logger.error?.("Official comment request failed", {
        code: String(error?.message || error),
      });
      return json(
        { error: "Something went wrong. Try again.", code: "server_error" },
        500,
      );
    }
  }

  /// Every unexpected failure becomes JSON, never an HTML worker error page.
  async function safeOnMyWay(request, env) {
    try {
      return await onMyWay(request, env);
    } catch (error) {
      logger.error?.("Emergency on-my-way request failed", {
        code: String(error?.message || error),
      });
      return json(
        { error: "Something went wrong. Try again.", code: "server_error" },
        500,
      );
    }
  }
  async function emailPreferences(request, env) {
    const ctx = await contextFor(env);
    if (!ctx) {
      return json({ error: "Email preferences are not available right now." }, 500);
    }

    const url = new URL(request.url);
    let token = String(url.searchParams.get("token") || "").trim();
    if (!token && request.method === "POST") {
      const body = await parseJson(request);
      token = String(body?.token || "").trim();
    }

    const uid = await verifyPreferenceToken(env, token);
    if (!uid) {
      return htmlResponse(
        "<h1>Email preferences</h1><p>This link is invalid or has expired.</p>",
        400,
      );
    }

    const profile = await readDocument(ctx, `users/${uid}`);
    const existing = Array.isArray(profile.data?.notificationChannels)
      ? profile.data.notificationChannels
      : [];
    const updated = existing
      .map((value) => String(value || "").trim().toLowerCase())
      .filter((value) => value && value !== EMAIL_CHANNEL_KEY);
    if (!updated.includes(NOTIFICATION_PREF_KEY)) {
      updated.push(NOTIFICATION_PREF_KEY);
    }

    const committed = await writeCommit(ctx, [
      {
        update: {
          name: documentName(ctx.project, `users/${uid}`),
          fields: {
            notificationChannels: {
              arrayValue: { values: updated.map((value) => stringValue(value)) },
            },
          },
        },
        updateMask: { fieldPaths: ["notificationChannels"] },
      },
    ]);
    if (!committed.ok) {
      return json({ error: "Could not update email preferences." }, 502);
    }

    return htmlResponse(
      "<h1>Email preferences updated</h1>" +
        "<p>Email updates for your reports are now turned off. " +
        "Push notifications remain on.</p>",
    );
  }

  async function safeEmailPreferences(request, env) {
    try {
      return await emailPreferences(request, env);
    } catch (error) {
      logger.error?.("Email preference request failed", {
        code: String(error?.message || error),
      });
      return json(
        { error: "Something went wrong. Try again.", code: "server_error" },
        500,
      );
    }
  }

  async function safeRetryPending(env) {
    try {
      await retryPending(env);
    } catch (error) {
      logger.error?.("Push retry sweep failed", {
        code: String(error?.message || error),
      });
    }
  }

  return {
    updateStatus: safeUpdateStatus,
    municipalityAction: safeMunicipalityAction,
    addComment: safeAddComment,
    dispatchEmergency: safeDispatchEmergency,
    onMyWay: safeOnMyWay,
    emailPreferences: safeEmailPreferences,
    unsubscribeEmail: safeEmailPreferences,
    unsubscribe: safeEmailPreferences,
    manageEmailPreferences: safeEmailPreferences,
    handleEmailPreferences: safeEmailPreferences,
    handleUnsubscribe: safeEmailPreferences,
    retryPending: safeRetryPending,
    trackingCodeFor,
    STATUS_PHASE,
  };
}
