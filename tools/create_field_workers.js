/**
 * Provisions one field worker account for each municipality's Ward 1.
 *
 * Each worker gets:
 *   - a Firebase Auth email/password user, e.g. kmcworker01@nagarsathi.com
 *   - a `field_workers/{uid}` record with a 6-digit worker ID (`100001`)
 *   - a `staff/{uid}` mirror with role `worker` (staff portal sign-in)
 *
 * Usage (needs a service account key with Firebase Auth + Firestore access):
 *   GOOGLE_APPLICATION_CREDENTIALS=/path/key.json node tools/create_field_workers.js
 *   GOOGLE_APPLICATION_CREDENTIALS=/path/key.json node tools/create_field_workers.js --dry-run
 *
 * Re-running is safe: an existing account keeps its uid, its password is reset
 * to the worker password, and its Firestore records are rewritten.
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

const DOMAIN = 'nagarsathi.com';
// `idBase + ward` gives the 6-digit worker ID, e.g. 100001 for KMC Ward 1.
const MUNICIPALITIES = [
  { code: 'KMC', name: 'Kathmandu Metropolitan City', slug: 'kmc', workerSlug: 'kmcworker', idBase: 100000 },
  { code: 'LMC', name: 'Lalitpur Metropolitan City', slug: 'lmc', workerSlug: 'lmcworker', idBase: 200000 },
];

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

async function findUser(email) {
  try {
    return await auth.getUserByEmail(email);
  } catch (error) {
    if (error.code === 'auth/user-not-found') return null;
    throw error;
  }
}

async function provision(municipality) {
  const ward = 1;
  const padded = String(ward).padStart(2, '0');
  const workerId = String(municipality.idBase + ward);
  const email = `${municipality.workerSlug}${padded}@${DOMAIN}`;
  const password = `${municipality.workerSlug}${padded}`;
  const fullName = `${municipality.code} Ward ${padded} Field Worker`;

  let user = await findUser(email);
  const existed = user != null;

  if (dryRun) {
    return { workerId, email, password, fullName, uid: user?.uid ?? '(new)', existed };
  }

  if (user == null) {
    user = await auth.createUser({
      email,
      password,
      displayName: fullName,
      emailVerified: true,
    });
  } else {
    await auth.updateUser(user.uid, {
      password,
      displayName: fullName,
      emailVerified: true,
    });
  }

  const now = adminFirestore.Timestamp.now();
  const batch = db.batch();

  batch.set(db.collection('field_workers').doc(user.uid), {
    uid: user.uid,
    workerId,
    workerIdLower: workerId.toLowerCase(),
    fullName,
    email,
    emailLower: email.toLowerCase(),
    phoneNumber: '',
    assignedWard: ward,
    municipality: municipality.code,
    status: 'active',
    active: true,
    emailVerified: true,
    phoneVerified: false,
    mustChangePassword: false,
    createdAt: now,
  });

  batch.set(
    db.collection('staff').doc(user.uid),
    {
      uid: user.uid,
      email,
      name: fullName,
      phone: '',
      role: 'worker',
      accountType: 'worker',
      workerId,
      active: true,
      emailVerified: true,
      phoneVerified: false,
      mustChangePassword: false,
      assignedWard: ward,
      municipality: municipality.code,
      updatedAt: now,
    },
    { merge: true },
  );

  await batch.commit();
  return { workerId, email, password, fullName, uid: user.uid, existed };
}

async function main() {
  const done = [];
  for (const municipality of MUNICIPALITIES) {
    const result = await provision(municipality);
    done.push(result);
    console.log(
      `${dryRun ? 'would create' : result.existed ? 'updated' : 'created'}  ` +
        `${result.workerId.padEnd(8)} ${result.email.padEnd(28)} ` +
        `(password: ${result.password})`,
    );
  }

  console.log(
    `\n${done.length} worker accounts ${dryRun ? 'planned' : 'ready'}.`,
  );
  if (dryRun) {
    console.log('Dry run only: nothing was written.');
  }
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
