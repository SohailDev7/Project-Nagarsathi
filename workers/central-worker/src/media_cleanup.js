// Cloudinary cleanup and report media deletion.
// Only report photos and clips are accepted. The report owner may remove
// media on their own report through /reports/delete-media. The super admin
// endpoints use destroyCloudinaryUrls directly after a verified delete.

import { identitySecret, identityTagForUid } from "./anonymous_identity.js";

export function createMediaCleanupHandlers({
  json,
  readBearerToken,
  readServiceAccount,
  getGoogleAccessToken,
  firestoreGetDocument,
}) {
// ─── Cloudinary cleanup ───────────────────────────────────────────────────
//
// Destroying an uploaded asset needs the Cloudinary API secret, which must
// never ship in the app, so the app asks this worker to sign the call. Only
// report photos and clips are accepted, and only the citizen who filed the
// report they belong to may remove them.

function cloudinaryTarget(imageUrl, cloudName) {
  try {
    const url = new URL(String(imageUrl));
    if (url.hostname !== "res.cloudinary.com") return null;
    const parts = url.pathname.split("/").filter(Boolean);
    if (parts[0] !== cloudName) return null;
    const resourceType = parts[1];
    if (resourceType !== "image" && resourceType !== "video") return null;
    if (parts[2] !== "upload") return null;

    let tail = parts.slice(3);
    const versionIndex = tail.findLastIndex((part) => /^v\d+$/.test(part));
    if (versionIndex >= 0) tail = tail.slice(versionIndex + 1);
    const file = tail[tail.length - 1];
    if (!file) return null;

    const dot = file.lastIndexOf(".");
    const publicId = dot > 0 ? file.slice(0, dot) : file;
    const reportMatch = /^report_(.+)_\d+$/.exec(publicId);
    if (!reportMatch) return null;

    return { publicId, resourceType, reportId: reportMatch[1] };
  } catch {
    return null;
  }
}

async function sha1Hex(value) {
  const digest = await crypto.subtle.digest(
    "SHA-1",
    new TextEncoder().encode(value),
  );
  return [...new Uint8Array(digest)]
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

async function deleteReportMedia(request, env) {
  const idToken = readBearerToken(request);
  if (!idToken) return json({ error: "Sign in to continue." }, 401);

  const cloudName = String(env.CLOUDINARY_CLOUD_NAME || "").trim();
  const apiKey = String(env.CLOUDINARY_API_KEY || "").trim();
  const apiSecret = String(env.CLOUDINARY_API_SECRET || "").trim();
  if (!cloudName || !apiKey || !apiSecret) {
    return json({ error: "Media cleanup is not configured." }, 503);
  }

  const account = readServiceAccount(env);
  if (!account?.project_id) {
    return json({ error: "Server is not configured." }, 500);
  }
  const accessToken = await getGoogleAccessToken(env);
  if (!accessToken) {
    return json({ error: "Could not authenticate with Firebase." }, 500);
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
    return json({ error: "Your session has expired. Sign in again." }, 401);
  }

  const payload = await lookup.json().catch(() => null);
  const user = Array.isArray(payload?.users) ? payload.users[0] : null;
  const uid = String(user?.localId || "").trim();
  if (!uid) return json({ error: "Sign in to continue." }, 401);

  const body = await request.json().catch(() => null);
  const urls = Array.isArray(body?.urls)
    ? body.urls.filter((entry) => typeof entry === "string").slice(0, 10)
    : [];
  if (urls.length === 0) return json({ deleted: 0, failed: [] });

  const ownership = new Map();
  const deleted = [];
  const failed = [];
  const timestamp = Math.floor(Date.now() / 1000);

  for (const url of urls) {
    const target = cloudinaryTarget(url, cloudName);
    if (!target) {
      failed.push({ url, reason: "unsupported-url" });
      continue;
    }

    if (!ownership.has(target.reportId)) {
      let mine = false;
      try {
        const document = await firestoreGetDocument(
          env,
          accessToken,
          `reports/${target.reportId}`,
        );
        const owner = document?.fields?.reporterId?.stringValue || null;
        const tag = document?.fields?.identityTag?.stringValue || null;
        mine = owner === uid;
        // US-35: an anonymous report has no plain owner UID, so the keyed
        // identity tag decides whether this citizen filed it.
        if (!mine && tag) {
          const expected = await identityTagForUid(identitySecret(env), uid);
          mine = Boolean(expected) && tag === expected;
        }
      } catch {
        mine = false;
      }
      ownership.set(target.reportId, mine);
    }

    if (!ownership.get(target.reportId)) {
      failed.push({ url, reason: "not-owner" });
      continue;
    }

    const signature = await sha1Hex(
      `public_id=${target.publicId}&timestamp=${timestamp}${apiSecret}`,
    );
    const form = new URLSearchParams({
      public_id: target.publicId,
      timestamp: String(timestamp),
      api_key: apiKey,
      signature,
    });

    try {
      const response = await fetch(
        `https://api.cloudinary.com/v1_1/${cloudName}/${target.resourceType}/destroy`,
        { method: "POST", body: form },
      );
      const result = await response.json().catch(() => null);
      if (response.ok && result?.result === "ok") {
        deleted.push(target.publicId);
      } else if (response.ok && result?.result === "not found") {
        deleted.push(target.publicId);
      } else {
        failed.push({
          url,
          reason: result?.error?.message || `status-${response.status}`,
        });
      }
    } catch (error) {
      failed.push({ url, reason: String(error?.message || error) });
    }
  }

  return json({ deleted: deleted.length, failed });
}

// Signs and performs Cloudinary destroys for report media. Returns the counts
// so a caller (the moderation hold sweep) can keep the report for a retry when
// Cloudinary is configured but some media could not be removed.
async function destroyCloudinaryUrlsChecked(env, urls) {
  const cloudName = String(env.CLOUDINARY_CLOUD_NAME || "").trim();
  const apiKey = String(env.CLOUDINARY_API_KEY || "").trim();
  const apiSecret = String(env.CLOUDINARY_API_SECRET || "").trim();
  if (!cloudName || !apiKey || !apiSecret) {
    return { deleted: 0, failed: 0, configured: false };
  }

  let deleted = 0;
  let failed = 0;
  const timestamp = Math.floor(Date.now() / 1000);
  for (const url of (Array.isArray(urls) ? urls : []).slice(0, 60)) {
    const target = cloudinaryTarget(url, cloudName);
    if (!target) continue;
    const signature = await sha1Hex(
      `public_id=${target.publicId}&timestamp=${timestamp}${apiSecret}`,
    );
    const form = new URLSearchParams({
      public_id: target.publicId,
      timestamp: String(timestamp),
      api_key: apiKey,
      signature,
    });
    try {
      const response = await fetch(
        `https://api.cloudinary.com/v1_1/${cloudName}/${target.resourceType}/destroy`,
        { method: "POST", body: form },
      );
      const result = await response.json().catch(() => null);
      if (
        response.ok &&
        (result?.result === "ok" || result?.result === "not found")
      ) {
        deleted += 1;
      } else {
        failed += 1;
      }
    } catch {
      failed += 1;
    }
  }
  return { deleted, failed, configured: true };
}

async function destroyCloudinaryUrls(env, urls) {
  const result = await destroyCloudinaryUrlsChecked(env, urls);
  return result.deleted;
}

  return {
    cloudinaryTarget,
    sha1Hex,
    deleteReportMedia,
    destroyCloudinaryUrls,
    destroyCloudinaryUrlsChecked,
  };
}
