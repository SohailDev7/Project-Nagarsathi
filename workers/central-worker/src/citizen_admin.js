// Super admin citizen account deletion.
// Deletes the sign-in account and every report, comment, like and media it
// owns in one request. The cron sweep is the safety net for console deletes.

export function createCitizenAdminHandlers({
  json,
  parseJson,
  readServiceAccount,
  getGoogleAccessToken,
  verifyStaffManager,
  isValidEmail,
  findFirebaseUser,
  citizenDeletion,
}) {
// ─── Citizen account deletion (super admin) ──────────────────────────────
//
// Deleting the sign-in account in the Firebase Console never calls the app,
// so the reports it left behind stayed in the feed as anonymous "Citizen"
// posts. This endpoint deletes the account and everything it owns in one
// request; the cron sweep is the safety net for console deletions.

async function findCitizenUidByEmail(env, accessToken, email) {
  const account = readServiceAccount(env);
  if (!account?.project_id || !email) return null;

  for (const fieldPath of ["emailLower", "email"]) {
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
            from: [{ collectionId: "users" }],
            where: {
              fieldFilter: {
                field: { fieldPath },
                op: "EQUAL",
                value: { stringValue: email },
              },
            },
            limit: 1,
          },
        }),
      },
    );
    if (!response.ok) continue;
    const rows = await response.json().catch(() => []);
    const name = Array.isArray(rows)
      ? rows.find((row) => row?.document?.name)?.document?.name
      : null;
    const marker = "/documents/users/";
    const index = String(name || "").indexOf(marker);
    if (index >= 0) {
      return String(name).slice(index + marker.length);
    }
  }
  return null;
}

async function deleteCitizenAccount(request, env) {
  const accessToken = await getGoogleAccessToken(env);
  if (!accessToken) {
    return json({ error: "Server is not configured." }, 500);
  }

  const caller = await verifyStaffManager(request, env, accessToken);
  if (caller.error) return caller.error;

  const body = await parseJson(request);
  if (body?.confirm !== true) {
    return json({ error: "Confirm permanent account deletion." }, 400);
  }

  const requestedUid = String(body?.uid || "").trim();
  const email = String(body?.email || "").trim().toLowerCase();
  if (!requestedUid && !isValidEmail(email)) {
    return json({ error: "Provide the citizen email or uid." }, 400);
  }

  // The account may already be gone (deleted in the console); its profile
  // is then the only way back to the reports it left behind.
  const targetUid =
    requestedUid ||
    (await findFirebaseUser(env, accessToken, email)) ||
    (await findCitizenUidByEmail(env, accessToken, email));
  if (!targetUid) {
    return json(
      { error: "No citizen account or reports were found for that address." },
      404,
    );
  }

  try {
    const result = await citizenDeletion.purgeCitizenAccount(env, targetUid);
    if (!result.deleted) {
      return json(
        {
          error:
            "The account has more content than one run can remove. Try again in a few minutes.",
        },
        503,
      );
    }
    return json({ deleted: true, ...result });
  } catch (error) {
    console.error("Citizen account deletion failed.", error?.message || error);
    return json(
      { error: "Could not delete the citizen account. Please try again." },
      500,
    );
  }
}


  return {
    findCitizenUidByEmail,
    deleteCitizenAccount,
  };
}
