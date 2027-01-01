// NagarSathi central worker (`workers/central-worker`, deployed as
// `nagarsathi-central`).
//
// This is the central backend for the app and the other workers. It owns the
// Firebase service account (Firestore reads/writes and Auth admin), Gmail mail
// delivery, push/FCM helpers, AI photo classify, report lifecycle, data export,
// staff/citizen admin and report moderation. Other workers should reuse these
// facilities through this worker instead of keeping duplicate Firebase or
// Gmail secrets.
//
// The email OTP sign-in flow also lives here, so file names, endpoint paths and
// the D1 database still say "otp" / "OTP_PEPPER" for compatibility.

import {
  createCitizenDeletionHandlers,
  createD1Jobs,
} from "./citizen_deletion.js";
import {
  DELIVERY_SLA_MINUTES,
  EXPORT_EXPIRY_MS,
  EXPORT_RATE_WINDOW_MS,
  MAX_EXPORTS_PER_HOUR,
  base64DecodeBytes,
  base64EncodeBytes,
  base64UrlEncodeBytes,
  buildExportEmail,
  buildExportJson,
  buildExportPackageZip,
  buildExportPdf,
  decryptDownloadToken,
  decryptExportBundle,
  encryptDownloadToken,
  encryptExportBundle,
  fetchUserExportData,
} from "./export.js";
import { createIssueClassifyHandlers } from "./ai_classify.js";
import { createReportEditHandlers } from "./report_edits.js";
import { createAnonymousIdentityHandlers } from "./anonymous_identity.js";
import { createReportStatusHandlers } from "./report_status.js";
import { createReportUpvoteHandlers } from "./report_upvotes.js";
import { createReportWatcherHandlers } from "./report_watchers.js";
import { createMediaCleanupHandlers } from "./media_cleanup.js";
import { createFeedAdminHandlers } from "./feed_admin.js";
import { createModerationHandlers } from "./moderation.js";
import { createCitizenAdminHandlers } from "./citizen_admin.js";

const OTP_TTL_MS = 5 * 60 * 1000;
const RESEND_WINDOW_MS = 60 * 60 * 1000;
const MAX_RESENDS = 6;
const MAX_ATTEMPTS = 6;

const textEncoder = new TextEncoder();
const textDecoder = new TextDecoder();

function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Access-Control-Allow-Origin": "*",
      "Access-Control-Allow-Headers": "Content-Type, Authorization",
      "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
    },
  });
}

function isValidEmail(email) {
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email);
}

function base64UrlEncode(value) {
  const bytes = new TextEncoder().encode(value);
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary)
    .replaceAll("+", "-")
    .replaceAll("/", "_")
    .replaceAll("=", "");
}

async function sha256(value) {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(value),
  );
  return Array.from(new Uint8Array(digest))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

async function hmacSha256(secret, value) {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(value),
  );
  return Array.from(new Uint8Array(signature))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

async function parseJson(request) {
  try {
    return await request.json();
  } catch {
    return null;
  }
}

// ─── Firebase custom tokens ───────────────────────────────────────────────
//
// A verified code alone cannot start a Firebase session. After the code checks
// out we mint a Firebase custom token, which the app exchanges with
// `signInWithCustomToken` to become a real signed-in user.
//
// This needs a service account: Firebase console → Project settings →
// Service accounts → Generate new private key, then store the JSON as the
// FIREBASE_SERVICE_ACCOUNT secret (`wrangler secret put FIREBASE_SERVICE_ACCOUNT`).
// Without it the worker still verifies codes, it just cannot sign anyone in.

const IDENTITY_TOOLKIT_AUDIENCE =
  "https://identitytoolkit.googleapis.com/google.identity.identitytoolkit.v1.IdentityToolkit";
const GOOGLE_TOKEN_URL = "https://oauth2.googleapis.com/token";
const GOOGLE_SCOPE =
  "https://www.googleapis.com/auth/identitytoolkit https://www.googleapis.com/auth/cloud-platform";
// FCM HTTP v1 accepts only this scope, so it needs its own token.
const FCM_SCOPE = "https://www.googleapis.com/auth/firebase.messaging";

let serviceAccountCache = null;
let privateKeyCache = null;
let accessTokenCache = null;
let accessTokenExpiry = 0;
let fcmTokenCache = null;
let fcmTokenExpiry = 0;

function readServiceAccount(env) {
  if (serviceAccountCache) return serviceAccountCache;

  let account = null;
  if (env.FIREBASE_SERVICE_ACCOUNT) {
    try {
      account = JSON.parse(env.FIREBASE_SERVICE_ACCOUNT);
    } catch {
      account = null;
    }
  } else if (env.FIREBASE_CLIENT_EMAIL && env.FIREBASE_PRIVATE_KEY) {
    account = {
      client_email: env.FIREBASE_CLIENT_EMAIL,
      private_key: env.FIREBASE_PRIVATE_KEY,
      project_id: env.FIREBASE_PROJECT_ID,
    };
  }

  if (!account || !account.client_email || !account.private_key) return null;
  if (!account.project_id && env.FIREBASE_PROJECT_ID) {
    account.project_id = env.FIREBASE_PROJECT_ID;
  }

  serviceAccountCache = account;
  return account;
}

async function loadPrivateKey(pem) {
  if (privateKeyCache) return privateKeyCache;

  // Secrets pasted through the dashboard often keep literal "\n" escapes.
  const normalized = String(pem).replaceAll("\\n", "\n");
  const body = normalized
    .replace(/-----BEGIN [^-]+-----/g, "")
    .replace(/-----END [^-]+-----/g, "")
    .replace(/\s+/g, "");

  const binary = atob(body);
  const bytes = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index += 1) {
    bytes[index] = binary.charCodeAt(index);
  }

  privateKeyCache = await crypto.subtle.importKey(
    "pkcs8",
    bytes,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  return privateKeyCache;
}

async function signServiceJwt(account, claims) {
  const header = base64UrlEncode(
    JSON.stringify({ alg: "RS256", typ: "JWT" }),
  );
  const payload = base64UrlEncode(JSON.stringify(claims));
  const unsigned = `${header}.${payload}`;
  const key = await loadPrivateKey(account.private_key);
  const signature = await crypto.subtle.sign(
    { name: "RSASSA-PKCS1-v1_5" },
    key,
    new TextEncoder().encode(unsigned),
  );
  return `${unsigned}.${base64UrlEncodeBytes(new Uint8Array(signature))}`;
}

async function getGoogleAccessToken(env) {
  const now = Math.floor(Date.now() / 1000);
  if (accessTokenCache && accessTokenExpiry > now + 60) {
    return accessTokenCache;
  }

  const account = readServiceAccount(env);
  if (!account) return null;

  const assertion = await signServiceJwt(account, {
    iss: account.client_email,
    scope: GOOGLE_SCOPE,
    aud: GOOGLE_TOKEN_URL,
    iat: now,
    exp: now + 3600,
  });

  const response = await fetch(GOOGLE_TOKEN_URL, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  if (!response.ok) return null;

  const payload = await response.json().catch(() => null);
  if (!payload || !payload.access_token) return null;

  accessTokenCache = payload.access_token;
  accessTokenExpiry = now + Number(payload.expires_in || 3600);
  return accessTokenCache;
}

/// Access token for FCM HTTP v1. Same service account, different scope, kept
/// in its own cache so the Firestore token is not replaced.
///
/// `forceRefresh` drops the cache first, used once after FCM rejects a token.
async function getMessagingAccessToken(env, forceRefresh = false) {
  const now = Math.floor(Date.now() / 1000);
  if (forceRefresh) {
    fcmTokenCache = null;
    fcmTokenExpiry = 0;
  }
  if (fcmTokenCache && fcmTokenExpiry > now + 60) return fcmTokenCache;

  const account = readServiceAccount(env);
  if (!account) return null;

  const assertion = await signServiceJwt(account, {
    iss: account.client_email,
    scope: FCM_SCOPE,
    aud: GOOGLE_TOKEN_URL,
    iat: now,
    exp: now + 3600,
  });

  const response = await fetch(GOOGLE_TOKEN_URL, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  if (!response.ok) return null;

  const payload = await response.json().catch(() => null);
  if (!payload || !payload.access_token) return null;

  fcmTokenCache = payload.access_token;
  fcmTokenExpiry = now + Number(payload.expires_in || 3600);
  return fcmTokenCache;
}

/// Returns the Firebase Auth uid that already owns [email], or `null`.
///
/// Deliberately never creates accounts: sign-up verification runs through the
/// same endpoint and then calls `createUserWithEmailAndPassword`, so creating a
/// passwordless user here would make sign-up fail with `email-already-in-use`.
async function findFirebaseUser(env, accessToken, email) {
  const account = readServiceAccount(env);
  if (!account || !account.project_id) return null;

  const lookup = await fetch(
    `https://identitytoolkit.googleapis.com/v1/projects/${account.project_id}/accounts:lookup`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${accessToken}`,
      },
      body: JSON.stringify({ email: [email] }),
    },
  );
  if (!lookup.ok) return null;

  const payload = await lookup.json().catch(() => null);
  const user = Array.isArray(payload?.users) ? payload.users[0] : null;
  return user?.localId || null;
}

async function createFirebaseCustomToken(env, uid) {
  const account = readServiceAccount(env);
  if (!account) return null;

  const now = Math.floor(Date.now() / 1000);
  return signServiceJwt(account, {
    iss: account.client_email,
    sub: account.client_email,
    aud: IDENTITY_TOOLKIT_AUDIENCE,
    iat: now,
    exp: now + 3600,
    uid,
  });
}

async function mintFirebaseToken(env, email) {
  try {
    const accessToken = await getGoogleAccessToken(env);
    if (!accessToken) return { token: null, reason: "not-configured" };

    const uid = await findFirebaseUser(env, accessToken, email);
    if (!uid) return { token: null, reason: "user-not-found" };

    const token = await createFirebaseCustomToken(env, uid);
    return { token, reason: token ? null : "not-configured" };
  } catch {
    return { token: null, reason: "error" };
  }
}

async function sendMail(env, { to, subject, text, html }) {
  const mailResponse = await fetch(env.GMAIL_MAIL_ENDPOINT, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      apiKey: env.GMAIL_MAIL_SECRET,
      to,
      subject,
      text,
      html,
    }),
  });

  if (!mailResponse.ok) {
    const detail = await mailResponse.text();
    return {
      ok: false,
      error: "The email could not be sent.",
      detail,
      httpStatus: mailResponse.status,
      sent: false,
    };
  }

  const mailPayload = await mailResponse.json().catch(() => null);
  if (!mailPayload || mailPayload.sent !== true) {
    return {
      ok: false,
      error: mailPayload?.error || "The email could not be sent.",
      httpStatus: mailResponse.status,
      sent: false,
    };
  }
  return { ok: true, httpStatus: mailResponse.status, sent: true };
}

async function verifyFirebaseIdToken(env, idToken) {
  const account = readServiceAccount(env);
  if (!account || !account.project_id) {
    return { error: "Firebase service account is not configured.", status: 500 };
  }

  const accessToken = await getGoogleAccessToken(env);
  if (!accessToken) {
    return { error: "Could not authenticate with Firebase.", status: 500 };
  }

  const lookup = await fetch(
    `https://identitytoolkit.googleapis.com/v1/projects/${account.project_id}/accounts:lookup`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${accessToken}`,
      },
      body: JSON.stringify({ idToken }),
    },
  );
  if (!lookup.ok) {
    return { error: "Sign in again to request your data export.", status: 401 };
  }

  const payload = await lookup.json().catch(() => null);
  const user = Array.isArray(payload?.users) ? payload.users[0] : null;
  if (!user || !user.localId) {
    return { error: "Sign in again to request your data export.", status: 401 };
  }

  return {
    projectId: account.project_id,
    accessToken,
    user: {
      uid: user.localId,
      email: user.email ? String(user.email).trim().toLowerCase() : null,
      emailVerified: Boolean(user.emailVerified),
      displayName: user.displayName || null,
      phoneNumber: user.phoneNumber || null,
      createdAt: user.createdAt
        ? new Date(Number(user.createdAt)).toISOString()
        : null,
    },
  };
}

function getExportSecret(env) {
  return env.EXPORT_ENCRYPTION_KEY || env.OTP_PEPPER || "";
}

const EXPORT_ORIGIN_FALLBACK =
  "https://nagarsathi-central.sohailk2064.workers.dev";
let dataExportTableReady = false;

/**
 * Creates the export table on first use. A database that predates the export
 * feature must never surface as an uncaught worker exception (Cloudflare would
 * answer with an HTML 500 that the app cannot parse).
 */
async function ensureDataExportTable(env) {
  if (dataExportTableReady || !env?.DB) return;
  await env.DB.prepare(`
    CREATE TABLE IF NOT EXISTS data_exports (
      export_id TEXT PRIMARY KEY,
      user_id TEXT NOT NULL,
      email_hash TEXT NOT NULL,
      recipient_email TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'ready',
      encrypted_payload TEXT NOT NULL,
      payload_iv TEXT NOT NULL,
      report_count INTEGER NOT NULL DEFAULT 0,
      comment_count INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL,
      expires_at INTEGER NOT NULL,
      delivered_at INTEGER
    )
  `)
    .run()
    .catch(() => {});
  await env.DB.prepare(
    "CREATE INDEX IF NOT EXISTS idx_data_exports_expiry ON data_exports(expires_at)",
  )
    .run()
    .catch(() => {});
  await env.DB.prepare(
    "CREATE INDEX IF NOT EXISTS idx_data_exports_user ON data_exports(user_id, created_at)",
  )
    .run()
    .catch(() => {});
  dataExportTableReady = true;
}

/**
 * Emails any export package whose request handler could not reach the mail
 * service. The 5-minute cron keeps the "link within 15 minutes" promise, and
 * rows that miss the window are discarded rather than left undelivered.
 */
async function retryPendingExports(env, now = Date.now()) {
  const secret = getExportSecret(env);
  if (!env?.DB || !secret || !env.GMAIL_MAIL_ENDPOINT || !env.GMAIL_MAIL_SECRET) {
    return;
  }

  try {
    await ensureDataExportTable(env);
    const result = await env.DB.prepare(
      "SELECT export_id, user_id, email_hash, recipient_email, report_count, comment_count, created_at, expires_at FROM data_exports WHERE status = 'ready' AND delivered_at IS NULL ORDER BY created_at ASC LIMIT 10",
    ).all();
    const rows = Array.isArray(result?.results) ? result.results : [];
    const origin = env.PUBLIC_ORIGIN || EXPORT_ORIGIN_FALLBACK;

    for (const row of rows) {
      const createdAt = Number(row.created_at) || 0;
      const expiresAt = Number(row.expires_at) || 0;
      if (expiresAt <= now) {
        await env.DB.prepare("DELETE FROM data_exports WHERE export_id = ?")
          .bind(row.export_id)
          .run()
          .catch(() => {});
        continue;
      }
      if (now - createdAt < 2 * 60 * 1000) {
        // The original request may still be sending this one.
        continue;
      }
      if (now - createdAt > DELIVERY_SLA_MINUTES * 60 * 1000) {
        // The delivery window has passed; do not keep an undeliverable bundle.
        await env.DB.prepare("DELETE FROM data_exports WHERE export_id = ?")
          .bind(row.export_id)
          .run()
          .catch(() => {});
        continue;
      }

      const token = await encryptDownloadToken(secret, {
        exportId: row.export_id,
        userId: row.user_id,
        emailHash: row.email_hash,
        expiresAt,
      });
      const content = buildExportEmail({
        locale: null,
        name: null,
        downloadUrl: `${origin}/data-export/download?token=${encodeURIComponent(token)}`,
        exportId: row.export_id,
        reportCount: Number(row.report_count) || 0,
        commentCount: Number(row.comment_count) || 0,
        expiresAt,
      });
      const mailed = await sendMail(env, {
        to: row.recipient_email,
        subject: content.subject,
        text: content.text,
        html: content.html,
      }).catch(() => ({ ok: false }));
      if (mailed.ok) {
        await env.DB.prepare(
          "UPDATE data_exports SET status = 'sent', delivered_at = ? WHERE export_id = ?",
        )
          .bind(Date.now(), row.export_id)
          .run()
          .catch(() => {});
      }
    }
  } catch (error) {
    console.error("retryPendingExports failed", error);
  }
}

async function purgeExpiredRows(env, now = Date.now()) {
  try {
    await env.DB
      .prepare("DELETE FROM data_exports WHERE expires_at <= ?")
      .bind(now)
      .run();
    await env.DB
      .prepare("DELETE FROM otp_challenges WHERE expires_at <= ?")
      .bind(now - 24 * 60 * 60 * 1000)
      .run();
  } catch {
    // Best-effort cleanup; never block primary requests if tables are mid-migration.
  }
}

async function requestOtp(request, env, options = {}) {
  if (!env.GMAIL_MAIL_ENDPOINT || !env.GMAIL_MAIL_SECRET || !env.OTP_PEPPER) {
    return json({ error: "OTP email service is not configured." }, 500);
  }

  const digits = options.digits === 4 ? 4 : 6;
  const isAdmin = options.purpose === "admin";

  const body = await parseJson(request);
  const email = String(body?.email || "").trim().toLowerCase();
  if (!isValidEmail(email)) {
    return json({ error: "Enter a valid email address." }, 400);
  }

  const now = Date.now();
  const emailHash = await sha256(`${env.OTP_PEPPER}:${email}`);
  const row = await env.DB
    .prepare("SELECT * FROM otp_challenges WHERE email_hash = ?")
    .bind(emailHash)
    .first();

  let resendCount = 0;
  let windowStart = now;
  if (row) {
    const windowActive =
      Number(row.resend_window_start) + RESEND_WINDOW_MS > now;
    resendCount = windowActive ? Number(row.resend_count) : 0;
    windowStart = windowActive ? Number(row.resend_window_start) : now;
  }

  if (resendCount >= MAX_RESENDS) {
    return json(
      { error: "Too many OTP requests. Try again later." },
      429,
    );
  }

  const otp = String(
    digits === 4
      ? (crypto.getRandomValues(new Uint32Array(1))[0] % 9000) + 1000
      : (crypto.getRandomValues(new Uint32Array(1))[0] % 900000) + 100000,
  );
  const otpHash = await sha256(`${env.OTP_PEPPER}:${email}:${otp}`);

  await env.DB
    .prepare(`
      INSERT INTO otp_challenges (
        email_hash, email, otp_hash, expires_at,
        resend_window_start, resend_count, attempts,
        verified, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, 0, 0, ?)
      ON CONFLICT(email_hash) DO UPDATE SET
        email = excluded.email,
        otp_hash = excluded.otp_hash,
        expires_at = excluded.expires_at,
        resend_window_start = excluded.resend_window_start,
        resend_count = excluded.resend_count,
        attempts = 0,
        verified = 0,
        updated_at = excluded.updated_at
    `)
    .bind(
      emailHash,
      email,
      otpHash,
      now + OTP_TTL_MS,
      windowStart,
      resendCount + 1,
      now,
    )
    .run();

  const isNepali = String(body?.locale || "").toLowerCase() === "ne";
  const emailSubject = isAdmin
    ? isNepali
      ? "तपाईंको नगरसाथी एडमिन साइन-इन कोड"
      : "Your NagarSathi admin sign-in code"
    : isNepali
      ? "तपाईंको नगरसाथी प्रमाणीकरण कोड"
      : "Your NagarSathi verification code";
  const emailText = isAdmin
    ? isNepali
      ? `तपाईंको नगरसाथी एडमिन साइन-इन कोड ${otp} हो। यो ५ मिनेटमा निष्क्रिय हुनेछ।`
      : `Your NagarSathi admin sign-in code is ${otp}. It expires in 5 minutes.`
    : isNepali
      ? `तपाईंको नगरसाथी प्रमाणीकरण कोड ${otp} हो। यो ५ मिनेटमा निष्क्रिय हुनेछ।`
      : `Your NagarSathi verification code is ${otp}. It expires in 5 minutes.`;
  const emailHtml = isAdmin
    ? isNepali
      ? `<p>तपाईंको नगरसाथी एडमिन साइन-इन कोड:</p><h2>${otp}</h2><p>यो कोड ५ मिनेटमा निष्क्रिय हुनेछ।</p>`
      : `<p>Your NagarSathi admin sign-in code is:</p><h2>${otp}</h2><p>This code expires in 5 minutes.</p>`
    : isNepali
      ? `<p>तपाईंको नगरसाथी प्रमाणीकरण कोड:</p><h2>${otp}</h2><p>यो कोड ५ मिनेटमा निष्क्रिय हुनेछ।</p>`
      : `<p>Your NagarSathi verification code is:</p><h2>${otp}</h2><p>This code expires in 5 minutes.</p>`;

  const mailResult = await sendMail(env, {
    to: email,
    subject: emailSubject,
    text: emailText,
    html: emailHtml,
  });
  if (!mailResult.ok) {
    return json({
      error: "The verification email could not be sent.",
      ...(mailResult.detail ? { detail: mailResult.detail } : {}),
    }, 502);
  }

  return json({
    expiresInSeconds: OTP_TTL_MS / 1000,
    remainingResends: MAX_RESENDS - resendCount - 1,
  });
}

async function requestDataExport(request, env) {
  try {
    return await handleDataExportRequest(request, env);
  } catch (error) {
    console.error("request-data-export failed", error);
    return json(
      {
        error:
          "The data export could not be completed. Please try again in a minute.",
      },
      500,
    );
  }
}

async function handleDataExportRequest(request, env) {
  const encryptionSecret = getExportSecret(env);
  if (!env.GMAIL_MAIL_ENDPOINT || !env.GMAIL_MAIL_SECRET || !encryptionSecret) {
    return json({ error: "Data export email service is not configured." }, 500);
  }

  const authHeader = request.headers.get("Authorization") || "";
  const idToken = authHeader.startsWith("Bearer ")
    ? authHeader.slice(7).trim()
    : "";
  if (!idToken) {
    return json({ error: "Sign in to request your data export." }, 401);
  }

  const verified = await verifyFirebaseIdToken(env, idToken);
  if (verified.error) {
    return json({ error: verified.error }, verified.status || 401);
  }

  const body = (await parseJson(request)) || {};
  const now = Date.now();
  await ensureDataExportTable(env);
  await purgeExpiredRows(env, now);

  const recentCountRow = await env.DB
    .prepare(
      "SELECT COUNT(*) AS total FROM data_exports WHERE user_id = ? AND created_at > ?",
    )
    .bind(verified.user.uid, now - EXPORT_RATE_WINDOW_MS)
    .first();
  if (Number(recentCountRow?.total || 0) >= MAX_EXPORTS_PER_HOUR) {
    return json(
      { error: "Too many export requests. Please try again later." },
      429,
    );
  }

  const exportData = await fetchUserExportData(
    verified.projectId,
    verified.accessToken,
    verified.user,
    getExportSecret(env),
  );
  const recipientEmail = String(
    exportData.profile.email || verified.user.email || "",
  )
    .trim()
    .toLowerCase();
  if (!isValidEmail(recipientEmail)) {
    return json(
      { error: "A registered email address is required to receive your export." },
      400,
    );
  }

  const exportId = crypto.randomUUID();
  const requestedAt = now;
  const expiresAt = now + EXPORT_EXPIRY_MS;

  const jsonString = buildExportJson({
    exportId,
    profile: exportData.profile,
    reports: exportData.reports,
    comments: exportData.comments,
    requestedAt,
    expiresAt,
  });
  const pdfBytes = buildExportPdf({
    exportId,
    profile: exportData.profile,
    reports: exportData.reports,
    comments: exportData.comments,
    requestedAt,
    expiresAt,
  });

  // Encrypt the combined JSON + PDF payload at rest using AES-256-GCM.
  const envelopeBytes = textEncoder.encode(
    JSON.stringify({
      json: jsonString,
      pdfBase64: base64EncodeBytes(pdfBytes),
    }),
  );
  const encrypted = await encryptExportBundle(
    encryptionSecret,
    exportId,
    envelopeBytes,
  );
  const emailHash = await sha256(`${encryptionSecret}:${recipientEmail}`);

  await env.DB
    .prepare(`
      INSERT INTO data_exports (
        export_id, user_id, email_hash, recipient_email, status,
        encrypted_payload, payload_iv, report_count, comment_count,
        created_at, expires_at, delivered_at
      ) VALUES (?, ?, ?, ?, 'ready', ?, ?, ?, ?, ?, ?, NULL)
    `)
    .bind(
      exportId,
      verified.user.uid,
      emailHash,
      recipientEmail,
      encrypted.ciphertextBase64,
      encrypted.ivBase64,
      exportData.reports.length,
      exportData.comments.length,
      requestedAt,
      expiresAt,
    )
    .run();

  const downloadToken = await encryptDownloadToken(encryptionSecret, {
    exportId,
    userId: verified.user.uid,
    emailHash,
    expiresAt,
  });

  const requestUrl = new URL(request.url);
  const downloadUrl = `${requestUrl.origin}/data-export/download?token=${encodeURIComponent(downloadToken)}`;
  const emailContent = buildExportEmail({
    locale: body?.locale,
    name: exportData.profile.name,
    downloadUrl,
    exportId,
    reportCount: exportData.reports.length,
    commentCount: exportData.comments.length,
    expiresAt,
  });

  const mailResult = await sendMail(env, {
    to: recipientEmail,
    subject: emailContent.subject,
    text: emailContent.text,
    html: emailContent.html,
  });
  if (!mailResult.ok) {
    // Keep the package queued: the 5-minute cron retries delivery so the link
    // still reaches the inbox inside the 15-minute promise.
    return json(
      {
        exportId,
        status: "processing",
        email: recipientEmail,
        formats: ["json", "pdf"],
        reportCount: exportData.reports.length,
        commentCount: exportData.comments.length,
        requestedAt,
        expiresAt,
        deliverySlaMinutes: DELIVERY_SLA_MINUTES,
      },
      202,
    );
  }

  const deliveredAt = Date.now();
  await env.DB
    .prepare("UPDATE data_exports SET status = 'sent', delivered_at = ? WHERE export_id = ?")
    .bind(deliveredAt, exportId)
    .run();

  return json({
    exportId,
    status: "sent",
    email: recipientEmail,
    formats: ["json", "pdf"],
    reportCount: exportData.reports.length,
    commentCount: exportData.comments.length,
    requestedAt,
    expiresAt,
    deliveredAt,
    expiresInSeconds: EXPORT_EXPIRY_MS / 1000,
    deliverySlaMinutes: DELIVERY_SLA_MINUTES,
  });
}

async function downloadDataExport(request, env) {
  const encryptionSecret = getExportSecret(env);
  if (!encryptionSecret) {
    return json({ error: "Data export service is not configured." }, 500);
  }

  await ensureDataExportTable(env);

  const url = new URL(request.url);
  const token = String(url.searchParams.get("token") || "").trim();
  const format = String(url.searchParams.get("format") || "zip").toLowerCase();

  if (!token) {
    return json({ error: "Missing export download token." }, 400);
  }

  const tokenPayload = await decryptDownloadToken(encryptionSecret, token);
  if (!tokenPayload || !tokenPayload.exportId || !tokenPayload.userId) {
    return json({ error: "This download link is invalid." }, 403);
  }

  const now = Date.now();
  if (Number(tokenPayload.expiresAt || 0) <= now) {
    await env.DB
      .prepare("DELETE FROM data_exports WHERE export_id = ?")
      .bind(tokenPayload.exportId)
      .run()
      .catch(() => {});
    return json(
      {
        error:
          "This export download link has expired after 48 hours. Request a new export in Privacy settings.",
      },
      410,
    );
  }

  const row = await env.DB
    .prepare("SELECT * FROM data_exports WHERE export_id = ?")
    .bind(tokenPayload.exportId)
    .first();

  if (!row) {
    return json(
      { error: "This export is no longer available or has expired." },
      410,
    );
  }

  if (Number(row.expires_at) <= now) {
    await env.DB
      .prepare("DELETE FROM data_exports WHERE export_id = ?")
      .bind(row.export_id)
      .run()
      .catch(() => {});
    return json(
      {
        error:
          "This export download link has expired after 48 hours. Request a new export in Privacy settings.",
      },
      410,
    );
  }

  if (
    row.user_id !== tokenPayload.userId ||
    row.email_hash !== tokenPayload.emailHash
  ) {
    return json({ error: "This download link is invalid." }, 403);
  }

  let envelope;
  try {
    const plainBytes = await decryptExportBundle(
      encryptionSecret,
      row.export_id,
      row.payload_iv,
      row.encrypted_payload,
    );
    envelope = JSON.parse(textDecoder.decode(plainBytes));
  } catch {
    return json({ error: "Could not decrypt export package." }, 500);
  }

  const shortId = String(row.export_id).slice(0, 8);
  const commonHeaders = {
    "Cache-Control": "no-store, no-cache, must-revalidate, private",
    "X-Content-Type-Options": "nosniff",
  };

  if (format === "json") {
    return new Response(envelope.json, {
      status: 200,
      headers: {
        ...commonHeaders,
        "Content-Type": "application/json; charset=utf-8",
        "Content-Disposition": `attachment; filename="nagarsathi-data-export-${shortId}.json"`,
      },
    });
  }

  const pdfBytes = base64DecodeBytes(envelope.pdfBase64);
  if (format === "pdf") {
    return new Response(pdfBytes, {
      status: 200,
      headers: {
        ...commonHeaders,
        "Content-Type": "application/pdf",
        "Content-Disposition": `attachment; filename="nagarsathi-data-export-${shortId}.pdf"`,
      },
    });
  }

  const zipBytes = buildExportPackageZip({
    exportId: row.export_id,
    jsonString: envelope.json,
    pdfBytes,
    requestedAt: Number(row.created_at),
    expiresAt: Number(row.expires_at),
  });

  return new Response(zipBytes, {
    status: 200,
    headers: {
      ...commonHeaders,
      "Content-Type": "application/zip",
      "Content-Disposition": `attachment; filename="nagarsathi-data-export-${shortId}.zip"`,
    },
  });
}

async function verifyOtp(request, env, options = {}) {
  if (!env.OTP_PEPPER) {
    return json({ error: "OTP service is not configured." }, 500);
  }

  const digits = options.digits === 4 ? 4 : 6;
  const body = await parseJson(request);
  const email = String(body?.email || "").trim().toLowerCase();
  const otp = String(body?.otp || "").trim();

  if (!isValidEmail(email) || !new RegExp(`^\\d{${digits}}$`).test(otp)) {
    return json(
      { error: `Enter a valid email and ${digits}-digit code.` },
      400,
    );
  }

  const now = Date.now();
  const emailHash = await sha256(`${env.OTP_PEPPER}:${email}`);
  const row = await env.DB
    .prepare("SELECT * FROM otp_challenges WHERE email_hash = ?")
    .bind(emailHash)
    .first();

  if (!row) {
    return json({ error: "Request a new verification code." }, 404);
  }
  if (Number(row.expires_at) <= now) {
    return json({ error: "That code has expired." }, 410);
  }
  if (Number(row.attempts) >= MAX_ATTEMPTS) {
    return json(
      { error: "Too many attempts. Request a new code." },
      429,
    );
  }

  const otpHash = await sha256(`${env.OTP_PEPPER}:${email}:${otp}`);
  if (row.otp_hash !== otpHash) {
    await env.DB
      .prepare(
        "UPDATE otp_challenges SET attempts = attempts + 1, updated_at = ? WHERE email_hash = ?",
      )
      .bind(now, emailHash)
      .run();
    return json({ error: "That code is incorrect." }, 401);
  }

  await env.DB
    .prepare(
      options.singleUse
        ? "UPDATE otp_challenges SET verified = 1, expires_at = 0, updated_at = ? WHERE email_hash = ?"
        : "UPDATE otp_challenges SET verified = 1, updated_at = ? WHERE email_hash = ?",
    )
    .bind(now, emailHash)
    .run();

  const payload = JSON.stringify({
    email,
    verified: true,
    expiresAt: now + 10 * 60 * 1000,
  });
  const signature = await hmacSha256(
    env.OTP_PEPPER,
    payload,
  );

  // Best effort: when no service account is configured the code still verifies,
  // the app just cannot open a session from it. Accounts are never created here.
  // Admin codes are checked by an already signed-in session, so skip minting.
  const minted =
    options.mintToken === false
      ? { token: null, reason: "skipped" }
      : await mintFirebaseToken(env, email);

  return json({
    verified: true,
    token: minted.token,
    tokenReason: minted.reason,
    verificationToken: `${base64UrlEncode(payload)}.${signature}`,
  });
}

// ─── Staff account administration ────────────────────────────────────────
//
// These endpoints let a signed-in staff manager delete a Firebase Auth account
// (so the email can be reused after an officer is removed) and email a new
// officer their temporary sign-in details. Both require the caller's Firebase
// ID token and are restricted to verified super-admins or active staff
// managers.

const SUPER_ADMIN_EMAILS = new Set([
  "admin@nagarsathi.app",
  "sohailk2064@outlook.com",
]);

function readBearerToken(request) {
  const header = request.headers.get("Authorization") || "";
  const match = /^Bearer\s+(.+)$/i.exec(header.trim());
  return match ? match[1].trim() : "";
}

function escapeHtml(value) {
  return String(value)
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#39;");
}

async function firestoreGetDocument(env, accessToken, path) {
  const account = readServiceAccount(env);
  if (!account?.project_id) return null;

  const response = await fetch(
    `https://firestore.googleapis.com/v1/projects/${account.project_id}/databases/(default)/documents/${path}`,
    { headers: { Authorization: `Bearer ${accessToken}` } },
  );
  if (!response.ok) return null;
  return response.json().catch(() => null);
}

async function firestoreHasDocument(env, accessToken, collection, field, value) {
  const account = readServiceAccount(env);
  // Fail safe: if the check cannot run, treat the document as present so we
  // never delete an account we cannot verify is an orphaned staff account.
  if (!account?.project_id) return true;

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
          from: [{ collectionId: collection }],
          where: {
            fieldFilter: {
              field: { fieldPath: field },
              op: "EQUAL",
              value: { stringValue: value },
            },
          },
          limit: 1,
        },
      }),
    },
  );
  if (!response.ok) return true;

  const rows = await response.json().catch(() => null);
  return Array.isArray(rows) && rows.some((row) => row?.document);
}

function firestoreValueToJs(field) {
  if (!field || typeof field !== "object") return null;
  if ("stringValue" in field) return field.stringValue;
  if ("integerValue" in field) return Number(field.integerValue);
  if ("doubleValue" in field) return Number(field.doubleValue);
  if ("booleanValue" in field) return Boolean(field.booleanValue);
  // ISO-8601 string, as the REST API returns it.
  if ("timestampValue" in field) return field.timestampValue;
  if ("nullValue" in field) return null;
  if ("mapValue" in field) return firestoreFieldsToObject(field.mapValue?.fields);
  if ("arrayValue" in field) {
    const values = field.arrayValue?.values;
    if (!Array.isArray(values)) return [];
    return values.map((item) => firestoreValueToJs(item));
  }
  return null;
}

function firestoreFieldsToObject(fields) {
  if (!fields || typeof fields !== "object") return {};
  const result = {};
  for (const [key, value] of Object.entries(fields)) {
    result[key] = firestoreValueToJs(value);
  }
  return result;
}

async function firestoreFindDocument(env, accessToken, collection, field, value) {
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
          from: [{ collectionId: collection }],
          where: {
            fieldFilter: {
              field: { fieldPath: field },
              op: "EQUAL",
              value: { stringValue: value },
            },
          },
          limit: 1,
        },
      }),
    },
  );
  if (!response.ok) return null;

  const rows = await response.json().catch(() => null);
  const row = Array.isArray(rows) ? rows.find((item) => item?.document) : null;
  return row?.document ? firestoreFieldsToObject(row.document.fields) : null;
}

/// Lists the documents of one collection path, e.g. `reports/{id}/timeline`.
/// Returns an empty list on any failure so a public page stays readable.
async function firestoreListDocuments(env, accessToken, path) {
  const account = readServiceAccount(env);
  if (!account?.project_id) return [];

  const response = await fetch(
    `https://firestore.googleapis.com/v1/projects/${account.project_id}/databases/(default)/documents/${path}?pageSize=50`,
    { headers: { Authorization: `Bearer ${accessToken}` } },
  );
  if (!response.ok) return [];

  const payload = await response.json().catch(() => null);
  const docs = Array.isArray(payload?.documents) ? payload.documents : [];
  return docs.map((doc) => firestoreFieldsToObject(doc.fields));
}

// ─── Public profile link ──────────────────────────────────────────────────
//
// `/u/{username}` is the page citizens share from their profile. It is public
// and read-only: only the display name, handle and confirmed ward are shown.

/// Only absolute HTTPS image URLs reach the page, and quoting characters are
/// rejected so a URL can never break out of the CSS or an attribute.
function safeImageUrl(url) {
  const value = String(url || "").trim();
  return /^https:\/\/[^\s"'<>()]+$/i.test(value) ? value : "";
}

/// `status` is 200 by default. The public report page passes 404 when a
/// report is missing, so a stale shared link does not look like a success.
/// `wide` widens the card and left-aligns the text, for the detailed report.
/// `extraStyles` adds CSS for one page only, so a detailed page can carry its
/// own layout without changing the shared card.
function htmlPage({
  title,
  body,
  description = "",
  image = "",
  status = 200,
  wide = false,
  extraStyles = "",
}) {
  const safeTitle = escapeHtml(title);
  const head =
    `<meta property="og:title" content="${safeTitle}">` +
    `<meta property="og:type" content="profile">` +
    (description
      ? `<meta name="description" content="${escapeHtml(description)}">` +
        `<meta property="og:description" content="${escapeHtml(description)}">`
      : "") +
    (image ? `<meta property="og:image" content="${escapeHtml(image)}">` : "");

  return new Response(
    `<!doctype html><html lang="en"><head><meta charset="utf-8">` +
      `<meta name="viewport" content="width=device-width, initial-scale=1">` +
      `<title>${safeTitle}</title>${head}<style>` +
      `:root{color-scheme:light}body{margin:0;min-height:100vh;display:flex;` +
      `align-items:center;justify-content:center;background:#EAF7E2;font-family:` +
      `system-ui,-apple-system,'Segoe UI',sans-serif;color:#12321F;padding:24px}` +
      `.card{background:#fff;border:1.5px solid #C9E3B8;border-radius:24px;` +
      `padding:28px 24px;max-width:380px;width:100%;text-align:center;` +
      `box-shadow:0 18px 40px rgba(18,50,31,.12)}` +
      `.card.wide{max-width:520px;text-align:left}` +
      `.avatar{width:96px;height:96px;border-radius:50%;margin:0 auto 14px;` +
      `display:flex;align-items:center;justify-content:center;background:#14472A;` +
      `background-position:center;background-size:cover;background-repeat:no-repeat;` +
      `color:#EAF7E2;font-size:30px;font-weight:800;letter-spacing:.5px;` +
      `border:3px solid #EAF7E2;box-shadow:0 8px 20px rgba(18,50,31,.18)}` +
      `h1{font-size:21px;margin:0 0 4px;letter-spacing:-.4px}` +
      `.handle{color:#5B7166;font-weight:600;margin:0 0 14px}` +
      `.chips{display:flex;flex-wrap:wrap;gap:8px;justify-content:center;` +
      `margin:0 0 14px}` +
      `.chip{display:inline-flex;align-items:center;gap:5px;background:#F1F8EC;` +
      `border-radius:999px;padding:7px 14px;font-size:13px;font-weight:700;` +
      `color:#14472A}` +
      `.chip.verified{background:#E4F6D9;color:#1E6B36}` +
      `.stats{display:flex;justify-content:center;gap:22px;` +
      `border-top:1px solid #EAF1E4;margin-top:4px;padding-top:16px}` +
      `.stat{min-width:76px}` +
      `.stat b{display:block;font-size:19px;letter-spacing:-.3px}` +
      `.stat span{font-size:11px;font-weight:700;text-transform:uppercase;` +
      `letter-spacing:.6px;color:#7C8E84}` +
      `.foot{margin-top:18px;font-size:12px;color:#7C8E84}` +
      extraStyles +
      `</style></head><body><main class="card${wide ? " wide" : ""}">` +
      `${body}</main></body></html>`,
    {
      status,
      headers: {
        "Content-Type": "text/html; charset=utf-8",
        "Cache-Control": "public, max-age=300",
      },
    },
  );
}

/// The document id is the citizen's uid, which the public page needs to count
/// their filings. Kept separate so the callers of [firestoreFindDocument] keep
/// receiving plain field data.
async function firestoreFindDocumentWithId(
  env,
  accessToken,
  collection,
  field,
  value,
) {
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
          from: [{ collectionId: collection }],
          where: {
            fieldFilter: {
              field: { fieldPath: field },
              op: "EQUAL",
              value: { stringValue: value },
            },
          },
          limit: 1,
        },
      }),
    },
  );
  if (!response.ok) return null;

  const rows = await response.json().catch(() => null);
  const row = Array.isArray(rows) ? rows.find((item) => item?.document) : null;
  const document = row?.document;
  if (!document) return null;

  return {
    id: String(document.name || "").split("/").pop() || "",
    data: firestoreFieldsToObject(document.fields),
  };
}

/// How many reports this citizen has filed. Best effort: a missing aggregate
/// or a refused query just hides the stat.
async function countCitizenReports(env, accessToken, uid) {
  const account = readServiceAccount(env);
  if (!account?.project_id || !uid) return null;

  const response = await fetch(
    `https://firestore.googleapis.com/v1/projects/${account.project_id}/databases/(default)/documents:runAggregationQuery`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${accessToken}`,
      },
      body: JSON.stringify({
        structuredAggregationQuery: {
          structuredQuery: {
            from: [{ collectionId: "reports" }],
            where: {
              fieldFilter: {
                field: { fieldPath: "authorId" },
                op: "EQUAL",
                value: { stringValue: uid },
              },
            },
          },
          aggregations: [{ alias: "total", count: {} }],
        },
      }),
    },
  );
  if (!response.ok) return null;

  const rows = await response.json().catch(() => null);
  const first = Array.isArray(rows) ? rows.find((row) => row?.result) : null;
  const total = Number(first?.result?.aggregateFields?.total?.integerValue);
  return Number.isFinite(total) ? total : null;
}

function initialsFor(name) {
  const parts = String(name || "")
    .trim()
    .split(/\s+/)
    .filter(Boolean);
  if (parts.length === 0) return "NS";
  if (parts.length === 1) return parts[0].slice(0, 1).toUpperCase();
  return (
    parts[0].slice(0, 1) + parts[parts.length - 1].slice(0, 1)
  ).toUpperCase();
}

async function publicProfile(env, rawHandle) {
  const handle = String(rawHandle || "").trim().toLowerCase();
  if (!/^[a-z0-9._]{3,20}$/.test(handle)) {
    return htmlPage({
      title: "NagarSathi",
      body:
        "<h1>Profile not found</h1>" +
        '<p class="handle">That handle is not valid.</p>',
    });
  }

  let match = null;
  let accessToken = null;
  try {
    accessToken = await getGoogleAccessToken(env);
    match = await firestoreFindDocumentWithId(
      env,
      accessToken,
      "users",
      "usernameLower",
      handle,
    );
  } catch {
    match = null;
  }

  const profile = match?.data || null;
  // A profile on its way out is not advertised: the citizen asked for privacy.
  const removed = ["deleted", "deactivated"].includes(
    String(profile?.deletionStatus || "").toLowerCase(),
  );

  if (!profile || removed) {
    return htmlPage({
      title: "NagarSathi",
      body:
        "<h1>Profile not found</h1>" +
        `<p class="handle">@${escapeHtml(handle)} is not on NagarSathi yet.</p>` +
        '<p class="foot">NagarSathi · report civic issues</p>',
    });
  }

  const name =
    String(profile.name || profile.displayName || "").trim() ||
    "NagarSathi citizen";
  const username = String(profile.username || handle).trim() || handle;
  const photoUrl = safeImageUrl(profile.photoUrl);
  const avatarColor = /^#[0-9a-f]{6}$/i.test(String(profile.avatarColor || ""))
    ? String(profile.avatarColor)
    : "#14472A";

  const location =
    profile.location && typeof profile.location === "object"
      ? profile.location
      : null;
  const municipality = String(
    profile.homeMunicipality || location?.municipality || "",
  ).trim();
  const rawWard = profile.homeWard ?? location?.ward ?? null;
  const wardNumber =
    rawWard === null || rawWard === undefined || String(rawWard).trim() === ""
      ? ""
      : String(rawWard).trim();
  const place = [municipality, wardNumber ? `Ward ${wardNumber}` : ""]
    .filter(Boolean)
    .join(" · ");

  let reportCount = null;
  try {
    reportCount = await countCitizenReports(env, accessToken, match.id);
  } catch {
    reportCount = null;
  }

  const chips =
    (place ? `<span class="chip">${escapeHtml(place)}</span>` : "") +
    (profile.emailVerified === true
      ? '<span class="chip verified">Verified citizen</span>'
      : "");

  const stats =
    reportCount === null
      ? ""
      : `<div class="stats"><div class="stat"><b>${escapeHtml(
          String(reportCount),
        )}</b><span>Reports filed</span></div></div>`;

  const avatar = photoUrl
    ? `<div class="avatar" style="background-image:url('${escapeHtml(
        photoUrl,
      )}')"></div>`
    : `<div class="avatar" style="background:${escapeHtml(
        avatarColor,
      )}">${escapeHtml(initialsFor(name))}</div>`;

  return htmlPage({
    title: `${name} (@${username}) · NagarSathi`,
    description: [name, place].filter(Boolean).join(" · "),
    image: photoUrl,
    body:
      avatar +
      `<h1>${escapeHtml(name)}</h1>` +
      `<p class="handle">@${escapeHtml(username)}</p>` +
      (chips ? `<div class="chips">${chips}</div>` : "") +
      stats +
      '<p class="foot">NagarSathi citizen · report civic issues</p>',
  });
}

// ─── Public report timeline ─────────────────────────────────────────────
//
// `/r/{reportId}` is the page shared from a report's status timeline. It is
// public and read-only: anyone with the link can see the report detail —
// description, photos, ward and place, status, like count, author name and the
// newest comments. The author name is replaced by "Anonymous citizen" when the
// report was filed anonymously. Contact details, coordinates and other private
// fields never leave this function. A missing or unreadable report returns the
// same 404 page, so the link cannot confirm that a report exists.

// Layout of the public report page only. It keeps the shared palette and adds
// a dark header, a hero photo, a stat row, a stepper and comment cards.
const REPORT_PAGE_CSS = `
body{background:#F2F9EB;padding:16px}
.card.wide{max-width:560px;padding:0;border-radius:22px;overflow:hidden;text-align:left;border-color:#D6E8C6}
.rp-top{display:flex;align-items:center;justify-content:space-between;gap:12px;padding:14px 20px;background:#14472A;color:#EAF7E2;border-bottom:1px solid #103A22}
.rp-brand{font-size:14px;font-weight:800;letter-spacing:.2px}
.rp-tag{font-size:10.5px;font-weight:800;text-transform:uppercase;letter-spacing:.9px;color:#B9D8A5}
.rp-body{padding:20px 20px 22px}
.rp-pill{display:inline-flex;align-items:center;gap:7px;padding:6px 12px;border-radius:999px;background:#F1F8EC;border:1px solid #DCEAD0;font-size:12px;font-weight:800;color:#14472A}
.rp-pill_dot{width:8px;height:8px;border-radius:50%;background:var(--c);flex:0 0 auto}
.rp-title{margin:12px 0 0;font-size:22px;line-height:1.28;font-weight:800;letter-spacing:-.5px;color:#12321F}
.rp-place{margin:8px 0 0;font-size:13px;font-weight:700;color:#5B7166}
.rp-gallery{display:grid;grid-template-columns:1fr 1fr;gap:8px;margin:16px 0 0}
.rp-gallery .rp-photo:first-child{grid-column:1/-1}
.rp-photo{display:block;width:100%;aspect-ratio:16/9;object-fit:cover;border-radius:14px;background:#F1F8EC;border:1px solid #E6F0DC}
.rp-gallery.multi .rp-photo:not(:first-child){aspect-ratio:1/1}
.rp-desc{margin:16px 0 0;font-size:15px;line-height:1.6;color:#1B3B28}
.rp-meta{display:flex;align-items:center;gap:10px;margin:18px 0 0;padding:12px 0;border-top:1px solid #EDF4E6;border-bottom:1px solid #EDF4E6}
.rp-ava{display:inline-flex;align-items:center;justify-content:center;width:32px;height:32px;border-radius:50%;background:#14472A;color:#EAF7E2;font-size:12px;font-weight:800;flex:0 0 auto}
.rp-ava.sm{width:28px;height:28px;font-size:11px}
.rp-by{font-size:13.5px;font-weight:800;color:#12321F}
.rp-spacer{flex:1}
.rp-count{font-size:12.5px;font-weight:700;color:#5B7166;white-space:nowrap}
.rp-count b{color:#12321F}
.rp-section{margin:20px 0 0}
.rp-h2{margin:0 0 12px;font-size:11px;font-weight:800;text-transform:uppercase;letter-spacing:.9px;color:#7C8E84}
.rp-steps{list-style:none;margin:0;padding:0}
.rp-step{position:relative;margin:0;padding:0 0 16px 30px}
.rp-step:last-child{padding-bottom:0}
.rp-step:before{content:"";position:absolute;left:9px;top:22px;bottom:2px;width:2px;background:#E4EFD9}
.rp-step:last-child:before{display:none}
.rp-mark{position:absolute;left:0;top:1px;width:20px;height:20px;border-radius:50%;background:#fff;border:2px solid #DCE9D2;box-sizing:border-box}
.rp-step.reached .rp-mark{background:var(--c);border-color:var(--c)}
.rp-step.current .rp-mark{box-shadow:0 0 0 4px rgba(20,71,42,.1)}
.rp-label{margin:0;font-size:14px;font-weight:800;color:#8FA398}
.rp-step.reached .rp-label{color:#12321F}
.rp-when{margin:3px 0 0;font-size:12.5px;font-weight:700;color:#5B7166}
.rp-officer{margin:2px 0 0;font-size:12px;font-weight:700;color:#8AA096}
.rp-note{margin:4px 0 0;font-size:13px;line-height:1.5;color:#1B3B28}
.rp-wait{margin:3px 0 0;font-size:12.5px;font-weight:600;color:#9DB0A5}
.rp-comment{display:flex;gap:10px;padding:12px 0;border-top:1px solid #EDF4E6}
.rp-comment:first-of-type{padding-top:0;border-top:0}
.rp-comment_body{min-width:0}
.rp-comment_head{display:flex;align-items:baseline;gap:8px;flex-wrap:wrap}
.rp-comment_head b{font-size:13px;color:#12321F}
.rp-comment time{font-size:11px;font-weight:700;color:#8AA096}
.rp-comment p{margin:3px 0 0;font-size:13.5px;line-height:1.5;color:#1B3B28;overflow-wrap:anywhere}
.rp-foot{margin:22px 0 0;text-align:center;font-size:11.5px;font-weight:700;color:#9DB0A5}
@media (max-width:420px){.rp-title{font-size:20px}.rp-body{padding:18px 16px 20px}.rp-top{padding:13px 16px}}
`;

const PUBLIC_PHASES = [
  { key: "submitted", label: "Submitted", color: "#57685A" },
  { key: "assigned", label: "Assigned to ward", color: "#1CB0F6" },
  { key: "in_progress", label: "In progress", color: "#E8730C" },
  { key: "resolved", label: "Resolved", color: "#2E7D0B" },
];

function reportNotFoundPage() {
  return htmlPage({
    title: "NagarSathi",
    body:
      "<h1>Report not found</h1>" +
      '<p class="handle">This timeline is not available.</p>' +
      '<p class="foot">NagarSathi · report civic issues</p>',
    status: 404,
  });
}

function publicWhen(value) {
  const date = new Date(String(value || ""));
  if (Number.isNaN(date.getTime())) return "";
  return date.toLocaleString("en-GB", {
    timeZone: "Asia/Kathmandu",
    day: "numeric",
    month: "short",
    year: "numeric",
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
  });
}

function publicPhaseIndex(value) {
  const key = String(value || "").trim().toLowerCase();
  return PUBLIC_PHASES.findIndex((phase) => phase.key === key);
}

/// How many comments a report has. Best effort: a failed query just hides the
/// count so the page stays readable.
async function countReportComments(env, accessToken, reportId) {
  const account = readServiceAccount(env);
  if (!account?.project_id) return 0;

  try {
    const response = await fetch(
      `https://firestore.googleapis.com/v1/projects/${account.project_id}/databases/(default)/documents:runAggregationQuery`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${accessToken}`,
        },
        body: JSON.stringify({
          structuredAggregationQuery: {
            structuredQuery: {
              from: [{ collectionId: "comments" }],
              parent: {
                database: `projects/${account.project_id}/databases/(default)`,
                documents: [
                  `projects/${account.project_id}/databases/(default)/documents/reports/${reportId}`,
                ],
              },
            },
            aggregations: [{ alias: "total", count: {} }],
          },
        }),
      },
    );
    if (!response.ok) return 0;

    const rows = await response.json().catch(() => null);
    const total = Number(rows?.[0]?.result?.aggregateFields?.total?.integerValue);
    return Number.isFinite(total) ? total : 0;
  } catch {
    return 0;
  }
}

async function publicReport(env, rawId) {
  const reportId = String(rawId || "").trim();
  if (!/^[A-Za-z0-9_-]{1,100}$/.test(reportId)) return reportNotFoundPage();

  let report = null;
  let milestones = [];
  let commentCount = 0;
  let comments = [];
  try {
    const accessToken = await getGoogleAccessToken(env);
    const document = await firestoreGetDocument(
      env,
      accessToken,
      `reports/${reportId}`,
    );
    if (!document || !document.fields) return reportNotFoundPage();
    report = firestoreFieldsToObject(document.fields);
    // A report hidden by moderation (flagged spam/false or merged into a
    // master report) must not stay visible through a shared public link.
    if (report.hidden === true || String(report.mergedInto || "").trim()) {
      return reportNotFoundPage();
    }
    [milestones, commentCount, comments] = await Promise.all([
      firestoreListDocuments(
        env,
        accessToken,
        `reports/${reportId}/timeline`,
      ),
      countReportComments(env, accessToken, reportId),
      firestoreListDocuments(
        env,
        accessToken,
        `reports/${reportId}/comments`,
      ),
    ]);
  } catch {
    return reportNotFoundPage();
  }

  const description = String(report.description || "").trim();
  const headingSource =
    description || String(report.title || report.category || "").trim();
  // A long heading is cut at a word-free point, so an ellipsis marks the cut.
  const title = headingSource
    ? headingSource.length > 120
      ? `${headingSource.slice(0, 119)}…`
      : headingSource
    : "Report";
  const municipality = report.municipality
    ? String(report.municipality).trim().slice(0, 60)
    : "";
  const wardNumber = Number(report.ward);
  const ward =
    Number.isFinite(wardNumber) && wardNumber > 0
      ? municipality
        ? `${municipality} · Ward ${wardNumber}`
        : `Ward ${wardNumber}`
      : municipality;

  const recorded = new Map();
  for (const item of milestones) {
    const index = publicPhaseIndex(item.phase);
    if (index < 0) continue;
    const when = publicWhen(item.occurredAt);
    if (!when) continue;
    recorded.set(index, {
      when,
      note: String(item.note || "").trim().slice(0, 200),
    });
  }

  const statusIndex = publicPhaseIndex(report.status);
  const furthest = recorded.size === 0 ? -1 : Math.max(...recorded.keys());
  const currentPhase = statusIndex >= 0 ? statusIndex : Math.max(furthest, 0);

    const rows = PUBLIC_PHASES.map((phase, index) => {
    const entry = recorded.get(index);
    const reached = index <= currentPhase;
    const isCurrent = index === currentPhase;
    const color = reached ? phase.color : "#DCE9D2";
    const detail = entry
      ? `<p class="rp-when">${escapeHtml(entry.when)}</p>` +
        '<p class="rp-officer">Ward Officer</p>' +
        (entry.note ? `<p class="rp-note">${escapeHtml(entry.note)}</p>` : "")
      : reached
        ? ""
        : '<p class="rp-wait">Not reached yet</p>';
    return (
      `<li class="rp-step${reached ? " reached" : ""}` +
      `${isCurrent ? " current" : ""}" style="--c:${color}">` +
      '<span class="rp-mark"></span>' +
      `<p class="rp-label">${escapeHtml(phase.label)}</p>` +
      detail +
      "</li>"
    );
  }).join("");

  // Photos: up to four, thumbnails first so the page loads light.
  const thumbnails = Array.isArray(report.photoThumbnails)
    ? report.photoThumbnails
    : [];
  const photoUrls = Array.isArray(report.photoUrls) ? report.photoUrls : [];
  const photos = [];
  for (let index = 0; index < Math.min(4, Math.max(photoUrls.length, thumbnails.length)); index++) {
    const url = safeImageUrl(thumbnails[index]) || safeImageUrl(photoUrls[index]);
    if (url) photos.push(url);
  }
  const photosHtml = photos.length
    ? `<div class="rp-gallery${photos.length > 1 ? " multi" : ""}">` +
      photos
        .map(
          (url) =>
            `<img class="rp-photo" src="${escapeHtml(url)}" alt="Report photo" loading="lazy">`,
        )
        .join("") +
      "</div>"
    : "";

  const place = report.locationLabel
    ? String(report.locationLabel).trim().slice(0, 80)
    : "";
  const placeLine = [ward, place].filter(Boolean).join(" · ");

  const anonymous = report.isAnonymous === true;
  const authorName = String(report.authorName || "").trim().slice(0, 60);
  const author = anonymous
    ? "Anonymous citizen"
    : authorName || "NagarSathi citizen";

  const likes = Array.isArray(report.likedBy) ? report.likedBy.length : 0;

  const newest = comments
    .filter((comment) => String(comment.body || "").trim())
    .sort(
      (a, b) =>
        new Date(String(b.createdAt || "")).getTime() -
        new Date(String(a.createdAt || "")).getTime(),
    )
    .slice(0, 3);

  const commentsHtml = newest.length
    ? '<section class="rp-section">' +
      `<h2 class="rp-h2">Comments (${commentCount})</h2>` +
      newest
        .map((comment) => {
          const name =
            comment.isAnonymous === true
              ? "Anonymous citizen"
              : String(comment.authorName || "").trim().slice(0, 60) ||
                "NagarSathi citizen";
          const when = publicWhen(comment.createdAt);
          return (
            '<div class="rp-comment">' +
            `<span class="rp-ava sm">${escapeHtml(initialsFor(name))}</span>` +
            '<div class="rp-comment_body">' +
            '<div class="rp-comment_head">' +
            `<b>${escapeHtml(name)}</b>` +
            (when ? `<time>${escapeHtml(when)}</time>` : "") +
            "</div>" +
            `<p>${escapeHtml(
              String(comment.body).trim().slice(0, 280),
            )}</p></div></div>`
          );
        })
        .join("") +
      "</section>"
    : commentCount > 0
      ? '<section class="rp-section">' +
        `<h2 class="rp-h2">Comments (${commentCount})</h2>` +
        "</section>"
      : "";

  const phase = PUBLIC_PHASES[currentPhase] || PUBLIC_PHASES[0];

  return htmlPage({
    title: `${title} · NagarSathi`,
    description: `Public report of a civic issue in ${placeLine || "NagarSathi"}.`,
    image: photos[0] || "",
    wide: true,
    extraStyles: REPORT_PAGE_CSS,
    body:
      '<div class="rp-top">' +
      '<span class="rp-brand">NagarSathi</span>' +
      '<span class="rp-tag">Public report</span>' +
      "</div>" +
      '<div class="rp-body">' +
      `<span class="rp-pill" style="--c:${phase.color}">` +
      '<span class="rp-pill_dot"></span>' +
      `${escapeHtml(phase.label)}</span>` +
      `<h1 class="rp-title">${escapeHtml(title)}</h1>` +
      (placeLine ? `<p class="rp-place">${escapeHtml(placeLine)}</p>` : "") +
      photosHtml +
      (description.length > 120
        ? `<p class="rp-desc">${escapeHtml(description.slice(0, 800))}</p>`
        : "") +
      '<div class="rp-meta">' +
      `<span class="rp-ava">${escapeHtml(initialsFor(author))}</span>` +
      `<span class="rp-by">${escapeHtml(author)}</span>` +
      '<span class="rp-spacer"></span>' +
      `<span class="rp-count"><b>${likes}</b> ${
        likes === 1 ? "like" : "likes"
      }</span>` +
      `<span class="rp-count"><b>${commentCount}</b> ${
        commentCount === 1 ? "comment" : "comments"
      }</span>` +
      "</div>" +
      '<section class="rp-section">' +
      '<h2 class="rp-h2">Progress</h2>' +
      `<ol class="rp-steps">${rows}</ol>` +
      "</section>" +
      commentsHtml +
      '<p class="rp-foot">Shared from NagarSathi · report civic issues</p>' +
      "</div>",
  });
}

// Marks the signed-in citizen's email as verified. The app calls this only
// after the central worker has confirmed a 6-digit code for that address.
// Exchanges a saved Firebase refresh token for a short-lived custom token, so
// the app can switch back to a saved account without asking for its password.
// The refresh token never leaves the device except for this one exchange.
async function accountSwitchToken(request, env) {
  const body = await parseJson(request);
  const refreshToken =
    typeof body?.refreshToken === "string" ? body.refreshToken.trim() : "";
  if (!refreshToken) {
    return json({ error: "Missing saved account session." }, 400);
  }

  const apiKey =
    env.FIREBASE_API_KEY || "AIzaSyDOkcMhw7gpQWvHhbecJsOtvp-ToEYXwxU";
  let response;
  try {
    response = await fetch(
      `https://securetoken.googleapis.com/v1/token?key=${encodeURIComponent(apiKey)}`,
      {
        method: "POST",
        headers: { "Content-Type": "application/x-www-form-urlencoded" },
        body: new URLSearchParams({
          grant_type: "refresh_token",
          refresh_token: refreshToken,
        }),
      },
    );
  } catch {
    return json({ error: "Could not reach the account service." }, 503);
  }

  const payload = await response.json().catch(() => null);
  const uid = typeof payload?.user_id === "string" ? payload.user_id : "";
  if (!response.ok || !uid) {
    return json(
      { error: "This saved account needs to sign in again." },
      401,
    );
  }

  const customToken = await createFirebaseCustomToken(env, uid);
  if (!customToken) {
    return json({ error: "Account switching is not available." }, 503);
  }

  return json({
    customToken,
    uid,
    refreshToken:
      typeof payload.refresh_token === "string" && payload.refresh_token
        ? payload.refresh_token
        : refreshToken,
  });
}

async function markEmailVerified(request, env) {
  const account = readServiceAccount(env);
  if (!account?.project_id) {
    return json({ error: "Email verification is not configured." }, 500);
  }
  const idToken = readBearerToken(request);
  if (!idToken) {
    return json({ error: "Sign in to verify your email." }, 401);
  }

  let accessToken;
  try {
    accessToken = await getGoogleAccessToken(env);
  } catch {
    return json({ error: "Email verification is not available right now." }, 503);
  }

  const authBase = `https://identitytoolkit.googleapis.com/v1/projects/${account.project_id}`;
  const lookup = await fetch(`${authBase}/accounts:lookup`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${accessToken}`,
    },
    body: JSON.stringify({ idToken }),
  });
  if (!lookup.ok) {
    return json({ error: "Your session has expired. Sign in again." }, 401);
  }

  const payload = await lookup.json().catch(() => null);
  const user = Array.isArray(payload?.users) ? payload.users[0] : null;
  const uid = String(user?.localId || "").trim();
  if (!uid) {
    return json({ error: "Sign in to verify your email." }, 401);
  }

  if (!user?.emailVerified) {
    const update = await fetch(`${authBase}/accounts:update`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${accessToken}`,
      },
      body: JSON.stringify({ localId: uid, emailVerified: true }),
    });
    if (!update.ok) {
      return json(
        { error: "We could not mark this email as verified. Try again." },
        502,
      );
    }
  }

  // Mirror the flag on the profile so staff tools can trust it too. Best
  // effort: Firebase Auth is the source of truth for sign-in.
  try {
    await fetch(
      `https://firestore.googleapis.com/v1/projects/${account.project_id}/databases/(default)/documents/users/${uid}?updateMask.fieldPaths=emailVerified`,
      {
        method: "PATCH",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${accessToken}`,
        },
        body: JSON.stringify({
          fields: { emailVerified: { booleanValue: true } },
        }),
      },
    );
  } catch {
    // The Auth flag is enough for the app gate.
  }

  return json({ verified: true });
}

async function verifyStaffManager(request, env, accessToken) {
  const idToken = readBearerToken(request);
  if (!idToken) {
    return {
      error: json(
        { error: "Sign in as a staff manager to continue." },
        401,
      ),
    };
  }

  const account = readServiceAccount(env);
  if (!account?.project_id) {
    return { error: json({ error: "Server is not configured." }, 500) };
  }

  const lookup = await fetch(
    `https://identitytoolkit.googleapis.com/v1/projects/${account.project_id}/accounts:lookup`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${accessToken}`,
      },
      body: JSON.stringify({ idToken }),
    },
  );
  if (!lookup.ok) {
    return {
      error: json(
        { error: "Your session has expired. Sign in again." },
        401,
      ),
    };
  }

  const payload = await lookup.json().catch(() => null);
  const user = Array.isArray(payload?.users) ? payload.users[0] : null;
  const email = String(user?.email || "").trim().toLowerCase();
  const uid = String(user?.localId || "").trim();
  if (!user || !email) {
    return {
      error: json(
        { error: "Sign in as a staff manager to continue." },
        401,
      ),
    };
  }

  // Super-admin addresses live in `config/admins` (field `emails`) so the list
  // can change without redeploying this worker; the built-in pair is the
  // fallback while that document is missing or unreadable. Sign-in itself is
  // email + password, matching the Firestore rules. Active staff managers are
  // also checked through their staff document.
  let adminEmails = SUPER_ADMIN_EMAILS;
  try {
    const configDoc = await firestoreGetDocument(
      env,
      accessToken,
      "config/admins",
    );
    const configured = (configDoc?.fields?.emails?.arrayValue?.values || [])
      .map((entry) => String(entry.stringValue || "").trim().toLowerCase())
      .filter(Boolean);
    if (configured.length) adminEmails = new Set(configured);
  } catch (_) {
    // Keep the built-in list.
  }

  let allowed = adminEmails.has(email);
  if (!allowed && uid) {
    // One record per person: the officer record holds the role and status.
    const officerDoc = await firestoreGetDocument(
      env,
      accessToken,
      `ward_officers/${uid}`,
    );
    const fields = officerDoc?.fields || {};
    const isActive = fields.status?.stringValue === "active";
    const isManager =
      fields.admin?.booleanValue === true ||
      fields.accountType?.stringValue === "ward_creator" ||
      fields.role?.stringValue === "super_admin";
    allowed = isActive && isManager;
  }

  if (!allowed) {
    return {
      error: json(
        {
          error:
            "Only a verified super-admin or an active staff manager can perform this action.",
        },
        403,
      ),
    };
  }

  return { user, email, uid };
}

async function deleteFirebaseUser(env, accessToken, uid) {
  const account = readServiceAccount(env);
  if (!account?.project_id) return { deleted: false, reason: "not-configured" };

  const response = await fetch(
    `https://identitytoolkit.googleapis.com/v1/projects/${account.project_id}/accounts:delete`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${accessToken}`,
      },
      body: JSON.stringify({ localId: uid }),
    },
  );

  if (response.ok) return { deleted: true };
  const detail = await response.text().catch(() => "");
  if (detail.includes("USER_NOT_FOUND")) {
    return { deleted: true, reason: "user-not-found" };
  }
  return { deleted: false, detail };
}

async function deleteStaffAccount(request, env) {
  const accessToken = await getGoogleAccessToken(env);
  if (!accessToken) {
    return json({ error: "Server is not configured." }, 500);
  }

  const caller = await verifyStaffManager(request, env, accessToken);
  if (caller.error) return caller.error;

  const body = await parseJson(request);
  const requestedUid = String(body?.uid || "").trim();
  const email = String(body?.email || "").trim().toLowerCase();
  if (!requestedUid && !isValidEmail(email)) {
    return json({ error: "Provide the staff uid or email." }, 400);
  }

  // When only an email is supplied (cleaning up an orphaned account left by an
  // older delete), refuse to remove a real citizen profile or a live officer.
  if (!requestedUid && email) {
    const hasCitizen = await firestoreHasDocument(
      env,
      accessToken,
      "users",
      "email",
      email,
    );
    if (hasCitizen) {
      return json(
        {
          error:
            "That email belongs to a citizen account and cannot be reused for staff.",
        },
        409,
      );
    }

    const hasOfficer = await firestoreHasDocument(
      env,
      accessToken,
      "ward_officers",
      "emailLower",
      email,
    );
    if (hasOfficer) {
      return json(
        { error: "Remove the existing ward officer record first." },
        409,
      );
    }

    const hasStaff = await firestoreHasDocument(
      env,
      accessToken,
      "staff",
      "email",
      email,
    );
    if (hasStaff) {
      return json(
        { error: "A staff account with this email already exists." },
        409,
      );
    }
  }

  let targetUid = requestedUid;
  if (!targetUid) {
    targetUid = await findFirebaseUser(env, accessToken, email);
  }
  if (!targetUid) {
    return json({ deleted: false, reason: "user-not-found" });
  }

  let result = await deleteFirebaseUser(env, accessToken, targetUid);

  // A fallback officer id is not a real Firebase uid; retry by email.
  if (!result.deleted && !requestedUid && email) {
    const byEmailUid = await findFirebaseUser(env, accessToken, email);
    if (byEmailUid && byEmailUid !== targetUid) {
      targetUid = byEmailUid;
      result = await deleteFirebaseUser(env, accessToken, targetUid);
    }
  }

  if (!result.deleted) {
    return json(
      {
        error: "Could not delete the staff sign-in account.",
        detail: result.detail,
      },
      502,
    );
  }

  return json({ deleted: true, uid: targetUid, reason: result.reason });
}

async function sendStaffInvite(request, env) {
  const accessToken = await getGoogleAccessToken(env);
  if (!accessToken) {
    return json({ error: "Server is not configured." }, 500);
  }

  const caller = await verifyStaffManager(request, env, accessToken);
  if (caller.error) return caller.error;

  if (!env.GMAIL_MAIL_ENDPOINT || !env.GMAIL_MAIL_SECRET) {
    return json({ error: "The email service is not configured." }, 500);
  }

  const body = await parseJson(request);
  const email = String(body?.email || "").trim().toLowerCase();
  const name = String(body?.name || "").trim();
  const ward = String(body?.ward || "").trim();
  const tempPassword = String(body?.tempPassword || "").trim();

  if (!isValidEmail(email)) {
    return json({ error: "Enter a valid email address." }, 400);
  }
  if (!name || !tempPassword) {
    return json({ error: "Missing staff name or temporary password." }, 400);
  }

  const wardLabel = ward ? `Ward ${ward}` : "your assigned ward";
  const subject = "Your NagarSathi ward officer account is ready";
  const text =
    `Hello ${name},\n\n` +
    `Your NagarSathi ward officer account for ${wardLabel} has been created.\n\n` +
    `Sign-in details:\n` +
    `• Email: ${email}\n` +
    `• Temporary Password: ${tempPassword}\n\n` +
    `Please sign in via the Staff Login screen using this temporary 8-digit ` +
    `password. You will be prompted to set your new permanent password ` +
    `immediately upon first sign-in.`;
  const html =
    `<p>Hello ${escapeHtml(name)},</p>` +
    `<p>Your NagarSathi ward officer account for ${escapeHtml(wardLabel)} ` +
    `has been created.</p>` +
    `<p><strong>Sign-in details</strong></p>` +
    `<ul><li>Email: ${escapeHtml(email)}</li>` +
    `<li>Temporary Password: <strong>${escapeHtml(tempPassword)}</strong></li></ul>` +
    `<p>Please sign in via the Staff Login screen using this temporary ` +
    `8-digit password. You will be prompted to set your new permanent ` +
    `password immediately upon first sign-in.</p>`;

  const mailResponse = await fetch(env.GMAIL_MAIL_ENDPOINT, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      apiKey: env.GMAIL_MAIL_SECRET,
      to: email,
      subject,
      text,
      html,
    }),
  });

  if (!mailResponse.ok) {
    const detail = await mailResponse.text().catch(() => "");
    return json(
      { error: "The staff invitation email could not be sent.", detail },
      502,
    );
  }

  const mailPayload = await mailResponse.json().catch(() => null);
  if (!mailPayload || mailPayload.sent !== true) {
    return json(
      {
        error:
          mailPayload?.error || "The staff invitation email could not be sent.",
      },
      502,
    );
  }

  return json({ sent: true });
}

// ─── Citizen profile deletion ────────────────────────────────────────────
//
// Cloud Functions would be the natural home for this, but the project is on
// the free Firebase plan and cannot deploy them. The same trusted cleanup runs
// here with the worker's Firebase service account.

async function sendCitizenDeletionConfirmation(env, email, deleteAt) {
  if (!env.GMAIL_MAIL_ENDPOINT || !env.GMAIL_MAIL_SECRET) {
    throw new Error("mail-not-configured");
  }

  const when = new Date(Number(deleteAt) || Date.now()).toUTCString();
  const text =
    "Your NagarSathi account has been deactivated and is scheduled for " +
    `permanent deletion on ${when}. Sign in with your account before then and ` +
    "choose \"Keep my account\" to cancel the deletion. After that date your " +
    "profile, reports, comments, likes, uploaded photos and sign-in " +
"credentials are permanently deleted.";
  const html =
    "<div style='font-family:sans-serif;padding:20px;max-width:480px;" +
    "border:1px solid #e0e0e0;border-radius:12px;'>" +
    "<h2 style='color:#163B2B;margin-top:0;'>Your account is scheduled for " +
    "deletion</h2>" +
    `<p style='font-size:14px;color:#333;'>${escapeHtml(text)}</p>` +
    "</div>";

  const response = await fetch(env.GMAIL_MAIL_ENDPOINT, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      apiKey: env.GMAIL_MAIL_SECRET,
      to: email,
      subject: "Your NagarSathi account is scheduled for deletion",
      text,
      html,
    }),
  });
  if (!response.ok) throw new Error("mail-failed");
  const payload = await response.json().catch(() => null);
  if (!payload || payload.sent !== true) throw new Error("mail-failed");
}

const reportEdits = createReportEditHandlers({
  projectId: (env) => readServiceAccount(env)?.project_id || "",
  accessToken: (env) => getGoogleAccessToken(env),
  logger: console,
  // Signs and performs the Cloudinary destroys for a permanently deleted
  // report; ownership was already verified by the handler.
  destroyMedia: (env, urls) => destroyCloudinaryUrls(env, urls),
});

const reportUpvotes = createReportUpvoteHandlers({
  projectId: (env) => readServiceAccount(env)?.project_id || "",
  accessToken: (env) => getGoogleAccessToken(env),
  logger: console,
});

// "Notify me": a citizen follows any report and gets its progress updates.
const reportWatchers = createReportWatcherHandlers({
  projectId: (env) => readServiceAccount(env)?.project_id || "",
  accessToken: (env) => getGoogleAccessToken(env),
  logger: console,
});

// US-24: one photo in, a category and severity out. The provider keys live only
// here, and the caller's uid comes from the verified ID token.
// US-35: encrypts the identity behind an anonymous report or comment, and
// lets a super admin reveal it for an abuse audit.
const anonymousIdentity = createAnonymousIdentityHandlers({
  projectId: (env) => readServiceAccount(env)?.project_id || "",
  accessToken: (env) => getGoogleAccessToken(env),
  superAdminEmails: SUPER_ADMIN_EMAILS,
  logger: console,
});

const reportStatus = createReportStatusHandlers({
  projectId: (env) => readServiceAccount(env)?.project_id || "",
  accessToken: (env) => getGoogleAccessToken(env),
  messagingAccessToken: (env, forceRefresh = false) =>
    getMessagingAccessToken(env, forceRefresh),
  superAdminEmails: SUPER_ADMIN_EMAILS,
  logger: console,
  sendMail: (env, message) => sendMail(env, message),
});

// US-24: one photo in, a category and severity out. The provider keys live only
// here, and the caller's uid comes from the verified ID token.
const issueClassifier = createIssueClassifyHandlers({
  callerFor: async (request, env) => {
    const authHeader = request.headers.get("Authorization") || "";
    const idToken = authHeader.startsWith("Bearer ")
      ? authHeader.slice(7).trim()
      : "";
    if (!idToken) {
      return {
        response: json({ error: "Sign in to scan a photo." }, 401),
      };
    }
    const verified = await verifyFirebaseIdToken(env, idToken);
    if (verified.error) {
      return {
        response: json({ error: verified.error }, verified.status || 401),
      };
    }
    return { uid: verified.user.uid };
  },
  logger: console,
});

const citizenDeletion = createCitizenDeletionHandlers({
  jobsFor: (env) => createD1Jobs(env.DB),
  projectId: (env) => readServiceAccount(env)?.project_id || "",
  accessToken: (env) => getGoogleAccessToken(env),
  sendConfirmation: sendCitizenDeletionConfirmation,
  deleteOtpChallenges: (env, email) =>
    env.DB.prepare("DELETE FROM otp_challenges WHERE email = ?")
      .bind(email).run(),
  deleteMedia: (env, urls) => destroyCloudinaryUrls(env, urls),
  logger: console,
});

const mediaCleanup = createMediaCleanupHandlers({
  json,
  readBearerToken,
  readServiceAccount,
  getGoogleAccessToken,
  firestoreGetDocument,
});

const { destroyCloudinaryUrls } = mediaCleanup;

const feedAdmin = createFeedAdminHandlers({
  json,
  parseJson,
  readServiceAccount,
  getGoogleAccessToken,
  verifyStaffManager,
  firestoreGetDocument,
  destroyCloudinaryUrls,
});

// Report moderation reuses this worker's Firebase service account and Gmail
// mail secrets. Only the AI duplicate suggestions call the separate moderation
// worker, which needs just GEMINI_API_KEY / GROQ_API_KEY.
const moderation = createModerationHandlers({
  projectId: (env) => readServiceAccount(env)?.project_id || "",
  accessToken: (env) => getGoogleAccessToken(env),
  // Auto-delete removes Cloudinary media before the report document. A failed
  // delete throws so the hold sweep keeps the report and retries next run.
  deleteMedia: async (env, urls) => {
    const result = await mediaCleanup.destroyCloudinaryUrlsChecked(env, urls);
    if (result.configured && result.failed > 0) {
      throw new Error("cloudinary-delete-failed");
    }
    return result.deleted;
  },
  sendEmail: async (env, message) => {
    if (!env?.GMAIL_MAIL_ENDPOINT || !env?.GMAIL_MAIL_SECRET) return false;
    const result = await sendMail(env, {
      to: message?.to,
      subject: message?.subject,
      text: message?.text,
    });
    return result.ok === true;
  },
  logger: console,
});

const citizenAdmin = createCitizenAdminHandlers({
  json,
  parseJson,
  readServiceAccount,
  getGoogleAccessToken,
  verifyStaffManager,
  isValidEmail,
  findFirebaseUser,
  citizenDeletion,
});

// A withdrawn report outlives its 10-day restore window in Firestore until
// this sweep permanently removes it: the document plus every Cloudinary asset
// it referenced. Runs on the cron, so My reports never shows a report the
// citizen can neither restore nor reach any more.
async function purgeExpiredWithdrawnReports(env) {
  const account = readServiceAccount(env);
  const projectId = account?.project_id;
  const accessToken = await getGoogleAccessToken(env);
  if (!projectId || !accessToken) return 0;

  const response = await fetch(
    `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents:runQuery`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${accessToken}`,
      },
      body: JSON.stringify({
        structuredQuery: {
          from: [{ collectionId: "reports" }],
          where: {
            fieldFilter: {
              field: { fieldPath: "status" },
              op: "EQUAL",
              value: { stringValue: "cancelled" },
            },
          },
        },
      }),
    },
  ).catch(() => null);
  if (!response || !response.ok) return 0;

  const rows = await response.json().catch(() => []);
  if (!Array.isArray(rows)) return 0;

  const cutoff = Date.now() - 10 * 24 * 60 * 60 * 1000;
  let purged = 0;
  for (const row of rows.slice(0, 100)) {
    const document = row?.document;
    if (!document?.fields) continue;

    const cancelledAt = document.fields.cancelledAt?.timestampValue;
    const cancelledAtMs = cancelledAt ? Date.parse(cancelledAt) : NaN;
    if (!Number.isFinite(cancelledAtMs) || cancelledAtMs > cutoff) continue;

    const stringList = (raw) =>
      (raw?.arrayValue?.values || [])
        .map((value) => value?.stringValue)
        .filter((value) => typeof value === "string" && value);

    const mediaUrls = [
      ...new Set(
        [
          ...stringList(document.fields.photoUrls),
          ...stringList(document.fields.photoThumbnails),
          document.fields.photoUrl?.stringValue,
          document.fields.thumbnailUrl?.stringValue,
          document.fields.videoUrl?.stringValue,
          document.fields.voiceNoteUrl?.stringValue,
        ].filter((url) => url),
      ),
    ];

    const deleted = await fetch(
      `https://firestore.googleapis.com/v1/${document.name}`,
      {
        method: "DELETE",
        headers: { Authorization: `Bearer ${accessToken}` },
      },
    ).catch(() => null);
    if (!deleted || !deleted.ok) continue;

    if (mediaUrls.length) {
      await destroyCloudinaryUrls(env, mediaUrls);
    }
    purged += 1;
  }
  return purged;
}

// ─── Health check ──────────────────────────────────────────────────────────
//
// GET /health tells the operator which secrets are present and, where
// possible, proves them with a live call. It never returns secret values.
// The Gmail secret check sends an intentionally invalid recipient so the
// Apps Script endpoint reports an auth error or a recipient error, but never
// sends a real email.

const HEALTH_TIMEOUT_MS = 8000;

async function fetchWithTimeout(url, options = {}) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), HEALTH_TIMEOUT_MS);
  try {
    return await fetch(url, { ...options, signal: controller.signal });
  } finally {
    clearTimeout(timer);
  }
}

async function checkDatabaseHealth(env) {
  if (!env.DB) {
    return { ok: false, detail: "DB binding is missing." };
  }
  try {
    const row = await env.DB.prepare("SELECT 1 AS ok").first();
    return Number(row?.ok) === 1
      ? { ok: true }
      : { ok: false, detail: "Database query returned no result." };
  } catch {
    return { ok: false, detail: "Database query failed." };
  }
}

function checkOtpPepperHealth(env) {
  if (!String(env.OTP_PEPPER || "").trim()) {
    return { ok: false, detail: "OTP_PEPPER is not set." };
  }
  return { ok: true };
}

async function checkFirebaseHealth(env) {
  if (!env.FIREBASE_SERVICE_ACCOUNT) {
    if (env.FIREBASE_CLIENT_EMAIL && env.FIREBASE_PRIVATE_KEY) {
      const account = readServiceAccount(env);
      if (!account?.project_id) {
        return { ok: false, detail: "FIREBASE_PROJECT_ID is missing." };
      }
    } else {
      return { ok: false, detail: "FIREBASE_SERVICE_ACCOUNT is not set." };
    }
  } else {
    let parsed = null;
    try {
      parsed = JSON.parse(env.FIREBASE_SERVICE_ACCOUNT);
    } catch {
      return {
        ok: false,
        detail:
          "FIREBASE_SERVICE_ACCOUNT is not valid JSON. Paste the full downloaded service-account JSON file.",
      };
    }
    if (!parsed || !parsed.client_email || !parsed.private_key) {
      return {
        ok: false,
        detail:
          "FIREBASE_SERVICE_ACCOUNT JSON is missing client_email or private_key.",
      };
    }
  }

  const account = readServiceAccount(env);
  if (!account) {
    return {
      ok: false,
      detail: "FIREBASE_SERVICE_ACCOUNT could not be read.",
    };
  }
  if (!account.project_id) {
    return { ok: false, detail: "The service account has no project_id." };
  }

  let accessToken = null;
  try {
    accessToken = await getGoogleAccessToken(env);
  } catch {
    accessToken = null;
  }
  if (!accessToken) {
    return {
      ok: false,
      detail:
        "Google rejected the service account key. Download a fresh key JSON and set it again.",
    };
  }

  try {
    const response = await fetchWithTimeout(
      `https://firestore.googleapis.com/v1/projects/${encodeURIComponent(account.project_id)}/databases/(default)/documents/config?pageSize=1`,
      { headers: { Authorization: `Bearer ${accessToken}` } },
    );
    if (!response.ok) {
      return {
        ok: false,
        detail: `The key works, but Firestore rejected project "${account.project_id}" (status ${response.status}).`,
      };
    }
  } catch {
    return { ok: false, detail: "Could not reach Firestore to test the key." };
  }
  return { ok: true };
}

function checkGmailEndpointHealth(env) {
  const endpoint = String(env.GMAIL_MAIL_ENDPOINT || "").trim();
  if (!endpoint) {
    return { ok: false, detail: "GMAIL_MAIL_ENDPOINT is not set." };
  }
  if (!/^https:\/\/script\.google\.com\/macros\/s\/[^/]+\/exec(\?.*)?$/.test(endpoint)) {
    return {
      ok: false,
      detail:
        "GMAIL_MAIL_ENDPOINT must be the Apps Script Web app URL ending in /exec.",
    };
  }
  return { ok: true };
}

async function checkGmailSecretHealth(env) {
  const endpoint = String(env.GMAIL_MAIL_ENDPOINT || "").trim();
  const secret = String(env.GMAIL_MAIL_SECRET || "").trim();
  if (!secret) {
    return { ok: false, detail: "GMAIL_MAIL_SECRET is not set." };
  }
  if (!checkGmailEndpointHealth(env).ok) {
    return { ok: false, detail: "Fix GMAIL_MAIL_ENDPOINT first." };
  }

  let response;
  try {
    response = await fetchWithTimeout(endpoint, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        apiKey: secret,
        to: "health-check-invalid-recipient",
        subject: "NagarSathi health check",
        text: "This request is rejected before any email is sent.",
      }),
    });
  } catch {
    return {
      ok: false,
      detail: "Could not reach GMAIL_MAIL_ENDPOINT. Check the deployment URL.",
    };
  }

  if (!response.ok) {
    return {
      ok: false,
      detail: `GMAIL_MAIL_ENDPOINT returned status ${response.status}.`,
    };
  }

  const payload = await response.json().catch(() => null);
  if (!payload) {
    return {
      ok: false,
      detail:
        "The mail endpoint did not return JSON. Check that the Web app access is set to Anyone.",
    };
  }
  if (payload.error === "Invalid recipient.") {
    return { ok: true };
  }
  if (payload.error === "Unauthorized.") {
    return {
      ok: false,
      detail:
        "GMAIL_MAIL_SECRET does not match MAIL_API_KEY in the Apps Script properties.",
    };
  }
  return {
    ok: false,
    detail: `The mail endpoint answered: ${String(payload.error || "unexpected response").slice(0, 120)}`,
  };
}

async function checkCloudinaryHealth(env) {
  const cloudName = String(env.CLOUDINARY_CLOUD_NAME || "").trim();
  const apiKey = String(env.CLOUDINARY_API_KEY || "").trim();
  const apiSecret = String(env.CLOUDINARY_API_SECRET || "").trim();
  const missing = [
    !cloudName ? "CLOUDINARY_CLOUD_NAME" : null,
    !apiKey ? "CLOUDINARY_API_KEY" : null,
    !apiSecret ? "CLOUDINARY_API_SECRET" : null,
  ].filter(Boolean);
  if (missing.length) {
    return { ok: false, detail: `Missing secret: ${missing.join(", ")}.` };
  }

  try {
    const response = await fetchWithTimeout(
      `https://api.cloudinary.com/v1_1/${encodeURIComponent(cloudName)}/resources/image?max_results=1`,
      {
        headers: {
          Authorization: `Basic ${btoa(`${apiKey}:${apiSecret}`)}`,
        },
      },
    );
    if (response.ok) {
      const payload = await response.json().catch(() => null);
      if (Array.isArray(payload?.resources)) return { ok: true };
      return { ok: false, detail: "Cloudinary returned an unexpected response." };
    }
    return {
      ok: false,
      detail: `Cloudinary rejected the cloud name or API key/secret (status ${response.status}).`,
    };
  } catch {
    return { ok: false, detail: "Could not reach Cloudinary to test the credentials." };
  }
}

async function healthCheck(env) {
  const [database, firebase, gmailSecret, cloudinary] = await Promise.all([
    checkDatabaseHealth(env),
    checkFirebaseHealth(env),
    checkGmailSecretHealth(env),
    checkCloudinaryHealth(env),
  ]);

  const checks = {
    database,
    firebase,
    otpPepper: checkOtpPepperHealth(env),
    gmailEndpoint: checkGmailEndpointHealth(env),
    gmailSecret,
    cloudinary,
  };
  const ok = Object.values(checks).every((check) => check.ok);

  return json(
    {
      ok,
      service: "nagarsathi-central",
      checks,
      optional: {
        gemini: Boolean(env.GEMINI_API_KEY),
        groq: Boolean(env.GROQ_API_KEY),
      },
    },
    ok ? 200 : 503,
  );
}

export default {
  async scheduled(_event, env) {
    // Expired challenges contain email addresses; do not retain them after
    // their short verification window, including for deleted accounts.
    await env.DB.prepare("DELETE FROM otp_challenges WHERE expires_at <= ?")
      .bind(Date.now()).run();
    // Resume any citizen deletion a failed run left pending.
    await citizenDeletion.retryCitizenDeletions(env);
    // Safety net for accounts deleted straight from the Firebase
    // Console, which never reach the app: their reports are removed
    // instead of surviving as anonymous "Citizen" posts.
    try {
      await citizenDeletion.purgeOrphanedCitizens(env);
    } catch (error) {
      console.error("Orphaned citizen sweep failed.", error?.message || error);
    }
    try {
      await citizenDeletion.releaseStaleHandles(env);
    } catch (error) {
      console.error("Stale username cleanup failed.", error?.message || error);
    }
    try {
      await purgeExpiredWithdrawnReports(env);
    } catch (error) {
      console.error(
        "Expired withdrawal sweep failed.",
        error?.message || error,
      );
    }
    await purgeExpiredRows(env, Date.now());
    await retryPendingExports(env, Date.now());
    // US-27: finish any report push the immediate send could not deliver.
    try {
      await reportStatus.retryPending(env);
    } catch (error) {
      console.error("Push retry sweep failed.", error?.message || error);
    }
    // 7-day moderation holds: remind at day 6, auto-delete at day 7.
    try {
      await moderation.processHolds(env);
    } catch (error) {
      console.error("Moderation hold sweep failed.", error?.message || error);
    }
  },

  async fetch(request, env) {
    if (request.method === "OPTIONS") {
      return json({});
    }

    const url = new URL(request.url);
    if (request.method === "GET") {
      if (url.pathname === "/health" || url.pathname === "/health/") {
        return healthCheck(env);
      }
      const profileMatch = /^\/u\/([A-Za-z0-9._]{1,30})\/?$/.exec(
        url.pathname,
      );
      if (profileMatch) return publicProfile(env, profileMatch[1]);
      const reportMatch = /^\/r\/([A-Za-z0-9_-]{1,100})\/?$/.exec(
        url.pathname,
      );
      if (reportMatch) return publicReport(env, reportMatch[1]);
      if (url.pathname === "/data-export/download") {
        return downloadDataExport(request, env);
      }
      if (
        url.pathname === "/email-preferences" ||
        url.pathname === "/unsubscribe-email"
      ) {
        return reportStatus.emailPreferences(request, env);
      }
      return json({ error: "Not found." }, 404);
    }

    if (request.method !== "POST") {
      return json({ error: "Method not allowed." }, 405);
    }

    if (url.pathname === "/request-email-otp") {
      return requestOtp(request, env);
    }
    if (url.pathname === "/request-admin-otp") {
      return requestOtp(request, env, { digits: 4, purpose: "admin" });
    }
    if (url.pathname === "/verify-email-otp") {
      return verifyOtp(request, env);
    }
    if (url.pathname === "/verify-admin-otp") {
      return verifyOtp(request, env, {
        digits: 4,
        mintToken: false,
        singleUse: true,
      });
    }
    if (url.pathname === "/mark-email-verified") {
      return markEmailVerified(request, env);
    }
    if (url.pathname === "/account-switch-token") {
      return accountSwitchToken(request, env);
    }
    if (url.pathname === "/reports/delete-media") {
      return mediaCleanup.deleteReportMedia(request, env);
    }
    if (url.pathname === "/anonymous/identity") {
      return anonymousIdentity.issueIdentity(request, env);
    }
    if (url.pathname === "/anonymous/reveal") {
      return anonymousIdentity.revealIdentity(request, env);
    }
    if (url.pathname === "/comments/delete") {
      return anonymousIdentity.deleteComment(request, env);
    }
    if (url.pathname === "/admin/delete-staff-account") {
      return deleteStaffAccount(request, env);
    }
    if (url.pathname === "/admin/send-staff-invite") {
      return sendStaffInvite(request, env);
    }
    if (url.pathname === "/delete-citizen-profile") {
      return citizenDeletion.deleteCitizenProfile(request, env);
    }
    if (url.pathname === "/cancel-citizen-deletion") {
      return citizenDeletion.cancelCitizenDeletion(request, env);
    }
    if (url.pathname === "/admin/delete-citizen") {
      return citizenAdmin.deleteCitizenAccount(request, env);
    }
    if (url.pathname === "/admin/delete-feed-post") {
      return feedAdmin.deleteFeedPost(request, env);
    }
    if (url.pathname === "/request-data-export") {
      return requestDataExport(request, env);
    }
    if (url.pathname === "/reports/edit") {
      return reportEdits.editReport(request, env);
    }
    if (url.pathname === "/reports/withdraw") {
      return reportEdits.withdrawReport(request, env);
    }
    if (url.pathname === "/ai/classify-issue") {
      return issueClassifier.classifyIssue(request, env);
    }
    if (url.pathname === "/reports/restore") {
      return reportEdits.restoreReport(request, env);
    }
    if (url.pathname === "/reports/delete") {
      return reportEdits.deleteReport(request, env);
    }
    if (url.pathname === "/reports/reopen") {
      return reportEdits.reopenReport(request, env);
    }
    if (url.pathname === "/reports/status") {
      return reportStatus.updateStatus(request, env);
    }
    if (url.pathname === "/reports/municipality-action") {
      return reportStatus.municipalityAction(request, env);
    }
    if (url.pathname === "/moderation/duplicate-candidates") {
      return moderation.findDuplicateCandidates(request, env);
    }
    if (url.pathname === "/moderation/merge-duplicate") {
      return moderation.mergeDuplicate(request, env);
    }
    if (url.pathname === "/moderation/merge-group") {
      return moderation.mergeGroup(request, env);
    }
    if (url.pathname === "/moderation/history") {
      return moderation.moderationHistory(request, env);
    }
    if (url.pathname === "/moderation/undo-restore") {
      return moderation.undoRestore(request, env);
    }
    if (url.pathname === "/moderation/flag-spam") {
      return moderation.flagReport(request, env);
    }
    if (url.pathname === "/moderation/dispute-flag") {
      return moderation.disputeFlag(request, env);
    }
    if (url.pathname === "/moderation/resolve-dispute") {
      return moderation.resolveDispute(request, env);
    }
    if (url.pathname === "/moderation/duplicate-scan/start") {
      return moderation.startDuplicateScan(request, env);
    }
    if (url.pathname === "/moderation/duplicate-scan/step") {
      return moderation.stepDuplicateScan(request, env);
    }
    if (url.pathname === "/moderation/duplicate-scan/status") {
      return moderation.duplicateScanStatus(request, env);
    }
    if (url.pathname === "/moderation/duplicate-pair/resolve") {
      return moderation.resolveDuplicatePair(request, env);
    }
    if (url.pathname === "/reports/comments") {
      return reportStatus.addComment(request, env);
    }
    if (url.pathname === "/reports/emergency") {
      return reportStatus.dispatchEmergency(request, env);
    }
    if (url.pathname === "/reports/emergency/on-my-way") {
      return reportStatus.onMyWay(request, env);
    }
    if (url.pathname === "/reports/upvote") {
      // Old app builds still send the upvote-only body.
      return reportUpvotes.toggleUpvote(request, env);
    }
    if (url.pathname === "/reports/vote") {
      return reportUpvotes.castVote(request, env);
    }
    if (url.pathname === "/reports/notify") {
      return reportWatchers.setNotify(request, env);
    }
    if (
      url.pathname === "/email-preferences" ||
      url.pathname === "/unsubscribe-email"
    ) {
      return reportStatus.emailPreferences(request, env);
    }
    return json({ error: "Not found." }, 404);
  },
};
