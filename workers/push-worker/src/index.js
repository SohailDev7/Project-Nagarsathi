/**
 * NagarSathi push worker.
 *
 * One endpoint, one job: a signed-in citizen or an active staff member asks for
 * a report notification, and the worker sends it through FCM (data-only, so the
 * app decides to show a banner) and, when the citizen chose it, through the
 * Gmail Apps Script endpoint.
 *
 * Secrets:
 *   FIREBASE_SERVICE_ACCOUNT  full service-account JSON (Firestore + FCM scopes)
 *   GMAIL_MAIL_ENDPOINT       Apps Script web-app URL
 *   GMAIL_MAIL_SECRET         shared MAIL_API_KEY
 */
const FIREBASE_PROJECT_ID = "nagar-sathi-23080";
const JWK_URL =
  "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com";
const FIRESTORE_ROOT = `https://firestore.googleapis.com/v1/projects/${FIREBASE_PROJECT_ID}/databases/(default)/documents`;
const REPORT_TRACKING_BASE = "https://nagarsathi-otp.sohailk2064.workers.dev";

const EVENTS = new Set([
  "report_submitted",
  "report_accepted",
  "report_rejected",
  "report_resolved",
  "report_comment",
  "report_update",
  "emergency_hazard",
  "app_update",
]);

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Authorization",
};

function json(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "Content-Type": "application/json", ...corsHeaders },
  });
}

// ---------------------------------------------------------------------------
// Firebase ID token verification
// ---------------------------------------------------------------------------

function decodeBase64Url(input) {
  const normalized = input.replace(/-/g, "+").replace(/_/g, "/");
  const padded = normalized + "=".repeat((4 - (normalized.length % 4)) % 4);
  const binary = atob(padded);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

function decodeJwtPart(part) {
  return JSON.parse(new TextDecoder().decode(decodeBase64Url(part)));
}

async function verifyFirebaseIdToken(token) {
  const parts = String(token || "").split(".");
  if (parts.length !== 3) throw new Error("Malformed token");

  const header = decodeJwtPart(parts[0]);
  const payload = decodeJwtPart(parts[1]);
  const now = Math.floor(Date.now() / 1000);

  if (header.alg !== "RS256" || !header.kid) {
    throw new Error("Unsupported token algorithm");
  }
  if (payload.aud !== FIREBASE_PROJECT_ID) throw new Error("Invalid audience");
  if (payload.iss !== `https://securetoken.google.com/${FIREBASE_PROJECT_ID}`) {
    throw new Error("Invalid issuer");
  }
  if (typeof payload.exp !== "number" || payload.exp <= now) {
    throw new Error("Token expired");
  }
  if (typeof payload.sub !== "string" || payload.sub.length === 0) {
    throw new Error("Missing subject");
  }

  const jwkResponse = await fetch(JWK_URL);
  if (!jwkResponse.ok) throw new Error("Could not fetch public keys");
  const { keys } = await jwkResponse.json();
  const jwk = Array.isArray(keys) ? keys.find((k) => k.kid === header.kid) : null;
  if (!jwk) throw new Error("Signing key not found");

  const key = await crypto.subtle.importKey(
    "jwk",
    jwk,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["verify"]
  );
  const valid = await crypto.subtle.verify(
    "RSASSA-PKCS1-v1_5",
    key,
    decodeBase64Url(parts[2]),
    new TextEncoder().encode(`${parts[0]}.${parts[1]}`)
  );
  if (!valid) throw new Error("Bad signature");
  return payload.sub;
}

// ---------------------------------------------------------------------------
// Google OAuth with the service account
// ---------------------------------------------------------------------------

function encodeBase64Url(bytes) {
  let binary = "";
  for (let i = 0; i < bytes.length; i++) binary += String.fromCharCode(bytes[i]);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function pemToArrayBuffer(pem) {
  const clean = pem
    .replace(/-----BEGIN PRIVATE KEY-----/g, "")
    .replace(/-----END PRIVATE KEY-----/g, "")
    .replace(/\s+/g, "");
  const binary = atob(clean);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes.buffer;
}

let cachedAccessToken = null;

async function getAccessToken(env) {
  if (cachedAccessToken && cachedAccessToken.expiresAt > Date.now() + 60000) {
    return cachedAccessToken.token;
  }
  const raw = String(env.FIREBASE_SERVICE_ACCOUNT || "").trim();
  if (!raw) throw new Error("FIREBASE_SERVICE_ACCOUNT secret is missing");
  const account = JSON.parse(raw);
  const now = Math.floor(Date.now() / 1000);

  const header = encodeBase64Url(
    new TextEncoder().encode(JSON.stringify({ alg: "RS256", typ: "JWT" }))
  );
  const claim = encodeBase64Url(
    new TextEncoder().encode(
      JSON.stringify({
        iss: account.client_email,
        scope:
          "https://www.googleapis.com/auth/datastore https://www.googleapis.com/auth/firebase.messaging",
        aud: "https://oauth2.googleapis.com/token",
        iat: now,
        exp: now + 3600,
      })
    )
  );
  const unsigned = `${header}.${claim}`;
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToArrayBuffer(account.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"]
  );
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(unsigned)
  );
  const assertion = `${unsigned}.${encodeBase64Url(new Uint8Array(signature))}`;

  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  const payload = await response.json().catch(() => null);
  if (!response.ok || !payload?.access_token) {
    throw new Error(payload?.error_description || "Google token request failed");
  }
  cachedAccessToken = {
    token: payload.access_token,
    expiresAt: Date.now() + (payload.expires_in || 3600) * 1000,
  };
  return cachedAccessToken.token;
}

// ---------------------------------------------------------------------------
// Firestore REST helpers
// ---------------------------------------------------------------------------

async function getDocument(collection, id, token) {
  const response = await fetch(
    `${FIRESTORE_ROOT}/${collection}/${encodeURIComponent(id)}`,
    { headers: { Authorization: `Bearer ${token}` } }
  );
  if (response.status === 404) return null;
  if (!response.ok) throw new Error(`Firestore read failed (${response.status})`);
  return response.json();
}

function stringField(fields, name) {
  const value = fields?.[name];
  return typeof value?.stringValue === "string" ? value.stringValue : "";
}

function timestampField(fields, name) {
  const value = fields?.[name];
  return typeof value?.timestampValue === "string" ? value.timestampValue : "";
}

function arrayField(fields, name) {
  const values = fields?.[name]?.arrayValue?.values;
  if (!Array.isArray(values)) return [];
  return values
    .map((entry) => entry?.stringValue)
    .filter((entry) => typeof entry === "string" && entry.length > 0);
}

async function patchTokens(uid, tokens, token) {
  const fields = tokens.length
    ? { fcmTokens: { arrayValue: { values: tokens.map((t) => ({ stringValue: t })) } } }
    : {};
  const response = await fetch(
    `${FIRESTORE_ROOT}/users/${encodeURIComponent(uid)}` +
      `?updateMask.fieldPaths=fcmTokens`,
    {
      method: "PATCH",
      headers: {
        Authorization: `Bearer ${token}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ fields }),
    }
  );
  return response.ok;
}

async function sha256Hex(value) {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(String(value))
  );
  return Array.from(new Uint8Array(digest))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

// One event id per notification, so a repeated request never sends a second
// push or email. A failed marker read fails open: a missed duplicate check must
// not block a real notification.
async function eventAlreadyDelivered(id, token) {
  try {
    const response = await fetch(
      `${FIRESTORE_ROOT}/notification_events/${encodeURIComponent(id)}`,
      { headers: { Authorization: `Bearer ${token}` } }
    );
    if (response.status === 404) return false;
    return response.ok;
  } catch {
    return false;
  }
}

async function markEventDelivered(id, record, token) {
  try {
    await fetch(`${FIRESTORE_ROOT}:commit`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${token}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        writes: [
          {
            update: {
              name: `projects/${FIREBASE_PROJECT_ID}/databases/(default)/documents/notification_events/${id}`,
              fields: {
                event: { stringValue: record.event },
                reportId: { stringValue: record.reportId || "" },
                toUid: { stringValue: record.toUid || "" },
                createdAt: { timestampValue: new Date().toISOString() },
              },
            },
            currentDocument: { exists: false },
          },
        ],
      }),
    });
  } catch {
    // Dedupe is best effort; the notification itself already went out.
  }
}

// ---------------------------------------------------------------------------
// Message copy
// ---------------------------------------------------------------------------

function reportCopy(event, report) {
  const ward = report?.ward;
  const wardLabel = ward ? `Ward ${ward}` : "Your ward";
  switch (event) {
    case "report_submitted":
      return {
        title: "Report received",
        body: `${wardLabel} has your report. Open NagarSathi to follow it.`,
      };
    case "report_accepted":
      return {
        title: "Ward accepted your report",
        body: `${wardLabel} is now working on your report.`,
      };
    case "report_rejected":
      return {
        title: "Report not accepted",
        body: `${wardLabel} could not take this report. Open the app to see why.`,
      };
    case "report_resolved":
      return {
        title: "Report resolved",
        body: `${wardLabel} marked your report as resolved.`,
      };
    case "report_comment":
      return {
        title: "New comment on your report",
        body: "Someone replied on your report. Open the app to read it.",
      };
    case "emergency_hazard":
      return {
        title: "Emergency hazard reported",
        body: "Responders have been alerted. Keep clear of the hazard. Tap to follow your report.",
      };
    case "app_update":
      return {
        title: "NagarSathi update available",
        body: "A new version is ready. Tap to see what changed.",
      };
    default:
      return {
        title: "Report update",
        body: `${wardLabel} updated your report.`,
      };
  }
}

function isValidEmail(email) {
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(String(email || "").trim());
}

// Same rule as the OTP worker: a signed-in citizen receives email updates when
// the Email channel is on. A missing or empty channel list keeps the legacy
// behaviour and counts as email on.
function emailEnabledForChannels(channels) {
  if (!Array.isArray(channels) || channels.length === 0) return true;
  return channels.some(
    (entry) => String(entry || "").trim().toLowerCase() === "email"
  );
}

function escapeHtml(value) {
  return String(value || "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

// Same derivation as `lib/utils/tracking_code.dart` and the OTP worker.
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

function textToBase64Url(text) {
  const bytes = new TextEncoder().encode(String(text || ""));
  let binary = "";
  for (let i = 0; i < bytes.length; i++) binary += String.fromCharCode(bytes[i]);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

function base64UrlToText(text) {
  const normalized = String(text || "").replace(/-/g, "+").replace(/_/g, "/");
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
    ["sign"]
  );
  const signature = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(String(value || ""))
  );
  return encodeBase64Url(new Uint8Array(signature));
}

function preferenceSecret(env) {
  return String(env?.GMAIL_MAIL_SECRET || env?.OTP_PEPPER || "").trim();
}

// The unsubscribe token matches the OTP worker format, so one signed link
// style works for every NagarSathi email.
async function signPreferenceToken(env, uid) {
  const payload = {
    uid: String(uid || "").trim(),
    exp: Date.now() + 365 * 24 * 60 * 60 * 1000,
  };
  const encoded = textToBase64Url(JSON.stringify(payload));
  const secret = preferenceSecret(env);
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
  const secret = preferenceSecret(env);
  if (!secret) return "";
  const expected = await hmacSha256Base64Url(secret, encoded);
  if (signature !== expected) return "";
  try {
    const payload = JSON.parse(base64UrlToText(encoded));
    if (Number(payload?.exp || 0) < Date.now()) return "";
    return String(payload?.uid || "").trim();
  } catch {
    return "";
  }
}

async function unsubscribeLink(env, request, uid) {
  let origin = "";
  try {
    origin = new URL(request.url).origin;
  } catch {
    origin = "";
  }
  const base = origin || "https://nagarsathi-push.sohailk2064.workers.dev";
  const token = await signPreferenceToken(env, uid);
  return `${base}/email-preferences?token=${encodeURIComponent(token)}&action=unsubscribe`;
}

function buildEmailMessage({
  reportId,
  title,
  bodyText,
  trackingLink,
  unsubscribeUrl,
}) {
  const trackingCode = reportId ? trackingCodeFor(reportId) : "";
  const subject = trackingCode
    ? `Report ${trackingCode}: ${title}`
    : `NagarSathi · ${title}`;
  const text = [
    trackingCode
      ? `Your report ${trackingCode} has an update.`
      : "You have a NagarSathi update.",
    "",
    title,
    bodyText,
    trackingLink ? `Track your report: ${trackingLink}` : "",
    "",
    `Manage email preferences or unsubscribe: ${unsubscribeUrl}`,
  ]
    .filter((line) => line !== "")
    .join("\n");
  const html = `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>${escapeHtml(subject)}</title>
</head>
<body style="margin:0;padding:0;background:#F2F9EB;font-family:Arial,Helvetica,sans-serif;color:#12321F;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#F2F9EB;">
<tr><td align="center" style="padding:24px;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:560px;background:#ffffff;border:1px solid #DCEAD0;border-radius:22px;">
<tr><td style="padding:24px;">
<p style="margin:0 0 12px;font-size:12px;font-weight:800;text-transform:uppercase;letter-spacing:.9px;color:#7C8E84;">NagarSathi report update</p>
${
  trackingCode
    ? `<h1 style="margin:0 0 12px;font-size:22px;line-height:1.28;font-weight:800;color:#12321F;">Report ${escapeHtml(
        trackingCode
      )}</h1>`
    : ""
}
<h2 style="margin:0 0 12px;font-size:17px;line-height:1.35;font-weight:800;color:#12321F;">${escapeHtml(
    title
  )}</h2>
<p style="margin:0 0 16px;font-size:15px;line-height:1.6;color:#1B3B28;">${escapeHtml(
    bodyText
  )}</p>
${
  trackingLink
    ? `<p style="margin:0 0 18px;font-size:14px;line-height:1.5;"><a href="${escapeHtml(
        trackingLink
      )}" style="color:#14472A;font-weight:800;word-break:break-all;">${escapeHtml(
        trackingLink
      )}</a></p>`
    : ""
}
<p style="margin:0;font-size:12px;line-height:1.5;color:#5B7166;">Manage email preferences or <a href="${escapeHtml(
    unsubscribeUrl
  )}" style="color:#14472A;">unsubscribe</a>.</p>
</td></tr>
</table>
</td></tr>
</table>
</body>
</html>`;
  return { subject, text, html };
}

// ---------------------------------------------------------------------------
// Delivery
// ---------------------------------------------------------------------------

async function sendFcm(message, tokens, token) {
  const invalid = [];
  let delivered = 0;

  await Promise.all(
    tokens.map(async (deviceToken) => {
      const response = await fetch(
        `https://fcm.googleapis.com/v1/projects/${FIREBASE_PROJECT_ID}/messages:send`,
        {
          method: "POST",
          headers: {
            Authorization: `Bearer ${token}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({
            message: {
              token: deviceToken,
              data: message,
              android: { priority: "high" },
            },
          }),
        }
      );
      if (response.ok) {
        delivered += 1;
        return;
      }
      const detail = await response.text().catch(() => "");
      if (response.status === 404 || detail.includes("UNREGISTERED")) {
        invalid.push(deviceToken);
      }
    })
  );

  return { delivered, invalid };
}

async function sendAppsScriptEmail(env, { to, subject, text, html }) {
  if (!isValidEmail(to)) {
    return { ok: false, error: "Invalid recipient." };
  }

  const endpoint = String(env.GMAIL_MAIL_ENDPOINT || "").trim();
  const secret = String(env.GMAIL_MAIL_SECRET || "").trim();
  if (endpoint && secret) {
    try {
      const response = await fetch(endpoint, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ apiKey: secret, to, subject, text, html }),
      });
      if (!response.ok) {
        const detail = await response.text().catch(() => "");
        return {
          ok: false,
          error: "The email could not be sent.",
          detail,
        };
      }
      // Same contract as the OTP worker: Apps Script answers HTTP 200 with
      // `{ error }` on a rejected key or recipient, so only `sent: true`
      // means the message was handed to Gmail.
      const payload = await response.json().catch(() => null);
      if (!payload || payload.sent !== true) {
        return {
          ok: false,
          error: payload?.error || "The email could not be sent.",
        };
      }
      return { ok: true };
    } catch (error) {
      return { ok: false, error: String(error?.message || error) };
    }
  }

  // Second option: Resend, when an API key is configured instead.
  const resendKey = String(env.RESEND_API_KEY || "").trim();
  if (!resendKey) {
    return { ok: false, skipped: true, error: "Email settings are missing." };
  }
  const from = String(
    env.RESEND_FROM_EMAIL || "NagarSathi <onboarding@resend.dev>"
  ).trim();
  try {
    const response = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${resendKey}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ from, to: [to], subject, text, html }),
    });
    const payload = await response.json().catch(() => null);
    if (!response.ok || typeof payload?.id !== "string") {
      return {
        ok: false,
        error: payload?.message || payload?.error || "The email could not be sent.",
      };
    }
    return { ok: true };
  } catch (error) {
    return { ok: false, error: String(error?.message || error) };
  }
}

// ---------------------------------------------------------------------------
// Handler
// ---------------------------------------------------------------------------

async function handleNotify(request, env) {
  const authHeader = request.headers.get("Authorization") || "";
  const idToken = authHeader.startsWith("Bearer ")
    ? authHeader.slice(7).trim()
    : "";
  if (!idToken) return json({ error: "Missing token." }, 401);

  let callerUid;
  try {
    callerUid = await verifyFirebaseIdToken(idToken);
  } catch (error) {
    return json({ error: `Unauthorized: ${error.message}` }, 401);
  }

  let body;
  try {
    body = await request.json();
  } catch {
    return json({ error: "Invalid JSON body." }, 400);
  }

  const event = String(body?.event || "").trim();
  if (!EVENTS.has(event)) {
    return json({ error: "Unknown event." }, 400);
  }

  const toUid = String(body?.toUid || callerUid).trim();
  const reportId = String(body?.reportId || "").trim();
  if (!toUid) return json({ error: "Missing target." }, 400);

  const accessToken = await getAccessToken(env);

  if (toUid !== callerUid) {
    const allowed = await canNotifyOtherCitizens(callerUid, accessToken);
    if (!allowed) {
      return json({ error: "Not allowed to notify another citizen." }, 403);
    }
  }

  const userDoc = await getDocument("users", toUid, accessToken);
  if (!userDoc?.fields) return json({ error: "Citizen not found." }, 404);

  const fields = userDoc.fields;
  const channels = arrayField(fields, "notificationChannels");
  const tokens = arrayField(fields, "fcmTokens");
  const email = stringField(fields, "email");

  let report = null;
  if (event !== "app_update" && reportId) {
    try {
      const reportDoc = await getDocument("reports", reportId, accessToken);
      const reportFields = reportDoc?.fields;
      const wardValue = reportFields?.ward;
      report = {
        ward:
          typeof wardValue?.integerValue === "string"
            ? Number(wardValue.integerValue)
            : wardValue?.integerValue ?? null,
        title: stringField(reportFields, "title"),
        updatedAt: timestampField(reportFields, "updatedAt"),
      };
    } catch {
      report = null;
    }
  }

  const copy = reportCopy(event, report);
  const title = String(body?.title || copy.title).slice(0, 120);
  const bodyText = String(body?.body || copy.body).slice(0, 400);
  const version = String(body?.version || "").trim();

  // One dedupe id per report event. The app may pass a stable dedupeKey; when
  // it does not, the report's stored update time makes each change distinct.
  // An older app sends no key for a citizen comment and the report's update
  // time does not move on a comment, so that event skips dedupe instead of
  // dropping a second comment.
  const providedKey = String(body?.dedupeKey || "").trim().slice(0, 200);
  const hasReportStamp = Boolean(reportId && report?.updatedAt);
  const baseKey = providedKey
    ? providedKey
    : hasReportStamp
      ? `${event}_${reportId}_${report.updatedAt}`
      : `${event}_${reportId}_${title}_${bodyText}`;
  const useDedupe =
    Boolean(providedKey) || (hasReportStamp && event !== "report_comment");
  const dedupeId = useDedupe ? await sha256Hex(`${toUid}|${baseKey}`) : "";
  if (dedupeId && (await eventAlreadyDelivered(dedupeId, accessToken))) {
    return json({
      ok: true,
      duplicate: true,
      pushed: 0,
      emailed: false,
      email: { state: "duplicate", sent: false },
      pushEnabled: channels.includes("push"),
    });
  }

  // US-38: `emergency_hazard` is the citizen's confirmation event. The
  // responder alarm uses the same event name on the central worker, so this
  // confirmation is sent as a normal report_submitted notification. Sending
  // `emergency_hazard` here would make the citizen's phone play the responder
  // siren and open the responder modal.
  const data = {
    type: event === "emergency_hazard" ? "report_submitted" : event,
    title,
    body: bodyText,
    createdAt: new Date().toISOString(),
    ...(reportId ? { reportId } : {}),
    ...(version ? { version } : {}),
  };

  const fcm = await sendFcm(data, tokens, accessToken);
  if (fcm.invalid.length) {
    const remaining = tokens.filter((t) => !fcm.invalid.includes(t));
    await patchTokens(toUid, remaining, accessToken).catch(() => false);
  }

  // Push off still gets a silent data message, so the bell fills. Email follows
  // the same Gmail Apps Script path and preference rule as the OTP worker.
  let emailResult = { state: "skipped", sent: false };
  if (!emailEnabledForChannels(channels)) {
    emailResult = { state: "disabled", sent: false };
  } else if (!isValidEmail(email)) {
    emailResult = { state: "no-recipient", sent: false };
  } else {
    const trackingLink = reportId
      ? `${REPORT_TRACKING_BASE}/r/${encodeURIComponent(reportId)}`
      : "";
    const manageUrl = await unsubscribeLink(env, request, toUid);
    const content = buildEmailMessage({
      reportId,
      title,
      bodyText,
      trackingLink,
      unsubscribeUrl: manageUrl,
    });
    const sent = await sendAppsScriptEmail(env, {
      to: String(email).trim(),
      subject: content.subject,
      text: content.text,
      html: content.html,
    });
    emailResult = sent.ok
      ? { state: "sent", sent: true }
      : { state: "failed", sent: false, error: sent.error || null };
  }

  if (dedupeId) {
    await markEventDelivered(dedupeId, { event, reportId, toUid }, accessToken);
  }

  return json({
    ok: true,
    duplicate: false,
    pushed: fcm.delivered,
    emailed: emailResult.sent,
    email: emailResult,
    pushEnabled: channels.includes("push"),
  });
}

// Staff records live in `ward_officers`. Only an active ward staff account
// (or super admin) may notify another citizen about a report.
async function canNotifyOtherCitizens(uid, accessToken) {
  try {
    const officerDoc = await getDocument("ward_officers", uid, accessToken);
    const fields = officerDoc?.fields;
    if (fields) {
      const active =
        fields.status?.stringValue === "active" ||
        fields.active?.booleanValue === true;
      const role = stringField(fields, "role");
      if (
        active &&
        (!role || role === "staff" || role === "admin" || role === "super_admin")
      ) {
        return true;
      }
    }
  } catch {
    // Not an active staff account.
  }
  return false;
}

function htmlResponse(html, status = 200) {
  return new Response(String(html || ""), {
    status,
    headers: { "Content-Type": "text/html; charset=utf-8" },
  });
}

async function handleEmailPreferences(request, env) {
  const url = new URL(request.url);
  let token = String(url.searchParams.get("token") || "").trim();
  if (!token && request.method === "POST") {
    let body = null;
    try {
      body = await request.json();
    } catch {
      body = null;
    }
    token = String(body?.token || "").trim();
  }

  const uid = await verifyPreferenceToken(env, token);
  if (!uid) {
    return htmlResponse(
      "<h1>Email preferences</h1><p>This link is invalid or has expired.</p>",
      400
    );
  }

  const tokenAccess = await getAccessToken(env);
  const userDoc = await getDocument("users", uid, tokenAccess);
  if (!userDoc?.fields) {
    return htmlResponse(
      "<h1>Email preferences</h1><p>This link is invalid or has expired.</p>",
      400
    );
  }

  const existing = arrayField(userDoc.fields, "notificationChannels");
  const updated = existing
    .map((value) => String(value || "").trim().toLowerCase())
    .filter((value) => value && value !== "email");
  if (!updated.includes("push")) updated.push("push");

  const response = await fetch(
    `${FIRESTORE_ROOT}/users/${encodeURIComponent(uid)}` +
      `?updateMask.fieldPaths=notificationChannels`,
    {
      method: "PATCH",
      headers: {
        Authorization: `Bearer ${tokenAccess}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        fields: {
          notificationChannels: {
            arrayValue: {
              values: updated.map((value) => ({ stringValue: value })),
            },
          },
        },
      }),
    }
  ).catch(() => null);
  if (!response || !response.ok) {
    return json({ error: "Could not update email preferences." }, 502);
  }

  return htmlResponse(
    "<h1>Email preferences updated</h1>" +
      "<p>Email updates for your reports are now turned off. " +
      "Push notifications remain on.</p>"
  );
}

// ---------------------------------------------------------------------------
// GitHub release broadcast
// ---------------------------------------------------------------------------

const RELEASE_REPO = "SohailDev7/Project-Nagarsathi";
const UPDATES_TOPIC = "app_updates";
const RELEASE_WEBHOOK_SECRET_NAME = "RELEASE_WEBHOOK_SECRET";

function hexFromBytes(bytes) {
  return Array.from(bytes)
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

function timingSafeEqual(a, b) {
  if (typeof a !== "string" || typeof b !== "string" || a.length !== b.length) {
    return false;
  }
  let diff = 0;
  for (let i = 0; i < a.length; i += 1) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

async function verifyGitHubSignature(secret, rawBody, header) {
  const value = String(header || "").trim();
  if (!value.startsWith("sha256=")) return false;
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(String(secret)),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"]
  );
  const signature = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(rawBody)
  );
  return timingSafeEqual(
    value.slice("sha256=".length).toLowerCase(),
    hexFromBytes(new Uint8Array(signature))
  );
}

function releaseVersionFromTag(tag) {
  const raw = String(tag || "").trim();
  const match = raw.match(
    /^v?(\d+\.\d+\.\d+(?:\+\d+)?)(?:[-+]priority)?$/i
  );
  return match ? match[1] : "";
}

function releaseSummary(notes) {
  const lines = String(notes || "")
    .replace(/\r\n?/g, "\n")
    .split("\n");
  for (const line of lines) {
    const cleaned = line
      .replace(/^#+\s*/, "")
      .replace(/^[-*\u2022]\s*/, "")
      .replaceAll("**", "")
      .replaceAll("__", "")
      .replaceAll("`", "")
      .trim();
    if (!cleaned) continue;
    const lower = cleaned.toLowerCase().replace(/[:\s]+$/, "");
    if (
      /^(what[\u2019']?s new|whats new|highlights|downloads?|builds?|installation|install|notes)$/.test(
        lower
      )
    ) {
      continue;
    }
    if (/^nagarsathi\s+v\d/i.test(cleaned)) continue;
    return cleaned.slice(0, 160);
  }
  return "";
}

async function sendReleaseTopicMessage(data, accessToken) {
  const response = await fetch(
    `https://fcm.googleapis.com/v1/projects/${FIREBASE_PROJECT_ID}/messages:send`,
    {
      method: "POST",
      headers: {
        Authorization: `Bearer ${accessToken}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        message: {
          topic: UPDATES_TOPIC,
          data,
          android: { priority: "high" },
        },
      }),
    }
  );
  if (!response.ok) {
    const detail = await response.text().catch(() => "");
    throw new Error(`FCM topic send failed (${response.status}): ${detail}`);
  }
}

async function handleReleaseWebhook(request, env) {
  const secret = String(env?.[RELEASE_WEBHOOK_SECRET_NAME] || "").trim();
  if (!secret) {
    return json({ error: "Release webhook secret is not configured." }, 503);
  }

  const rawBody = await request.text();
  const valid = await verifyGitHubSignature(
    secret,
    rawBody,
    request.headers.get("X-Hub-Signature-256")
  );
  if (!valid) return json({ error: "Invalid signature." }, 401);

  let body;
  try {
    body = JSON.parse(rawBody);
  } catch {
    return json({ error: "Invalid JSON body." }, 400);
  }

  const repository = String(body?.repository || "").trim();
  if (repository && repository !== RELEASE_REPO) {
    return json({ ok: true, skipped: "repository" });
  }
  const action = String(body?.action || "published").trim().toLowerCase();
  if (!["published", "released", "edited"].includes(action)) {
    return json({ ok: true, skipped: "action" });
  }
  if (body?.draft === true || body?.prerelease === true) {
    return json({ ok: true, skipped: "draft-or-prerelease" });
  }

  const tag = String(body?.tag_name || "").trim();
  const version = releaseVersionFromTag(tag);
  if (!version) return json({ ok: true, skipped: "tag" });

  const accessToken = await getAccessToken(env);
  const dedupeId = `release_${tag.replace(/[^A-Za-z0-9_.-]/g, "_")}`;
  if (await eventAlreadyDelivered(dedupeId, accessToken)) {
    return json({ ok: true, tag, duplicate: true, sent: false });
  }

  const summary = releaseSummary(body?.body);
  const title = `NagarSathi v${version} is available`;
  const message = summary
    ? `${summary} \u2014 Tap to update NagarSathi.`
    : "A new version is ready on GitHub Releases. Tap to update.";
  const data = {
    type: "github_release",
    tag,
    version,
    title,
    body: message,
    notes: summary || message,
    html_url: String(body?.html_url || ""),
  };

  await sendReleaseTopicMessage(data, accessToken);
  await markEventDelivered(
    dedupeId,
    { event: "app_update", reportId: tag, toUid: "broadcast" },
    accessToken
  );
  return json({ ok: true, tag, duplicate: false, sent: true });
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: corsHeaders });
    }
    if (request.method === "GET" && url.pathname === "/health") {
      return json({ ok: true, project: FIREBASE_PROJECT_ID });
    }
    if (request.method === "POST" && url.pathname === "/release-webhook") {
      try {
        return await handleReleaseWebhook(request, env);
      } catch (error) {
        return json({ error: String(error?.message || error) }, 500);
      }
    }
    if (request.method === "POST" && url.pathname === "/notify") {
      try {
        return await handleNotify(request, env);
      } catch (error) {
        return json({ error: String(error?.message || error) }, 500);
      }
    }
    if (
      (request.method === "GET" || request.method === "POST") &&
      (url.pathname === "/email-preferences" ||
        url.pathname === "/unsubscribe-email")
    ) {
      try {
        return await handleEmailPreferences(request, env);
      } catch {
        return json({ error: "Could not update email preferences." }, 500);
      }
    }
    return json({ error: "Not found." }, 404);
  },
};
