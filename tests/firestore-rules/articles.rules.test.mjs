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
  query,
  setDoc,
  updateDoc,
  where,
} from 'firebase/firestore';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const TEST_PROJECT_ID = 'demo-heartcare-rules-test';
const PROD_PROJECT_ID = 'heart-care-firebase-d19a0';
const FIRESTORE_HOST = '127.0.0.1';
const FIRESTORE_PORT = 8080;
const DRAFT_RULES_PATH = path.resolve(
  __dirname,
  '../../firestore.rules.stage-1b-1-2b.draft',
);

const ADMIN_UID = 'admin_uid_001';
const PATIENT_UID = 'patient_uid_001';
const DOCTOR_UID = 'doctor_uid_001';
const SPOOF_ADMIN_UID = 'spoof_admin_uid_001';

const T_CREATED = Timestamp.fromDate(new Date('2026-11-01T08:00:00.000Z'));
const T_PUBLISHED = Timestamp.fromDate(new Date('2026-11-15T09:00:00.000Z'));
const T_UPDATED_1 = Timestamp.fromDate(new Date('2026-11-16T10:00:00.000Z'));
const T_UPDATED_2 = Timestamp.fromDate(new Date('2026-11-20T11:00:00.000Z'));

function buildArticlePayload(overrides = {}) {
  return {
    title: 'Panduan Kesehatan Jantung Koroner',
    category: 'Penyakit Jantung',
    summary: 'Ringkasan edukasi kardiovaskular untuk pasien.',
    content: 'Konten lengkap panduan pencegahan penyakit jantung.',
    imageUrl: null,
    readDuration: 5,
    status: 'draft',
    authorName: 'dr. Valent, Sp.JP',
    authorUid: ADMIN_UID,
    dateFormatted: '01 November 2026',
    createdAt: T_CREATED,
    publishedAt: null,
    updatedAt: T_CREATED,
    ...overrides,
  };
}

let testEnv;

function unauthDb() {
  return testEnv.unauthenticatedContext().firestore();
}

function patientDb() {
  return testEnv.authenticatedContext(PATIENT_UID, { role: 'patient' }).firestore();
}

function doctorDb() {
  return testEnv.authenticatedContext(DOCTOR_UID, { role: 'doctor' }).firestore();
}

function spoofAdminDb() {
  return testEnv.authenticatedContext(SPOOF_ADMIN_UID).firestore();
}

function adminDb(uid = ADMIN_UID) {
  return testEnv.authenticatedContext(uid, { admin: true }).firestore();
}

async function seedArticle(id, overrides = {}) {
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'articles', id), buildArticlePayload(overrides));
  });
}

async function seedUsers() {
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'users', PATIENT_UID), {
      uid: PATIENT_UID,
      role: 'patient',
      nama: 'Pasien Uji',
    });
    await setDoc(doc(db, 'users', DOCTOR_UID), {
      uid: DOCTOR_UID,
      role: 'doctor',
      nama: 'dr. Dokter Uji, Sp.JP',
    });
    await setDoc(doc(db, 'users', SPOOF_ADMIN_UID), {
      uid: SPOOF_ADMIN_UID,
      role: 'admin',
      nama: 'User Spoof Admin Firestore',
    });
  });
}

before(async () => {
  assert.notEqual(TEST_PROJECT_ID, PROD_PROJECT_ID);
  assert.ok(
    fs.existsSync(DRAFT_RULES_PATH),
    'firestore.rules.stage-1b-1-2b.draft harus ada',
  );

  const rules = fs.readFileSync(DRAFT_RULES_PATH, 'utf8');
  testEnv = await initializeTestEnvironment({
    projectId: TEST_PROJECT_ID,
    firestore: {
      host: FIRESTORE_HOST,
      port: FIRESTORE_PORT,
      rules,
    },
  });
});

beforeEach(async () => {
  await testEnv.clearFirestore();
  await seedUsers();
});

after(async () => {
  if (testEnv) {
    await testEnv.cleanup();
  }
});

// ============================================================================
// 1. AUTHENTICATION & AUTHORIZATION (E1 - E8)
// ============================================================================

test('E1: unauthenticated user tidak dapat membaca artikel (get maupun list)', async () => {
  await seedArticle('art_pub_1', {
    status: 'published',
    publishedAt: T_PUBLISHED,
    dateFormatted: '15 November 2026',
  });
  await seedArticle('art_draft_1', { status: 'draft' });

  const db = unauthDb();
  await assertFails(getDoc(doc(db, 'articles', 'art_pub_1')));
  await assertFails(getDoc(doc(db, 'articles', 'art_draft_1')));
  await assertFails(
    getDocs(query(collection(db, 'articles'), where('status', '==', 'published'))),
  );
});

test('E2: patient dapat membaca artikel published', async () => {
  await seedArticle('art_pub_1', {
    status: 'published',
    publishedAt: T_PUBLISHED,
    dateFormatted: '15 November 2026',
  });

  const snap = await assertSucceeds(getDoc(doc(patientDb(), 'articles', 'art_pub_1')));
  assert.equal(snap.exists(), true);
  assert.equal(snap.data().status, 'published');
});

test('E3: patient tidak dapat membaca artikel draft', async () => {
  await seedArticle('art_draft_1', { status: 'draft' });
  await assertFails(getDoc(doc(patientDb(), 'articles', 'art_draft_1')));
});

test('E4: patient tidak dapat membaca artikel archived', async () => {
  await seedArticle('art_arc_1', {
    status: 'archived',
    publishedAt: T_PUBLISHED,
    dateFormatted: '15 November 2026',
  });
  await assertFails(getDoc(doc(patientDb(), 'articles', 'art_arc_1')));
});

test('E5: doctor dapat membaca artikel published', async () => {
  await seedArticle('art_pub_1', {
    status: 'published',
    publishedAt: T_PUBLISHED,
    dateFormatted: '15 November 2026',
  });
  const snap = await assertSucceeds(getDoc(doc(doctorDb(), 'articles', 'art_pub_1')));
  assert.equal(snap.exists(), true);
});

test('E6: doctor tidak dapat membaca artikel draft atau archived', async () => {
  await seedArticle('art_draft_1', { status: 'draft' });
  await seedArticle('art_arc_1', {
    status: 'archived',
    publishedAt: T_PUBLISHED,
    dateFormatted: '15 November 2026',
  });

  await assertFails(getDoc(doc(doctorDb(), 'articles', 'art_draft_1')));
  await assertFails(getDoc(doc(doctorDb(), 'articles', 'art_arc_1')));
});

test('E7: Admin dengan Custom Claim admin: true dapat membaca semua status', async () => {
  await seedArticle('art_draft_1', { status: 'draft' });
  await seedArticle('art_pub_1', {
    status: 'published',
    publishedAt: T_PUBLISHED,
    dateFormatted: '15 November 2026',
  });
  await seedArticle('art_arc_1', {
    status: 'archived',
    publishedAt: T_PUBLISHED,
    dateFormatted: '15 November 2026',
  });

  const db = adminDb();
  assert.equal((await assertSucceeds(getDoc(doc(db, 'articles', 'art_draft_1')))).data().status, 'draft');
  assert.equal((await assertSucceeds(getDoc(doc(db, 'articles', 'art_pub_1')))).data().status, 'published');
  assert.equal((await assertSucceeds(getDoc(doc(db, 'articles', 'art_arc_1')))).data().status, 'archived');
});

test('E8: akun dengan Firestore role: admin tetapi tanpa Custom Claim tidak memperoleh hak Admin', async () => {
  await seedArticle('art_draft_1', { status: 'draft' });
  await seedArticle('art_arc_1', {
    status: 'archived',
    publishedAt: T_PUBLISHED,
    dateFormatted: '15 November 2026',
  });
  await seedArticle('art_pub_1', {
    status: 'published',
    publishedAt: T_PUBLISHED,
    dateFormatted: '15 November 2026',
  });

  const db = spoofAdminDb();
  // Hanya boleh baca published, ditolak untuk draft/archived dan semua write
  await assertSucceeds(getDoc(doc(db, 'articles', 'art_pub_1')));
  await assertFails(getDoc(doc(db, 'articles', 'art_draft_1')));
  await assertFails(getDoc(doc(db, 'articles', 'art_arc_1')));
  await assertFails(
    setDoc(doc(db, 'articles', 'art_spoof_new'), buildArticlePayload({ authorUid: SPOOF_ADMIN_UID })),
  );
  await assertFails(updateDoc(doc(db, 'articles', 'art_pub_1'), { title: 'Diretas' }));
  await assertFails(deleteDoc(doc(db, 'articles', 'art_arc_1')));
});

// ============================================================================
// 2. CREATE & SCHEMA VALIDATION (E9 - E19)
// ============================================================================

test('E9: Admin dapat membuat artikel draft dengan schema valid (termasuk imageUrl null atau string)', async () => {
  const db = adminDb();
  await assertSucceeds(setDoc(doc(db, 'articles', 'art_new_draft_null_img'), buildArticlePayload()));
  await assertSucceeds(
    setDoc(
      doc(db, 'articles', 'art_new_draft_with_img'),
      buildArticlePayload({ imageUrl: 'https://example.com/heart.jpg' }),
    ),
  );
});

test('E10: Admin dapat membuat artikel published dengan schema valid', async () => {
  await assertSucceeds(
    setDoc(
      doc(adminDb(), 'articles', 'art_new_pub'),
      buildArticlePayload({
        status: 'published',
        publishedAt: T_PUBLISHED,
        dateFormatted: '15 November 2026',
        updatedAt: T_PUBLISHED,
      }),
    ),
  );
});

test('E11: Admin tidak dapat membuat artikel langsung berstatus archived', async () => {
  await assertFails(
    setDoc(
      doc(adminDb(), 'articles', 'art_new_arc'),
      buildArticlePayload({
        status: 'archived',
        publishedAt: T_PUBLISHED,
      }),
    ),
  );
});

test('E12: non-admin (unauth, patient, doctor) tidak dapat membuat artikel', async () => {
  await assertFails(setDoc(doc(unauthDb(), 'articles', 'a1'), buildArticlePayload()));
  await assertFails(
    setDoc(doc(patientDb(), 'articles', 'a2'), buildArticlePayload({ authorUid: PATIENT_UID })),
  );
  await assertFails(
    setDoc(doc(doctorDb(), 'articles', 'a3'), buildArticlePayload({ authorUid: DOCTOR_UID })),
  );
});

test('E13: artikel dengan field wajib hilang ditolak', async () => {
  const db = adminDb();
  for (const missingField of ['title', 'category', 'summary', 'content', 'imageUrl', 'publishedAt', 'readDuration', 'authorUid']) {
    const payload = buildArticlePayload();
    delete payload[missingField];
    await assertFails(setDoc(doc(db, 'articles', `missing_${missingField}`), payload));
  }
});

test('E14: artikel dengan field tambahan tidak diizinkan ditolak (create & update)', async () => {
  const db = adminDb();
  await assertFails(
    setDoc(doc(db, 'articles', 'art_extra_create'), buildArticlePayload({ extraField: 'illegal' })),
  );

  await seedArticle('art_extra_target', { status: 'draft' });
  await assertFails(
    setDoc(
      doc(db, 'articles', 'art_extra_target'),
      buildArticlePayload({ title: 'Edit Valid', extraField: 'illegal', updatedAt: T_UPDATED_1 }),
    ),
  );
});

test('E15: tipe data salah atau string kosong/whitespace ditolak', async () => {
  const db = adminDb();
  await assertFails(setDoc(doc(db, 'articles', 'bad_dur_str'), buildArticlePayload({ readDuration: '5' })));
  await assertFails(setDoc(doc(db, 'articles', 'bad_dur_float'), buildArticlePayload({ readDuration: 5.5 })));
  await assertFails(setDoc(doc(db, 'articles', 'bad_title_num'), buildArticlePayload({ title: 12345 })));
  await assertFails(setDoc(doc(db, 'articles', 'bad_title_ws'), buildArticlePayload({ title: '   ' })));
  await assertFails(setDoc(doc(db, 'articles', 'bad_img_empty'), buildArticlePayload({ imageUrl: '' })));
  await assertFails(setDoc(doc(db, 'articles', 'bad_ts_str'), buildArticlePayload({ createdAt: '2026-11-01' })));
  await assertFails(setDoc(doc(db, 'articles', 'bad_status'), buildArticlePayload({ status: 'pending' })));
});

test('E16: readDuration <= 0 ditolak', async () => {
  const db = adminDb();
  await assertFails(setDoc(doc(db, 'articles', 'dur_zero'), buildArticlePayload({ readDuration: 0 })));
  await assertFails(setDoc(doc(db, 'articles', 'dur_neg'), buildArticlePayload({ readDuration: -2 })));
});

test('E17: authorUid yang tidak sama dengan UID Admin saat create ditolak', async () => {
  await assertFails(
    setDoc(
      doc(adminDb(ADMIN_UID), 'articles', 'spoof_author'),
      buildArticlePayload({ authorUid: 'other_admin_uid' }),
    ),
  );
});

test('E18: draft dengan publishedAt tidak null ditolak', async () => {
  await assertFails(
    setDoc(
      doc(adminDb(), 'articles', 'draft_with_pub_ts'),
      buildArticlePayload({ status: 'draft', publishedAt: T_PUBLISHED }),
    ),
  );
});

test('E19: published dengan publishedAt null atau bukan timestamp ditolak', async () => {
  const db = adminDb();
  await assertFails(
    setDoc(doc(db, 'articles', 'pub_null_ts'), buildArticlePayload({ status: 'published', publishedAt: null })),
  );
  await assertFails(
    setDoc(doc(db, 'articles', 'pub_str_ts'), buildArticlePayload({ status: 'published', publishedAt: '2026-11-15' })),
  );
});

// ============================================================================
// 3. UPDATE & LIFECYCLE TRANSITIONS (E20 - E30)
// ============================================================================

test('E20: Admin dapat mengedit draft dengan metadata immutable tetap sama', async () => {
  await seedArticle('art_edit_draft', { status: 'draft' });
  await assertSucceeds(
    updateDoc(
      doc(adminDb(), 'articles', 'art_edit_draft'),
      buildArticlePayload({
        title: 'Judul Draft Diperbarui',
        content: 'Konten draft diperbarui.',
        updatedAt: T_UPDATED_1,
      }),
    ),
  );
});

test('E21: Admin dapat memublikasikan draft (draft -> published)', async () => {
  await seedArticle('art_pub_flow', { status: 'draft' });
  await assertSucceeds(
    updateDoc(
      doc(adminDb(), 'articles', 'art_pub_flow'),
      buildArticlePayload({
        status: 'published',
        publishedAt: T_PUBLISHED,
        dateFormatted: '15 November 2026',
        updatedAt: T_PUBLISHED,
      }),
    ),
  );
});

test('E22: transisi ilegal draft -> archived ditolak oleh Rules', async () => {
  await seedArticle('art_draft_to_arc', { status: 'draft' });
  await assertFails(
    updateDoc(
      doc(adminDb(), 'articles', 'art_draft_to_arc'),
      buildArticlePayload({
        status: 'archived',
        updatedAt: T_UPDATED_1,
      }),
    ),
  );
});

test('E23: transisi published -> archived diizinkan dengan metadata terjaga', async () => {
  await seedArticle('art_pub_to_arc', {
    status: 'published',
    publishedAt: T_PUBLISHED,
    dateFormatted: '15 November 2026',
  });
  await assertSucceeds(
    updateDoc(
      doc(adminDb(), 'articles', 'art_pub_to_arc'),
      buildArticlePayload({
        status: 'archived',
        publishedAt: T_PUBLISHED,
        dateFormatted: '15 November 2026',
        updatedAt: T_UPDATED_1,
      }),
    ),
  );
});

test('E24: transisi ilegal archived -> published ditolak oleh Rules', async () => {
  await seedArticle('art_arc_to_pub', {
    status: 'archived',
    publishedAt: T_PUBLISHED,
    dateFormatted: '15 November 2026',
  });
  await assertFails(
    updateDoc(
      doc(adminDb(), 'articles', 'art_arc_to_pub'),
      buildArticlePayload({
        status: 'published',
        publishedAt: T_PUBLISHED,
        dateFormatted: '15 November 2026',
        updatedAt: T_UPDATED_1,
      }),
    ),
  );
});

test('E25: transisi archived -> draft diizinkan sesuai EditArticlePage sambil menjaga metadata asli', async () => {
  await seedArticle('art_arc_to_draft', {
    status: 'archived',
    publishedAt: T_PUBLISHED,
    dateFormatted: '15 November 2026',
  });
  await assertSucceeds(
    updateDoc(
      doc(adminDb(), 'articles', 'art_arc_to_draft'),
      buildArticlePayload({
        status: 'draft',
        publishedAt: T_PUBLISHED,
        dateFormatted: '15 November 2026',
        updatedAt: T_UPDATED_1,
      }),
    ),
  );
});

test('E26: edit published -> published diizinkan jika perubahan valid', async () => {
  await seedArticle('art_pub_edit', {
    status: 'published',
    publishedAt: T_PUBLISHED,
    dateFormatted: '15 November 2026',
  });
  await assertSucceeds(
    updateDoc(
      doc(adminDb(), 'articles', 'art_pub_edit'),
      buildArticlePayload({
        title: 'Revisi Artikel Terbit',
        status: 'published',
        publishedAt: T_PUBLISHED,
        dateFormatted: '15 November 2026',
        updatedAt: T_UPDATED_2,
      }),
    ),
  );
});

test('E27: authorUid, authorName, dan createdAt tidak dapat dimanipulasi saat update', async () => {
  await seedArticle('art_immut', { status: 'draft' });
  const db = adminDb();

  await assertFails(
    updateDoc(
      doc(db, 'articles', 'art_immut'),
      buildArticlePayload({ authorUid: 'hijacked_uid', updatedAt: T_UPDATED_1 }),
    ),
  );
  await assertFails(
    updateDoc(
      doc(db, 'articles', 'art_immut'),
      buildArticlePayload({ authorName: 'Nama Palsu', updatedAt: T_UPDATED_1 }),
    ),
  );
  await assertFails(
    updateDoc(
      doc(db, 'articles', 'art_immut'),
      buildArticlePayload({ createdAt: T_UPDATED_1, updatedAt: T_UPDATED_1 }),
    ),
  );
  // Tambahan: updatedAt lebih awal dari createdAt juga ditolak
  await assertFails(
    updateDoc(
      doc(db, 'articles', 'art_immut'),
      buildArticlePayload({
        updatedAt: Timestamp.fromDate(new Date('2026-10-01T00:00:00.000Z')),
      }),
    ),
  );
});

test('E28: publishedAt tidak dapat diubah atau dihapus setelah pertama kali diisi', async () => {
  await seedArticle('art_pub_at_lock', {
    status: 'published',
    publishedAt: T_PUBLISHED,
    dateFormatted: '15 November 2026',
  });
  const db = adminDb();

  await assertFails(
    updateDoc(
      doc(db, 'articles', 'art_pub_at_lock'),
      buildArticlePayload({
        status: 'published',
        publishedAt: T_UPDATED_2,
        dateFormatted: '15 November 2026',
        updatedAt: T_UPDATED_2,
      }),
    ),
  );
  await assertFails(
    updateDoc(
      doc(db, 'articles', 'art_pub_at_lock'),
      buildArticlePayload({
        status: 'draft',
        publishedAt: null,
        dateFormatted: '15 November 2026',
        updatedAt: T_UPDATED_2,
      }),
    ),
  );
});

test('E29: dateFormatted hanya boleh berubah pada publikasi pertama, ditolak saat edit draft biasa', async () => {
  await seedArticle('art_df_first_pub', { status: 'draft' });
  const db = adminDb();

  // Ditolak mengubah dateFormatted saat masih draft
  await assertFails(
    updateDoc(
      doc(db, 'articles', 'art_df_first_pub'),
      buildArticlePayload({
        status: 'draft',
        dateFormatted: '20 November 2026',
        updatedAt: T_UPDATED_1,
      }),
    ),
  );

  // Diizinkan mengubah dateFormatted tepat saat publikasi pertama
  await assertSucceeds(
    updateDoc(
      doc(db, 'articles', 'art_df_first_pub'),
      buildArticlePayload({
        status: 'published',
        publishedAt: T_PUBLISHED,
        dateFormatted: '15 November 2026',
        updatedAt: T_PUBLISHED,
      }),
    ),
  );
});

test('E30: edit atau archive artikel published berikutnya wajib mempertahankan publishedAt dan dateFormatted', async () => {
  await seedArticle('art_df_keep', {
    status: 'published',
    publishedAt: T_PUBLISHED,
    dateFormatted: '15 November 2026',
  });
  const db = adminDb();

  await assertFails(
    updateDoc(
      doc(db, 'articles', 'art_df_keep'),
      buildArticlePayload({
        status: 'published',
        publishedAt: T_PUBLISHED,
        dateFormatted: '20 November 2026',
        updatedAt: T_UPDATED_2,
      }),
    ),
  );
  await assertFails(
    updateDoc(
      doc(db, 'articles', 'art_df_keep'),
      buildArticlePayload({
        status: 'archived',
        publishedAt: T_PUBLISHED,
        dateFormatted: '20 November 2026',
        updatedAt: T_UPDATED_2,
      }),
    ),
  );
});

// ============================================================================
// 4. DELETE (E31 - E34)
// ============================================================================

test('E31: Admin dapat menghapus artikel archived', async () => {
  await seedArticle('art_del_ok', {
    status: 'archived',
    publishedAt: T_PUBLISHED,
    dateFormatted: '15 November 2026',
  });
  await assertSucceeds(deleteDoc(doc(adminDb(), 'articles', 'art_del_ok')));
});

test('E32: Admin tidak dapat menghapus artikel draft', async () => {
  await seedArticle('art_del_draft', { status: 'draft' });
  await assertFails(deleteDoc(doc(adminDb(), 'articles', 'art_del_draft')));
});

test('E33: Admin tidak dapat menghapus artikel published', async () => {
  await seedArticle('art_del_pub', {
    status: 'published',
    publishedAt: T_PUBLISHED,
    dateFormatted: '15 November 2026',
  });
  await assertFails(deleteDoc(doc(adminDb(), 'articles', 'art_del_pub')));
});

test('E34: patient dan doctor tidak dapat menghapus artikel (termasuk archived)', async () => {
  await seedArticle('art_del_arc', {
    status: 'archived',
    publishedAt: T_PUBLISHED,
    dateFormatted: '15 November 2026',
  });
  await assertFails(deleteDoc(doc(patientDb(), 'articles', 'art_del_arc')));
  await assertFails(deleteDoc(doc(doctorDb(), 'articles', 'art_del_arc')));
});

// ============================================================================
// 5. QUERY, ISOLATION & ARTICLESERVICE INTEGRATION (E35 - E37 + G)
// ============================================================================

test('E35: query daftar artikel published (termasuk filter category) dapat dijalankan patient, query tanpa filter status ditolak', async () => {
  await seedArticle('q_pub_1', {
    status: 'published',
    category: 'Penyakit Jantung',
    publishedAt: T_PUBLISHED,
    dateFormatted: '15 November 2026',
  });
  await seedArticle('q_draft_1', { status: 'draft', category: 'Penyakit Jantung' });

  const db = patientDb();
  const snapAllPub = await assertSucceeds(
    getDocs(query(collection(db, 'articles'), where('status', '==', 'published'))),
  );
  assert.equal(snapAllPub.size, 1);
  assert.equal(snapAllPub.docs[0].id, 'q_pub_1');

  const snapCatPub = await assertSucceeds(
    getDocs(
      query(
        collection(db, 'articles'),
        where('status', '==', 'published'),
        where('category', '==', 'Penyakit Jantung'),
      ),
    ),
  );
  assert.equal(snapCatPub.size, 1);

  // Patient tidak boleh melakukan query unfiltered pada /articles
  await assertFails(getDocs(collection(db, 'articles')));
});

test('E36: query artikel semua status hanya dapat dijalankan oleh Admin', async () => {
  await seedArticle('q_all_draft', { status: 'draft' });
  await seedArticle('q_all_pub', {
    status: 'published',
    publishedAt: T_PUBLISHED,
    dateFormatted: '15 November 2026',
  });
  await seedArticle('q_all_arc', {
    status: 'archived',
    publishedAt: T_PUBLISHED,
    dateFormatted: '15 November 2026',
  });

  const adminSnap = await assertSucceeds(getDocs(collection(adminDb(), 'articles')));
  assert.equal(adminSnap.size, 3);

  await assertFails(getDocs(collection(doctorDb(), 'articles')));
  await assertFails(getDocs(collection(spoofAdminDb(), 'articles')));
});

test('E37: pengujian terisolasi pada project ID lokal khusus, bukan production', async () => {
  assert.equal(TEST_PROJECT_ID, 'demo-heartcare-rules-test');
  assert.notEqual(TEST_PROJECT_ID, PROD_PROJECT_ID);
  assert.equal(Boolean(process.env.GOOGLE_APPLICATION_CREDENTIALS), false);
});

test('G: Simulasi payload lengkap alur ArticleService (create -> update -> publish -> patient read -> archive -> delete)', async () => {
  const aDb = adminDb();
  const pDb = patientDb();
  const articleRef = doc(aDb, 'articles', 'art_service_e2e_emu');

  // 1. createArticle (draft)
  await assertSucceeds(setDoc(articleRef, buildArticlePayload()));
  await assertFails(getDoc(doc(pDb, 'articles', 'art_service_e2e_emu')));

  // 2. updateArticle (draft)
  await assertSucceeds(
    updateDoc(
      articleRef,
      buildArticlePayload({
        title: 'Judul Revisi E2E Emulator',
        updatedAt: T_UPDATED_1,
      }),
    ),
  );

  // 3. publishArticle (draft -> published, update publishedAt & dateFormatted)
  await assertSucceeds(
    updateDoc(
      articleRef,
      buildArticlePayload({
        title: 'Judul Revisi E2E Emulator',
        status: 'published',
        publishedAt: T_PUBLISHED,
        dateFormatted: '15 November 2026',
        updatedAt: T_PUBLISHED,
      }),
    ),
  );
  const patientRead = await assertSucceeds(getDoc(doc(pDb, 'articles', 'art_service_e2e_emu')));
  assert.equal(patientRead.data().title, 'Judul Revisi E2E Emulator');

  // 4. archiveArticle (published -> archived)
  await assertSucceeds(
    updateDoc(
      articleRef,
      buildArticlePayload({
        title: 'Judul Revisi E2E Emulator',
        status: 'archived',
        publishedAt: T_PUBLISHED,
        dateFormatted: '15 November 2026',
        updatedAt: T_UPDATED_2,
      }),
    ),
  );
  await assertFails(getDoc(doc(pDb, 'articles', 'art_service_e2e_emu')));

  // 5. deleteArchivedArticle
  await assertSucceeds(deleteDoc(articleRef));
  const afterDeleteAdmin = await assertSucceeds(getDoc(articleRef));
  assert.equal(afterDeleteAdmin.exists(), false);
});
