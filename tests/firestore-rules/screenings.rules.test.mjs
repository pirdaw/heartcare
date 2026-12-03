import test, { after, before, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  Timestamp,
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  orderBy,
  query,
  setDoc,
  updateDoc,
} from 'firebase/firestore';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const TEST_PROJECT_ID = 'demo-heartcare-screenings';
const FIRESTORE_HOST = '127.0.0.1';
const FIRESTORE_PORT = 8080;
const ACTIVE_RULES_PATH = path.resolve(__dirname, '../../firestore.rules');

const PATIENT_A = 'PatientUid_ScrAlpha111';
const PATIENT_B = 'PatientUid_ScrBeta222';
const DOCTOR_UID = 'DoctorUid_Scr333';
const OUTSIDER_UID = 'OutsiderUid_Scr444';
const ADMIN_UID = 'AdminUid_Scr999';

const T_NOW = Timestamp.fromDate(new Date('2026-12-03T12:00:00.000Z'));

let testEnv;

function unauthDb() {
  return testEnv.unauthenticatedContext().firestore();
}

function userDb(uid, claims = {}) {
  return testEnv.authenticatedContext(uid, claims).firestore();
}

function adminDb() {
  return testEnv.authenticatedContext(ADMIN_UID, { admin: true }).firestore();
}

function buildScreeningPayload(uid, docId, overrides = {}) {
  return {
    id: docId,
    userId: uid,
    uid,
    date: '3 Desember 2026 • 19.00',
    screenedAt: '2026-12-03T19:00:00.000',
    screenedAtMillis: 1796300400000,
    timestamp: T_NOW,
    updatedAt: T_NOW,
    status: 'TINGGI',
    classification: 'high',
    riskLevel: 'high',
    title: 'Hasil Skrining: Risiko Tinggi',
    riskProbability: 0.875,
    modelVersion: 'heart-logreg-v1',
    answers: {
      age: '58',
      gender: 'Laki-laki',
      chestPainType: 'Asymptomatic',
      restingBloodPressure: '160',
      cholesterol: '280',
      fastingBloodSugar: 'Ya',
      restingEcg: 'Normal',
      maxHeartRate: '130',
      exerciseAngina: 'Ya',
      oldpeak: '2.5',
      stSlope: 'Flat (Datar)',
      majorVessels: 2,
      thal: 'Reversible defect (Kelainan dapat diperbaiki)',
    },
    screeningData: {
      age: '58',
      gender: 'Laki-laki',
      chestPainType: 'Asymptomatic',
      restingBloodPressure: '160',
      cholesterol: '280',
      fastingBloodSugar: 'Ya',
      restingEcg: 'Normal',
      maxHeartRate: '130',
      exerciseAngina: 'Ya',
      oldpeak: '2.5',
      stSlope: 'Flat (Datar)',
      majorVessels: 2,
      thal: 'Reversible defect (Kelainan dapat diperbaiki)',
    },
    riskResult: {
      level: 'high',
      title: 'RISIKO TINGGI',
      subtitle: 'Terindikasi risiko penyakit jantung',
      description: 'Deskripsi evaluasi skrining.',
      advice: 'Konsultasikan dengan dokter.',
      probability: 0.875,
      modelVersion: 'heart-logreg-v1',
    },
    ...overrides,
  };
}

async function seedData() {
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'users', PATIENT_A), {
      uid: PATIENT_A,
      role: 'patient',
      nama: 'Pasien A',
    });
    await setDoc(doc(db, 'users', PATIENT_B), {
      uid: PATIENT_B,
      role: 'patient',
      nama: 'Pasien B',
    });
    await setDoc(
      doc(db, 'users', PATIENT_A, 'screenings', 'scr_seed_a1'),
      buildScreeningPayload(PATIENT_A, 'scr_seed_a1'),
    );
    await setDoc(
      doc(db, 'users', PATIENT_B, 'screenings', 'scr_seed_b1'),
      buildScreeningPayload(PATIENT_B, 'scr_seed_b1', {
        status: 'RENDAH',
        classification: 'low',
        riskLevel: 'low',
        riskProbability: 0.15,
      }),
    );
  });
}

before(async () => {
  const rules = fs.readFileSync(ACTIVE_RULES_PATH, 'utf8');
  testEnv = await initializeTestEnvironment({
    projectId: TEST_PROJECT_ID,
    firestore: {
      host: FIRESTORE_HOST,
      port: FIRESTORE_PORT,
      rules,
    },
  });
});

after(async () => {
  if (testEnv) {
    await testEnv.cleanup();
  }
});

beforeEach(async () => {
  await testEnv.clearFirestore();
  await seedData();
});

test('1. Pasien berhasil menyimpan hasil skrining ke subkoleksi miliknya di Firestore', async () => {
  const dbA = userDb(PATIENT_A);
  const docId = 'scr-1796300500000';
  const payload = buildScreeningPayload(PATIENT_A, docId);

  await assertSucceeds(
    setDoc(doc(dbA, 'users', PATIENT_A, 'screenings', docId), payload),
  );

  // Penulisan idempoten (merge/overwrite) pada dokumen yang sama tetap diizinkan untuk pemilik
  await assertSucceeds(
    setDoc(
      doc(dbA, 'users', PATIENT_A, 'screenings', docId),
      payload,
      { merge: true },
    ),
  );
});

test('2. Pasien dapat membaca kembali dan mengurutkan riwayat skrining miliknya', async () => {
  const dbA = userDb(PATIENT_A);

  const singleSnap = await assertSucceeds(
    getDoc(doc(dbA, 'users', PATIENT_A, 'screenings', 'scr_seed_a1')),
  );
  assert.equal(singleSnap.exists(), true);
  assert.equal(singleSnap.data().userId, PATIENT_A);
  assert.equal(singleSnap.data().riskProbability, 0.875);

  const orderedSnap = await assertSucceeds(
    getDocs(
      query(
        collection(dbA, 'users', PATIENT_A, 'screenings'),
        orderBy('screenedAtMillis', 'desc'),
      ),
    ),
  );
  assert.equal(orderedSnap.size, 1);
  assert.equal(orderedSnap.docs[0].id, 'scr_seed_a1');
});

test('3. Pasien A, dokter, outsider, dan admin tidak dapat membaca hasil skrining pasien B', async () => {
  const dbA = userDb(PATIENT_A);
  const dbDoctor = userDb(DOCTOR_UID);
  const dbOutsider = userDb(OUTSIDER_UID);
  const dbAdmin = adminDb();

  await assertFails(
    getDoc(doc(dbA, 'users', PATIENT_B, 'screenings', 'scr_seed_b1')),
  );
  await assertFails(
    getDocs(collection(dbA, 'users', PATIENT_B, 'screenings')),
  );

  await assertFails(
    getDoc(doc(dbDoctor, 'users', PATIENT_B, 'screenings', 'scr_seed_b1')),
  );
  await assertFails(
    getDocs(collection(dbDoctor, 'users', PATIENT_B, 'screenings')),
  );

  await assertFails(
    getDoc(doc(dbOutsider, 'users', PATIENT_B, 'screenings', 'scr_seed_b1')),
  );
  await assertFails(
    getDoc(doc(dbAdmin, 'users', PATIENT_B, 'screenings', 'scr_seed_b1')),
  );
  await assertFails(
    getDocs(collection(dbAdmin, 'users', PATIENT_B, 'screenings')),
  );
});

test('4. Pasien A tidak dapat mengubah/menghapus hasil pasien B dan tidak dapat memalsukan kepemilikan field', async () => {
  const dbA = userDb(PATIENT_A);
  const dbAdmin = adminDb();

  // Pasien A dilarang create, update, atau delete dokumen pasien B
  await assertFails(
    setDoc(
      doc(dbA, 'users', PATIENT_B, 'screenings', 'scr_spoof_from_a'),
      buildScreeningPayload(PATIENT_A, 'scr_spoof_from_a'),
    ),
  );
  await assertFails(
    updateDoc(doc(dbA, 'users', PATIENT_B, 'screenings', 'scr_seed_b1'), {
      status: 'TINGGI',
    }),
  );
  await assertFails(
    deleteDoc(doc(dbA, 'users', PATIENT_B, 'screenings', 'scr_seed_b1')),
  );

  // Pasien A dilarang memalsukan field userId/uid/id di subkoleksinya sendiri
  await assertFails(
    setDoc(
      doc(dbA, 'users', PATIENT_A, 'screenings', 'scr_mismatch_uid'),
      buildScreeningPayload(PATIENT_B, 'scr_mismatch_uid'),
    ),
  );
  await assertFails(
    setDoc(
      doc(dbA, 'users', PATIENT_A, 'screenings', 'scr_mismatch_id'),
      buildScreeningPayload(PATIENT_A, 'scr_other_id'),
    ),
  );

  // Admin dilarang menulis atau menghapus hasil skrining pasien
  await assertFails(
    setDoc(
      doc(dbAdmin, 'users', PATIENT_A, 'screenings', 'scr_by_admin'),
      buildScreeningPayload(PATIENT_A, 'scr_by_admin'),
    ),
  );
  await assertFails(
    deleteDoc(doc(dbAdmin, 'users', PATIENT_A, 'screenings', 'scr_seed_a1')),
  );
});

test('5. Pengguna yang belum login ditolak membaca, menyimpan, mengubah, dan menghapus hasil skrining', async () => {
  const dbUnauth = unauthDb();

  await assertFails(
    getDoc(doc(dbUnauth, 'users', PATIENT_A, 'screenings', 'scr_seed_a1')),
  );
  await assertFails(
    getDocs(collection(dbUnauth, 'users', PATIENT_A, 'screenings')),
  );
  await assertFails(
    setDoc(
      doc(dbUnauth, 'users', PATIENT_A, 'screenings', 'scr_unauth'),
      buildScreeningPayload(PATIENT_A, 'scr_unauth'),
    ),
  );
  await assertFails(
    updateDoc(
      doc(dbUnauth, 'users', PATIENT_A, 'screenings', 'scr_seed_a1'),
      { status: 'RENDAH' },
    ),
  );
  await assertFails(
    deleteDoc(doc(dbUnauth, 'users', PATIENT_A, 'screenings', 'scr_seed_a1')),
  );
});
