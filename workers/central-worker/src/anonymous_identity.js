// US-35: encrypted identity for anonymous reports and comments.
//
// An anonymous post stores no name, phone, email or Firebase UID. Instead it
// carries two opaque values that only the backend can use:
//
//   * identityCipher — AES-256-GCM ciphertext of the author's identity, bound
//     to the document path so it cannot be copied onto another report or
//     comment. The key lives in the worker secret, never in the app.
//   * identityTag — HMAC-SHA256 of the UID, so the backend can still find,
//     rate-limit and audit one citizen's anonymous posts without exposing who
//     they are. The app can read its own tag from this worker to list and
//     manage its own anonymous posts.
//
// Revealing the identity needs a super admin and is meant for abuse auditing.

const AUTH_BASE = "https://identitytoolkit.googleapis.com/v1";
const FIRESTORE_BASE = "https://firestore.googleapis.com/v1";

const REPORT_ID = /^[A-Za-z0-9_-]{3,128}$/;
const COMMENT_ID = /^[A-Za-z0-9_-]{1,128}$/;

const encoder = new TextEncoder();
const decoder = new TextDecoder();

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

function toBase64(bytes) {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary);
}

function fromBase64(value) {
  const binary = atob(value);
  const bytes = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index += 1) {
    bytes[index] = binary.charCodeAt(index);
  }
  return bytes;
}

async function aesKey(secret) {
  const material = await crypto.subtle.digest(
    "SHA-256",
    encoder.encode(secret),
  );
  return crypto.subtle.importKey("raw", material, { name: "AES-GCM" }, false, [
    "encrypt",
    "decrypt",
  ]);
}

/// The secret used to encrypt anonymous identities. A dedicated
/// `ANONYMOUS_IDENTITY_KEY` is preferred; the export secret and OTP pepper are
/// fallbacks so an already-configured worker keeps working.
export function identitySecret(env) {
  return String(
    env?.ANONYMOUS_IDENTITY_KEY ||
      env?.EXPORT_ENCRYPTION_KEY ||
      env?.OTP_PEPPER ||
      "",
  ).trim();
}

/// Stable, keyed pseudonym for one UID. It cannot be reversed or guessed
/// without the secret, so it is safe to keep on a public report document.
export async function identityTagForUid(secret, uid) {
  const clean = String(uid || "").trim();
  if (!secret || !clean) return "";
  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    "HMAC",
    key,
    encoder.encode(`anonymous-owner:${clean}`),
  );
  return Array.from(new Uint8Array(signature))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

/// The document the encrypted identity belongs to. Binding it this way stops
/// one anonymous post's identity from being copied onto another.
export function bindingFor({ kind, id, reportId }) {
  const cleanId = String(id || "").trim();
  if (kind === "report") return `report:${cleanId}`;
  if (kind === "comment") {
    return `comment:${String(reportId || "").trim()}/${cleanId}`;
  }
  return "";
}

export async function encryptAnonymousIdentity(secret, identity, binding) {
  if (!secret) throw new Error("identity-secret-missing");
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const key = await aesKey(secret);
  const plain = encoder.encode(JSON.stringify(identity));
  const sealed = await crypto.subtle.encrypt(
    {
      name: "AES-GCM",
      iv,
      additionalData: encoder.encode(binding),
    },
    key,
    plain,
  );
  return JSON.stringify({
    v: 1,
    iv: toBase64(iv),
    ct: toBase64(new Uint8Array(sealed)),
  });
}

export async function decryptAnonymousIdentity(secret, token, binding) {
  if (!secret) return null;
  try {
    const envelope = JSON.parse(String(token || ""));
    if (
      !envelope ||
      envelope.v !== 1 ||
      typeof envelope.iv !== "string" ||
      typeof envelope.ct !== "string"
    ) {
      return null;
    }
    const key = await aesKey(secret);
    const plain = await crypto.subtle.decrypt(
      {
        name: "AES-GCM",
        iv: fromBase64(envelope.iv),
        additionalData: encoder.encode(binding),
      },
      key,
      fromBase64(envelope.ct),
    );
    const decoded = JSON.parse(decoder.decode(plain));
    return decoded && typeof decoded === "object" ? decoded : null;
  } catch {
    return null;
  }
}

function fieldString(fields, key) {
  const value = fields?.[key]?.stringValue;
  return typeof value === "string" ? value : "";
}

export function createAnonymousIdentityHandlers({
  projectId,
  accessToken,
  superAdminEmails = new Set(),
  fetch: fetchImpl = (...args) => fetch(...args),
  logger = console,
}) {
  async function readDocument(project, token, path) {
    const response = await fetchImpl(
      `${FIRESTORE_BASE}/projects/${project}/databases/(default)/documents/${path}`,
      { headers: { Authorization: `Bearer ${token}` } },
    ).catch(() => null);
    if (!response || !response.ok) return null;
    const document = await response.json().catch(() => null);
    return document?.fields ? document : null;
  }

  async function callerFor(request, env) {
    const idToken = readBearerToken(request);
    if (!idToken) {
      return { response: json({ error: "Sign in to continue." }, 401) };
    }
    const project = projectId(env);
    const token = project ? await accessToken(env) : null;
    if (!project || !token) {
      return {
        response: json({ error: "This service is not available right now." }, 500),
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
      return {
        response: json({ error: "Your session has expired. Sign in again." }, 401),
      };
    }
    const payload = await lookup.json().catch(() => null);
    const user = Array.isArray(payload?.users) ? payload.users[0] : null;
    if (!user?.localId) {
      return {
        response: json({ error: "Your session has expired. Sign in again." }, 401),
      };
    }
    return {
      uid: String(user.localId),
      projectId: project,
      accessToken: token,
      email: String(user.email || "").trim().toLowerCase(),
      identity: {
        uid: String(user.localId),
        name: String(user.displayName || "").trim(),
        email: String(user.email || "").trim().toLowerCase(),
        phone: String(user.phoneNumber || "").trim(),
      },
    };
  }

  function targetFrom(body) {
    const kind = String(body?.kind || "").trim();
    const id = String(body?.id || "").trim();
    const reportId = String(body?.reportId || "").trim();
    if (kind === "owner") return { kind, id: "", reportId: "" };
    if (kind === "report") {
      if (!REPORT_ID.test(id)) return null;
      return { kind, id, reportId: "" };
    }
    if (kind === "comment") {
      if (!REPORT_ID.test(reportId) || !COMMENT_ID.test(id)) return null;
      return { kind, id, reportId };
    }
    return null;
  }

  async function isSuperAdmin(caller, env) {
    if (!caller.email) return false;
    const config = await readDocument(caller.projectId, caller.accessToken, "config/admins");
    const values = config?.fields?.emails?.arrayValue?.values || [];
    const stored = values
      .map((entry) => String(entry?.stringValue || "").trim().toLowerCase())
      .filter(Boolean);
    if (stored.length > 0) return stored.includes(caller.email);
    return superAdminEmails.has(caller.email);
  }

  /// Mints the encrypted identity and tag for a new anonymous report or
  /// comment. The caller is whoever Firebase says owns the ID token.
  async function issueIdentity(request, env) {
    const caller = await callerFor(request, env);
    if (caller.response) return caller.response;

    const body = await parseJson(request);
    if (!body) return json({ error: "The request could not be read." }, 400);
    const target = targetFrom(body);
    if (!target) return json({ error: "A valid target is required." }, 400);

    const secret = identitySecret(env);
    if (!secret) {
      return json({ error: "Identity protection is not configured." }, 503);
    }

    const tag = await identityTagForUid(secret, caller.uid);
    if (!tag) return json({ error: "Identity protection is not configured." }, 503);
    if (target.kind === "owner") return json({ identityTag: tag });

    const binding = bindingFor(target);
    const cipher = await encryptAnonymousIdentity(
      secret,
      caller.identity,
      binding,
    );
    return json({ identityCipher: cipher, identityTag: tag });
  }

  /// Super-admin only: decrypts the identity behind one anonymous post for
  /// abuse auditing. The action is logged with the admin's UID.
  async function revealIdentity(request, env) {
    const caller = await callerFor(request, env);
    if (caller.response) return caller.response;
    if (!(await isSuperAdmin(caller, env))) {
      return json({ error: "Only a super admin can view this identity." }, 403);
    }

    const body = await parseJson(request);
    if (!body) return json({ error: "The request could not be read." }, 400);
    const target = targetFrom(body);
    if (!target || target.kind === "owner") {
      return json({ error: "A valid target is required." }, 400);
    }

    const secret = identitySecret(env);
    if (!secret) {
      return json({ error: "Identity protection is not configured." }, 503);
    }

    const path =
      target.kind === "report"
        ? `reports/${target.id}`
        : `reports/${target.reportId}/comments/${target.id}`;
    const document = await readDocument(caller.projectId, caller.accessToken, path);
    const cipher = fieldString(document?.fields, "identityCipher");
    if (!cipher) {
      return json({ error: "This post has no anonymous identity on record." }, 404);
    }
    const identity = await decryptAnonymousIdentity(
      secret,
      cipher,
      bindingFor(target),
    );
    if (!identity) {
      return json({ error: "The identity could not be read." }, 500);
    }

    logger.log?.("Anonymous identity revealed for abuse audit.", {
      adminUid: caller.uid,
      kind: target.kind,
      reportId: target.reportId || target.id,
      commentId: target.kind === "comment" ? target.id : "",
    });
    return json({ identity });
  }

  /// Removes one of the caller's own comments. Anonymous comments have no
  /// plain UID for Firestore rules to check, so their owner is proved by the
  /// keyed identity tag here instead.
  async function deleteComment(request, env) {
    const caller = await callerFor(request, env);
    if (caller.response) return caller.response;

    const body = await parseJson(request);
    if (!body) return json({ error: "The request could not be read." }, 400);
    const reportId = String(body?.reportId || "").trim();
    const commentId = String(body?.commentId || "").trim();
    if (!REPORT_ID.test(reportId) || !COMMENT_ID.test(commentId)) {
      return json({ error: "A valid comment is required." }, 400);
    }

    const path = `reports/${reportId}/comments/${commentId}`;
    const document = await readDocument(caller.projectId, caller.accessToken, path);
    if (!document) {
      return json({ error: "This comment is already gone." }, 404);
    }

    const fields = document.fields;
    const anonymous = fields?.isAnonymous?.booleanValue === true;
    let mine = false;
    if (anonymous) {
      const secret = identitySecret(env);
      if (!secret) {
        return json({ error: "Identity protection is not configured." }, 503);
      }
      const tag = await identityTagForUid(secret, caller.uid);
      mine = Boolean(tag) && fieldString(fields, "identityTag") === tag;
    } else {
      mine = fieldString(fields, "authorId") === caller.uid;
    }
    if (!mine) {
      return json({ error: "This comment is not yours." }, 403);
    }

    const write = {
      delete: `projects/${caller.projectId}/databases/(default)/documents/${path}`,
    };
    if (document.updateTime) {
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
        body: JSON.stringify({ writes: [write] }),
      },
    ).catch(() => null);
    if (!response || !response.ok) {
      return json({ error: "Could not delete that comment." }, 502);
    }
    return json({ deleted: true });
  }

  return { issueIdentity, revealIdentity, deleteComment };
}
