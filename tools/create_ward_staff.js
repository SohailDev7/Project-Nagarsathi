/**
 * Provisions one ward staff account per ward in Kathmandu (KMC, 32 wards) and
 * Lalitpur (LMC, 29 wards).
 *
 * Each ward gets:
 *   - a Firebase Auth email/password user,  kmcward01@nagarsathi.com / kmcward01
 *   - a `ward_officers/{uid}` roster record (what the admin console lists)
 *   - a `staff/{uid}` mirror (what the staff dashboard and Firestore rules read)
 *
 * The schema matches Lib/models/ward_officer.dart and the mirror written by
 * AdminOfficerService, so the app treats these exactly like console-created
 * officers.
 *
 * Usage (needs a service account key with Firebase Auth + Firestore access):
 *   GOOGLE_APPLICATION_CREDENTIALS=/path/key.json node tools/create_ward_staff.js
 *   GOOGLE_APPLICATION_CREDENTIALS=/path/key.json node tools/create_ward_staff.js --dry-run
 *
 * Re-running is safe: an existing account keeps its uid, its password is reset
 * to the ward password, and its Firestore records are rewritten.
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
const MUNICIPALITIES = [
  { code: 'KMC', name: 'Kathmandu Metropolitan City', slug: 'kmcward', wards: 32 },
  { code: 'LMC', name: 'Lalitpur Metropolitan City', slug: 'lmcward', wards: 29 },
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

async function provision(municipality, ward) {
  const padded = String(ward).padStart(2, '0');
  const email = `${municipality.slug}${padded}@${DOMAIN}`;
  const password = `${municipality.slug}${padded}`;
  const fullName = `${municipality.code} Ward ${padded} Officer`;
  const wardLabel = `${municipality.code} · Ward ${ward}`;

  let user = await findUser(email);
  const existed = user != null;

  if (dryRun) {
    return { email, password, wardLabel, uid: user?.uid ?? '(new)', existed };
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

  // The roster record the admin console reads (WardOfficer.toFirestore).
  batch.set(db.collection('ward_officers').doc(user.uid), {
    id: user.uid,
    fullName,
    email,
    emailLower: email.toLowerCase(),
    phoneNumber: '',
    assignedWard: ward,
    municipality: municipality.code,
    municipalityName: municipality.name,
    status: 'active',
    createdAt: now,
    mustChangePassword: false,
  });

  // The mirror the staff dashboard and firestore.rules read.
  batch.set(
    db.collection('staff').doc(user.uid),
    {
      uid: user.uid,
      email,
      name: fullName,
      phone: '',
      role: 'staff',
      active: true,
      mustChangePassword: false,
      assignedWard: ward,
      municipality: municipality.code,
      updatedAt: now,
    },
    { merge: true },
  );

  await batch.commit();
  return { email, password, wardLabel, uid: user.uid, existed };
}

async function main() {
  const done = [];
  for (const municipality of MUNICIPALITIES) {
    for (let ward = 1; ward <= municipality.wards; ward += 1) {
      const result = await provision(municipality, ward);
      done.push(result);
      console.log(
        `${dryRun ? 'would create' : result.existed ? 'updated' : 'created'}  ` +
          `${result.email.padEnd(28)} ${result.wardLabel}`,
      );
    }
  }

  console.log(
    `\n${done.length} ward accounts ${dryRun ? 'planned' : 'ready'} ` +
      `(${MUNICIPALITIES.map((m) => `${m.code} ${m.wards}`).join(', ')}).`,
  );
  if (dryRun) {
    console.log('Dry run only: nothing was written.');
  }
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
