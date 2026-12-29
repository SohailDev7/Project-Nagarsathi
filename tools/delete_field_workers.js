/**
 * Removes every field worker account and record.
 *
 * Field workers were removed from the app. This script cleans up the accounts
 * created earlier by tools/create_field_workers.js (or the super admin
 * console). For every `field_workers/{uid}` document it deletes:
 *
 *   - the `field_workers/{uid}` document
 *   - an old `staff/{uid}` mirror, when one exists
 *   - the Firebase Auth email/password account, when one exists
 *
 * Reports that were assigned to a worker stay in the feed.
 *
 * Usage (needs a service account key with Firebase Auth + Firestore access):
 *   GOOGLE_APPLICATION_CREDENTIALS=/path/key.json node tools/delete_field_workers.js
 *   GOOGLE_APPLICATION_CREDENTIALS=/path/key.json node tools/delete_field_workers.js --dry-run
 *
 * Re-running is safe: missing records and missing Auth users are skipped.
 */
const fs = require('node:fs');
const path = require('node:path');

let adminApp;
let adminAuth;
let adminFirestore;
try {
  adminApp = require('firebase-admin/app');
  adminAuth = require('firebase-admin/auth');
  adminFirestore = require('firebase-admin/firestore');
} catch {
  console.error(
    'firebase-admin is not installed. Run:\n' +
      '  npm install --no-save firebase-admin\n' +
      'or set NODE_PATH to a folder that contains it.',
  );
  process.exit(1);
}

const dryRun = process.argv.includes('--dry-run');
const keyPath = process.env.GOOGLE_APPLICATION_CREDENTIALS;

if (!keyPath) {
  console.error(
    'Set GOOGLE_APPLICATION_CREDENTIALS to the service account JSON path.',
  );
  process.exit(1);
}

const key = JSON.parse(fs.readFileSync(path.resolve(keyPath), 'utf8'));
adminApp.initializeApp({
  credential: adminApp.cert(key),
  projectId: key.project_id,
});

const auth = adminAuth.getAuth();
const db = adminFirestore.getFirestore();

async function deleteAuthUser(uid, email) {
  try {
    await auth.deleteUser(uid);
    return 'auth account';
  } catch (error) {
    if (error.code === 'auth/user-not-found' && email) {
      try {
        const user = await auth.getUserByEmail(email);
        await auth.deleteUser(user.uid);
        return 'auth account';
      } catch (inner) {
        if (inner.code === 'auth/user-not-found') return '';
        throw inner;
      }
    }
    if (error.code === 'auth/user-not-found') return '';
    throw error;
  }
}

async function cleanUp() {
  const snapshot = await db.collection('field_workers').get();
  const results = [];

  for (const doc of snapshot.docs) {
    const data = doc.data() || {};
    const uid = doc.id;
    const email = typeof data.email === 'string' ? data.email : '';

    if (dryRun) {
      results.push({ uid, email, existed: true });
      continue;
    }

    const removed = [];
    await doc.ref.delete();
    removed.push('field_workers record');

    const staffRef = db.collection('staff').doc(uid);
    const staffDoc = await staffRef.get();
    if (staffDoc.exists) {
      await staffRef.delete();
      removed.push('staff mirror');
    }

    const authResult = await deleteAuthUser(uid, email);
    if (authResult) removed.push(authResult);

    results.push({ uid, email, removed });
  }

  console.log(
    `${dryRun ? 'would delete' : 'deleted'} ${results.length} field worker ` +
      `record${results.length === 1 ? '' : 's'}.`,
  );
  for (const result of results) {
    console.log(
      `  ${result.uid.padEnd(32)} ${result.email.padEnd(32)} ` +
        `${dryRun ? '' : `(${result.removed.join(', ')})`}`,
    );
  }
  if (dryRun) {
    console.log('Dry run only: nothing was deleted.');
  }
}

cleanUp().catch((error) => {
  console.error(error);
  process.exit(1);
});
