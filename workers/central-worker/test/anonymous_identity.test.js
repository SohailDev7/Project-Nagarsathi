import assert from "node:assert/strict";
import test from "node:test";

import {
  decryptAnonymousIdentity,
  encryptAnonymousIdentity,
  identityTagForUid,
  identitySecret,
} from "../src/anonymous_identity.js";

const SECRET = "test-anonymous-identity-secret";
const IDENTITY = {
  uid: "citizen-1",
  name: "Preeti Tamang",
  email: "preeti@example.com",
  phone: "+9779800000000",
};

test("encryptAnonymousIdentity seals the identity and binds it to its document", async () => {
  const token = await encryptAnonymousIdentity(
    SECRET,
    IDENTITY,
    "report:rep_1",
  );
  assert.ok(!token.includes("Preeti"));
  assert.ok(!token.includes("citizen-1"));

  const opened = await decryptAnonymousIdentity(SECRET, token, "report:rep_1");
  assert.deepEqual(opened, IDENTITY);
  assert.equal(
    await decryptAnonymousIdentity(SECRET, token, "report:rep_2"),
    null,
  );
  assert.equal(await decryptAnonymousIdentity("other-secret", token, "report:rep_1"), null);
});

test("identityTagForUid is stable, keyed and hides the UID", async () => {
  const first = await identityTagForUid(SECRET, "citizen-1");
  const again = await identityTagForUid(SECRET, "citizen-1");
  const otherUser = await identityTagForUid(SECRET, "citizen-2");
  const otherSecret = await identityTagForUid("other-secret", "citizen-1");

  assert.match(first, /^[0-9a-f]{64}$/);
  assert.equal(first, again);
  assert.notEqual(first, otherUser);
  assert.notEqual(first, otherSecret);
  assert.ok(!first.includes("citizen-1"));
});

test("identitySecret prefers the dedicated key", () => {
  assert.equal(
    identitySecret({
      ANONYMOUS_IDENTITY_KEY: "dedicated",
      EXPORT_ENCRYPTION_KEY: "export",
      OTP_PEPPER: "pepper",
    }),
    "dedicated",
  );
  assert.equal(identitySecret({ EXPORT_ENCRYPTION_KEY: "export" }), "export");
  assert.equal(identitySecret({}), "");
});
