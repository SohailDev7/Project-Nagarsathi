import { test } from "node:test";
import assert from "node:assert/strict";
import {
  createSign,
  generateKeyPairSync,
  randomUUID,
} from "node:crypto";
import {
  clearSigningKeyCache,
  verifyFirebaseIdToken,
} from "../src/firebase_auth.js";

const PROJECT_ID = "nagar-sathi-23080";
const env = { FIREBASE_PROJECT_ID: PROJECT_ID };

function base64Url(value) {
  return Buffer.from(value)
    .toString("base64")
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "");
}

function makeKey() {
  const { privateKey, publicKey } = generateKeyPairSync("rsa", {
    modulusLength: 2048,
  });
  const jwk = publicKey.export({ format: "jwk" });
  return { privateKey, jwk, kid: randomUUID() };
}

function token(key, payload, { kid = key.kid, alg = "RS256" } = {}) {
  const header = base64Url(JSON.stringify({ alg, kid, typ: "JWT" }));
  const body = base64Url(JSON.stringify(payload));
  const signingInput = `${header}.${body}`;
  const signature = createSign("RSA-SHA256")
    .update(signingInput)
    .sign(key.privateKey);
  return `${signingInput}.${base64Url(signature)}`;
}

function keystore(key) {
  return async () =>
    new Response(JSON.stringify({ keys: [{ ...key.jwk, kid: key.kid }] }), {
      status: 200,
    });
}

function claims(overrides = {}) {
  const now = Math.floor(Date.now() / 1000);
  return {
    iss: `https://securetoken.google.com/${PROJECT_ID}`,
    aud: PROJECT_ID,
    sub: "uid-1",
    iat: now - 10,
    exp: now + 3600,
    ...overrides,
  };
}

test("a token signed by Firebase becomes the caller uid", async () => {
  clearSigningKeyCache();
  const key = makeKey();
  const result = await verifyFirebaseIdToken(env, token(key, claims()), {
    fetch: keystore(key),
  });
  assert.equal(result.uid, "uid-1");
  assert.equal(result.error, undefined);
});

test("a token signed by another key is refused", async () => {
  clearSigningKeyCache();
  const key = makeKey();
  const other = makeKey();
  const result = await verifyFirebaseIdToken(
    env,
    token(other, claims(), { kid: key.kid }),
    { fetch: keystore(key) },
  );
  assert.equal(result.status, 401);
});

test("a token for another project is refused", async () => {
  clearSigningKeyCache();
  const key = makeKey();
  const result = await verifyFirebaseIdToken(
    env,
    token(key, claims({ aud: "someone-else" })),
    { fetch: keystore(key) },
  );
  assert.equal(result.status, 401);
});

test("an expired token is refused", async () => {
  clearSigningKeyCache();
  const key = makeKey();
  const now = Math.floor(Date.now() / 1000);
  const result = await verifyFirebaseIdToken(
    env,
    token(key, claims({ iat: now - 7200, exp: now - 3600 })),
    { fetch: keystore(key) },
  );
  assert.equal(result.status, 401);
});

test("a token signed with none is refused before any key is fetched", async () => {
  clearSigningKeyCache();
  const key = makeKey();
  let fetched = 0;
  const result = await verifyFirebaseIdToken(
    env,
    token(key, claims(), { alg: "none" }),
    {
      fetch: async () => {
        fetched += 1;
        return keystore(key)();
      },
    },
  );
  assert.equal(result.status, 401);
  assert.equal(fetched, 0);
});

test("garbage is refused", async () => {
  clearSigningKeyCache();
  const result = await verifyFirebaseIdToken(env, "not-a-token", {
    fetch: keystore(makeKey()),
  });
  assert.equal(result.status, 401);
});

test("a deployment without a project id fails loudly", async () => {
  const key = makeKey();
  const result = await verifyFirebaseIdToken({}, token(key, claims()), {
    fetch: keystore(key),
  });
  assert.equal(result.status, 500);
});

test("an unreachable keystore is a service error, not a refusal", async () => {
  clearSigningKeyCache();
  const key = makeKey();
  const result = await verifyFirebaseIdToken(env, token(key, claims()), {
    fetch: async () => new Response("nope", { status: 500 }),
  });
  assert.equal(result.status, 503);
});
