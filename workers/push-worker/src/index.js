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

const EVENTS = new Set([
  "report_submitted",
  "report_accepted",
  "report_rejected",
  "report_resolved",
  "report_comment",
  "report_update",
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
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email);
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

async function sendEmail(env, to, subject, text) {
  if (!isValidEmail(to)) return false;

  const endpoint = String(env.GMAIL_MAIL_ENDPOINT || "").trim();
  const secret = String(env.GMAIL_MAIL_SECRET || "").trim();
  if (endpoint && secret) {
    const response = await fetch(endpoint, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ apiKey: secret, to, subject, text }),
    });
    if (!response.ok) return false;
    const payload = await response.json().catch(() => null);
    return payload?.sent === true;
  }

  // Second option: Resend, when an API key is configured instead.
  const resendKey = String(env.RESEND_API_KEY || "").trim();
  if (!resendKey) return false;
  const from = String(env.RESEND_FROM_EMAIL || "NagarSathi <onboarding@resend.dev>").trim();
  const response = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${resendKey}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ from, to: [to], subject, text }),
  });
  return response.ok;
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
    const staffDoc = await getDocument("staff", callerUid, accessToken);
    const fields = staffDoc?.fields;
    const active = fields?.active?.booleanValue === true;
    const role = stringField(fields, "role");
    if (!active || (role !== "staff" && role !== "admin")) {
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
      };
    } catch {
      report = null;
    }
  }

  const copy = reportCopy(event, report);
  const title = String(body?.title || copy.title).slice(0, 120);
  const bodyText = String(body?.body || copy.body).slice(0, 400);
  const version = String(body?.version || "").trim();

  const data = {
    type: event,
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

  // Push off still gets a silent data message, so the bell fills. Email is only
  // sent when the citizen chose it.
  let emailed = false;
  if (channels.includes("email") && email) {
    emailed = await sendEmail(
      env,
      email,
      `NagarSathi · ${title}`,
      `${bodyText}\n\nOpen NagarSathi to see the details.`
    ).catch(() => false);
  }

  return json({
    ok: true,
    pushed: fcm.delivered,
    emailed,
    pushEnabled: channels.includes("push"),
  });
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
    if (request.method === "POST" && url.pathname === "/notify") {
      try {
        return await handleNotify(request, env);
      } catch (error) {
        return json({ error: String(error?.message || error) }, 500);
      }
    }
    return json({ error: "Not found." }, 404);
  },
};
