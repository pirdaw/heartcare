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
  deleteField,
  doc,
  getDoc,
  getDocs,
  increment,
  query,
  setDoc,
  updateDoc,
  where,
} from 'firebase/firestore';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const TEST_PROJECT_ID = 'demo-heartcare-stage1b-12b';
const PROD_PROJECT_ID = 'heart-care-firebase-d19a0';
const FIRESTORE_HOST = '127.0.0.1';
const FIRESTORE_PORT = 8080;
const HARDENED_DRAFT_RULES_PATH = path.resolve(
  __dirname,
  '../../firestore.rules.stage-1b-1-2b.draft',
);

const PATIENT_A = 'PatientUid_Alpha111';
const PATIENT_B = 'PatientUid_Beta222';
const DOCTOR_VERIFIED = 'DoctorUid_Verified333';
const DOCTOR_UNVERIFIED = 'DoctorUid_Unverified444';
const DOCTOR_INACTIVE = 'DoctorUid_Inactive555';
const OUTSIDER_UID = 'OutsiderUid_666';
const SPOOF_ADMIN_UID = 'SpoofAdminUid_777';
const ADMIN_UID = 'AdminUid_Root999';

const T_NOW = Timestamp.fromDate(new Date('2026-11-30T10:00:00.000Z'));
const T_PUB = Timestamp.fromDate(new Date('2026-11-15T09:00:00.000Z'));

let testEnv;

function unauthDb() {
  return testEnv.unauthenticatedContext().firestore();
}

function userDb(uid, claims = {}) {
  return testEnv.authenticatedContext(uid, claims).firestore();
}

function adminDb(uid = ADMIN_UID) {
  return testEnv.authenticatedContext(uid, { admin: true }).firestore();
}

function buildArticlePayload(overrides = {}) {
  return {
    title: 'Edukasi Jantung Sehat',
    category: 'Kardiologi',
    summary: 'Ringkasan edukasi pasien jantung.',
    content: 'Konten edukasi lengkap tentang kesehatan jantung.',
    imageUrl: null,
    readDuration: 4,
    status: 'draft',
    authorName: 'dr. Admin HeartCare',
    authorUid: ADMIN_UID,
    dateFormatted: '30 November 2026',
    createdAt: T_NOW,
    publishedAt: null,
    updatedAt: T_NOW,
    ...overrides,
  };
}

async function seedBaselineData() {
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();

    // Users
    await setDoc(doc(db, 'users', PATIENT_A), {
      uid: PATIENT_A,
      role: 'patient',
      nama: 'Budi Pasien',
      email: 'budi@example.com',
      fotoProfil: '',
      isActive: true,
    });
    await setDoc(doc(db, 'users', PATIENT_B), {
      uid: PATIENT_B,
      role: 'patient',
      nama: 'Siti Rahma',
      email: 'siti@example.com',
      telepon: '08123456789',
      isActive: true,
    });
    await setDoc(doc(db, 'users', SPOOF_ADMIN_UID), {
      uid: SPOOF_ADMIN_UID,
      role: 'admin',
      nama: 'User Palsu Admin Firestore',
      isActive: true,
    });
    await setDoc(doc(db, 'users', DOCTOR_VERIFIED), {
      uid: DOCTOR_VERIFIED,
      role: 'doctor',
      nama: 'dr. Andi Wijaya, Sp.JP',
      email: 'andi@heartcare.id',
      isActive: true,
    });

    // Screenings subcollection milik PATIENT_A dan PATIENT_B
    await setDoc(doc(db, 'users', PATIENT_A, 'screenings', 'scr_a1'), {
      id: 'scr_a1',
      userId: PATIENT_A,
      riskLevel: 'low',
    });
    await setDoc(doc(db, 'users', PATIENT_B, 'screenings', 'scr_b1'), {
      id: 'scr_b1',
      userId: PATIENT_B,
      riskLevel: 'high',
    });

    // Doctors catalog
    await setDoc(doc(db, 'doctors', DOCTOR_VERIFIED), {
      uid: DOCTOR_VERIFIED,
      role: 'doctor',
      nama: 'dr. Andi Wijaya, Sp.JP',
      spesialis: 'Spesialis Jantung',
      sip: '101/SIP/2026',
      isActive: true,
      verifiedByAdmin: true,
      isOnline: true,
    });
    await setDoc(doc(db, 'doctors', DOCTOR_UNVERIFIED), {
      uid: DOCTOR_UNVERIFIED,
      role: 'doctor',
      nama: 'dr. Menunggu SIP',
      spesialis: 'Spesialis Jantung',
      sip: 'PENDING',
      isActive: true,
      verifiedByAdmin: false,
    });
    await setDoc(doc(db, 'doctors', DOCTOR_INACTIVE), {
      uid: DOCTOR_INACTIVE,
      role: 'doctor',
      nama: 'dr. Nonaktif',
      spesialis: 'Spesialis Jantung',
      sip: '999/SIP/2026',
      isActive: false,
      verifiedByAdmin: true,
    });

    // Chats & messages antara PATIENT_A dan DOCTOR_VERIFIED
    const chatId = `chat_${PATIENT_A.toLowerCase()}_${DOCTOR_VERIFIED.toLowerCase()}`;
    await setDoc(doc(db, 'chats', chatId), {
      chatId,
      patientId: PATIENT_A,
      doctorId: DOCTOR_VERIFIED,
      patientName: 'Budi Pasien',
      doctorName: 'dr. Andi Wijaya, Sp.JP',
      lastMessage: 'Halo dokter',
      unreadCountDoctor: 1,
      unreadCountPatient: 0,
      callSession: {
        callId: 'call_srv_100',
        status: 'calling',
        createdByServer: true,
      },
    });
    await setDoc(doc(db, 'chats', chatId, 'messages', 'msg_1'), {
      id: 'msg_1',
      senderId: PATIENT_A,
      senderRole: 'patient',
      senderName: 'Budi Pasien',
      message: 'Halo dokter',
      localTimestamp: 1796500000000,
      isRead: false,
    });

    // Server-owned video call & client-spoofed video call
    await setDoc(doc(db, 'video_calls', 'call_srv_100'), {
      callId: 'call_srv_100',
      chatId,
      patientId: PATIENT_A,
      doctorId: DOCTOR_VERIFIED,
      callerId: PATIENT_A,
      receiverId: DOCTOR_VERIFIED,
      status: 'calling',
      createdByServer: true,
    });
    await setDoc(doc(db, 'video_calls', 'call_legacy_client'), {
      callId: 'call_legacy_client',
      chatId,
      patientId: PATIENT_A,
      doctorId: DOCTOR_VERIFIED,
      callerId: PATIENT_A,
      receiverId: DOCTOR_VERIFIED,
      status: 'calling',
      createdByServer: false,
    });

    // Call locks
    await setDoc(doc(db, 'call_locks', PATIENT_A), {
      uid: PATIENT_A,
      activeCallId: 'call_srv_100',
      status: 'calling',
    });

    // Consultation booking seed
    await setDoc(doc(db, 'consultation_bookings', 'book_1'), {
      id: 'book_1',
      doctorId: DOCTOR_VERIFIED,
      status: 'booked',
    });

    // Articles
    await setDoc(
      doc(db, 'articles', 'art_pub'),
      buildArticlePayload({
        status: 'published',
        publishedAt: T_PUB,
        dateFormatted: '15 November 2026',
      }),
    );
    await setDoc(doc(db, 'articles', 'art_draft'), buildArticlePayload({ status: 'draft' }));
    await setDoc(
      doc(db, 'articles', 'art_archived'),
      buildArticlePayload({ status: 'archived', publishedAt: T_PUB }),
    );
  });
}

before(async () => {
  assert.notEqual(TEST_PROJECT_ID, PROD_PROJECT_ID);
  assert.ok(
    fs.existsSync(HARDENED_DRAFT_RULES_PATH),
    'firestore.rules.stage-1b-1-2b.draft harus tersedia',
  );
  const rules = fs.readFileSync(HARDENED_DRAFT_RULES_PATH, 'utf8');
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
  await seedBaselineData();
});

after(async () => {
  if (testEnv) {
    await testEnv.cleanup();
  }
});

// ============================================================================
// A. USERS & SCREENINGS
// ============================================================================

test('S1: Pasien dapat membaca & memperbarui profilnya sendiri tetapi TIDAK dapat mengubah role atau menambah field privilege', async () => {
  const db = userDb(PATIENT_A);
  const myUserRef = doc(db, 'users', PATIENT_A);

  await assertSucceeds(getDoc(myUserRef));
  await assertSucceeds(
    setDoc(
      myUserRef,
      { nama: 'Budi Diperbarui', alamat: 'Jl. Sehat No. 1', updatedAt: T_NOW },
      { merge: true },
    ),
  );

  // Escalation via role change ditolak
  await assertFails(updateDoc(myUserRef, { role: 'admin' }));
  await assertFails(updateDoc(myUserRef, { role: 'doctor' }));
  await assertFails(updateDoc(myUserRef, { verifiedByAdmin: true }));
  await assertFails(updateDoc(myUserRef, { customClaims: { admin: true } }));
  await assertFails(updateDoc(myUserRef, { extraPrivilegeField: 'hack' }));

  // Create akun baru dengan role ilegal / field ekstra ditolak
  const newDb = userDb('NewPatient_888');
  await assertFails(
    setDoc(doc(newDb, 'users', 'NewPatient_888'), {
      nama: 'Hacker',
      role: 'doctor',
    }),
  );
  await assertFails(
    setDoc(doc(newDb, 'users', 'NewPatient_888'), {
      nama: 'Hacker',
      role: 'admin',
    }),
  );
  await assertFails(
    setDoc(doc(newDb, 'users', 'NewPatient_888'), {
      nama: 'Pasien Baru',
      role: 'patient',
      verifiedByAdmin: true,
    }),
  );
  await assertSucceeds(
    setDoc(doc(newDb, 'users', 'NewPatient_888'), {
      nama: 'Pasien Valid Baru',
      email: 'baru@example.com',
      role: 'patient',
      createdAt: T_NOW,
      updatedAt: T_NOW,
    }),
  );
});

test('S2: Pasien tidak dapat membaca profil pasien lain, list koleksi users, maupun screenings milik orang lain', async () => {
  const db = userDb(PATIENT_A);

  await assertFails(getDoc(doc(db, 'users', PATIENT_B)));
  await assertFails(getDocs(collection(db, 'users')));
  await assertFails(getDoc(doc(db, 'users', PATIENT_B, 'screenings', 'scr_b1')));
  await assertFails(
    setDoc(doc(db, 'users', PATIENT_B, 'screenings', 'scr_spoof'), {
      id: 'scr_spoof',
    }),
  );

  // Screenings milik sendiri tetap dapat diakses
  await assertSucceeds(getDoc(doc(db, 'users', PATIENT_A, 'screenings', 'scr_a1')));
  await assertSucceeds(
    setDoc(doc(db, 'users', PATIENT_A, 'screenings', 'scr_a2'), {
      id: 'scr_a2',
      userId: PATIENT_A,
      riskLevel: 'moderate',
    }),
  );
});

// ============================================================================
// B. DOCTORS
// ============================================================================

test('S3: Pasien hanya dapat membaca dokter aktif & terverifikasi; dokter nonaktif/unverified ditolak bagi pasien', async () => {
  const pDb = userDb(PATIENT_A);

  await assertFails(getDoc(doc(unauthDb(), 'doctors', DOCTOR_VERIFIED)));
  await assertSucceeds(getDoc(doc(pDb, 'doctors', DOCTOR_VERIFIED)));
  await assertFails(getDoc(doc(pDb, 'doctors', DOCTOR_UNVERIFIED)));
  await assertFails(getDoc(doc(pDb, 'doctors', DOCTOR_INACTIVE)));

  // Query terfilter hanya mengembalikan dokter aktif + terverifikasi
  const qVerified = query(
    collection(pDb, 'doctors'),
    where('role', '==', 'doctor'),
    where('isActive', '==', true),
    where('verifiedByAdmin', '==', true),
  );
  const snap = await assertSucceeds(getDocs(qVerified));
  assert.equal(snap.size, 1);
  assert.equal(snap.docs[0].id, DOCTOR_VERIFIED);

  // Unfiltered list oleh pasien ditolak karena memuat dokumen pending/nonaktif
  await assertFails(getDocs(collection(pDb, 'doctors')));
});

test('S4: Dokter dapat membaca profilnya & update profil medis, tetapi TIDAK dapat memverifikasi/mengaktifkan dirinya atau membuat akun dokter', async () => {
  const unverifiedDb = userDb(DOCTOR_UNVERIFIED);
  const verifiedDb = userDb(DOCTOR_VERIFIED);
  const inactiveDb = userDb(DOCTOR_INACTIVE);

  // Dokter boleh membaca profilnya sendiri meski belum verified
  await assertSucceeds(getDoc(doc(unverifiedDb, 'doctors', DOCTOR_UNVERIFIED)));

  // Dokter yang sah dapat memperbarui profil presentasi (termasuk merge role yang tidak berubah)
  await assertSucceeds(
    setDoc(
      doc(verifiedDb, 'doctors', DOCTOR_VERIFIED),
      {
        nama: 'dr. Andi Wijaya, Sp.JP(K)',
        role: 'doctor',
        isOnline: false,
        updatedAt: T_NOW,
      },
      { merge: true },
    ),
  );

  // Dokter dilarang memverifikasi / mengaktifkan / eskalasi dirinya sendiri
  await assertFails(
    updateDoc(doc(unverifiedDb, 'doctors', DOCTOR_UNVERIFIED), {
      verifiedByAdmin: true,
    }),
  );
  await assertFails(
    updateDoc(doc(unverifiedDb, 'doctors', DOCTOR_UNVERIFIED), {
      verificationStatus: 'verified',
    }),
  );
  await assertFails(
    updateDoc(doc(inactiveDb, 'doctors', DOCTOR_INACTIVE), {
      isActive: true,
    }),
  );
  await assertFails(
    updateDoc(doc(verifiedDb, 'doctors', DOCTOR_VERIFIED), {
      role: 'admin',
    }),
  );
  await assertFails(
    updateDoc(doc(verifiedDb, 'doctors', DOCTOR_VERIFIED), {
      arbitraryExtraField: true,
    }),
  );

  // Klien biasa tidak boleh membuat dokumen dokter sendiri
  await assertFails(
    setDoc(doc(userDb(OUTSIDER_UID), 'doctors', OUTSIDER_UID), {
      uid: OUTSIDER_UID,
      role: 'doctor',
      isActive: true,
      verifiedByAdmin: true,
    }),
  );

  // Admin Custom Claims berhak membuat & memverifikasi dokter
  await assertSucceeds(
    updateDoc(doc(adminDb(), 'doctors', DOCTOR_UNVERIFIED), {
      verifiedByAdmin: true,
      isActive: true,
    }),
  );
});

// ============================================================================
// C. CHATS & MESSAGES + PROTEKSI callSession + ISOLASI ADMIN
// ============================================================================

test('S5: Pihak ketiga & Admin tidak dapat membaca chat; peserta sah dapat berkirim pesan & update metadata tanpa menyentuh callSession', async () => {
  const chatId = `chat_${PATIENT_A.toLowerCase()}_${DOCTOR_VERIFIED.toLowerCase()}`;
  const patientDb = userDb(PATIENT_A);
  const doctorDb = userDb(DOCTOR_VERIFIED);
  const outsiderDb = userDb(OUTSIDER_UID);
  const aDb = adminDb();

  // Pihak ketiga & Admin ditolak membaca maupun menulis chat/messages
  await assertFails(getDoc(doc(outsiderDb, 'chats', chatId)));
  await assertFails(getDoc(doc(outsiderDb, 'chats', chatId, 'messages', 'msg_1')));
  await assertFails(getDoc(doc(aDb, 'chats', chatId)));
  await assertFails(getDoc(doc(aDb, 'chats', chatId, 'messages', 'msg_1')));
  await assertFails(getDocs(collection(aDb, 'chats')));

  // Unfiltered collection('chats') oleh peserta juga ditolak karena bukan query per-UID
  await assertFails(getDocs(collection(patientDb, 'chats')));

  // Query peserta per UID berhasil
  const pChats = await assertSucceeds(
    getDocs(query(collection(patientDb, 'chats'), where('patientId', '==', PATIENT_A))),
  );
  assert.equal(pChats.size, 1);

  const dChats = await assertSucceeds(
    getDocs(query(collection(doctorDb, 'chats'), where('doctorId', '==', DOCTOR_VERIFIED))),
  );
  assert.equal(dChats.size, 1);

  // Peserta dapat mengirim pesan dengan senderId == auth.uid dan menandai isRead
  await assertSucceeds(
    setDoc(doc(doctorDb, 'chats', chatId, 'messages', 'msg_2'), {
      id: 'msg_2',
      senderId: DOCTOR_VERIFIED,
      senderRole: 'doctor',
      senderName: 'dr. Andi Wijaya, Sp.JP',
      message: 'Silakan ceritakan keluhan Anda.',
      localTimestamp: 1796500005000,
      isRead: false,
    }),
  );
  await assertSucceeds(
    updateDoc(doc(doctorDb, 'chats', chatId, 'messages', 'msg_1'), {
      isRead: true,
    }),
  );
  await assertSucceeds(
    updateDoc(doc(doctorDb, 'chats', chatId), {
      lastMessage: 'Silakan ceritakan keluhan Anda.',
      lastMessageId: 'msg_2',
      lastSenderRole: 'doctor',
      lastSenderId: DOCTOR_VERIFIED,
      lastSenderName: 'dr. Andi Wijaya, Sp.JP',
      unreadCountPatient: increment(1),
      updatedAt: T_NOW,
    }),
  );
  await assertSucceeds(
    updateDoc(doc(doctorDb, 'chats', chatId), {
      unreadCountDoctor: 0,
      lastSenderRole: 'doctor_read',
    }),
  );

  // Larangan: spoof senderId, edit isi pesan, delete chat/msg, ubah patientId/doctorId
  await assertFails(
    setDoc(doc(patientDb, 'chats', chatId, 'messages', 'msg_spoof'), {
      id: 'msg_spoof',
      senderId: DOCTOR_VERIFIED,
      senderRole: 'doctor',
      message: 'Pesan palsu',
    }),
  );
  await assertFails(
    updateDoc(doc(patientDb, 'chats', chatId, 'messages', 'msg_1'), {
      message: 'Diubah diam-diam',
    }),
  );
  await assertFails(deleteDoc(doc(patientDb, 'chats', chatId, 'messages', 'msg_1')));
  await assertFails(deleteDoc(doc(patientDb, 'chats', chatId)));
  await assertFails(updateDoc(doc(patientDb, 'chats', chatId), { patientId: PATIENT_B }));

  // Subkoleksi liar di bawah chat ditolak default-deny
  await assertFails(
    setDoc(doc(patientDb, 'chats', chatId, 'secret_notes', 'n1'), { text: 'test' }),
  );
});

test('S6: Klien dilarang membuat chat baru dengan callSession maupun mengubah callSession di chat yang ada', async () => {
  const existingChatId = `chat_${PATIENT_A.toLowerCase()}_${DOCTOR_VERIFIED.toLowerCase()}`;
  const patientDb = userDb(PATIENT_A);
  const doctorDb = userDb(DOCTOR_VERIFIED);

  await assertFails(
    updateDoc(doc(patientDb, 'chats', existingChatId), {
      callSession: { callId: 'call_spoof', status: 'connected' },
    }),
  );
  await assertFails(
    updateDoc(doc(doctorDb, 'chats', existingChatId), {
      'callSession.status': 'connected',
    }),
  );

  const newChatId = `chat_${PATIENT_B.toLowerCase()}_${DOCTOR_VERIFIED.toLowerCase()}`;
  const patientBDb = userDb(PATIENT_B);
  await assertFails(
    setDoc(doc(patientBDb, 'chats', newChatId), {
      chatId: newChatId,
      patientId: PATIENT_B,
      doctorId: DOCTOR_VERIFIED,
      callSession: { callId: 'call_injected', status: 'calling' },
    }),
  );

  // Create chat tanpa callSession berhasil untuk peserta sah
  await assertSucceeds(
    setDoc(doc(patientBDb, 'chats', newChatId), {
      chatId: newChatId,
      patientId: PATIENT_B,
      doctorId: DOCTOR_VERIFIED,
      patientName: 'Siti Rahma',
      doctorName: 'dr. Andi Wijaya, Sp.JP',
      lastMessage: '',
      unreadCountDoctor: 0,
      unreadCountPatient: 0,
      createdAt: T_NOW,
      updatedAt: T_NOW,
    }),
  );
});

// ============================================================================
// D & E & F. VIDEO_CALLS, CALL_LOCKS, CONSULTATION_BOOKINGS
// ============================================================================

test('S7: video_calls bersifat client-write-denied; hanya peserta sesi server-owned yang boleh membaca; Admin & pihak ke-3 ditolak', async () => {
  const patientDb = userDb(PATIENT_A);
  const doctorDb = userDb(DOCTOR_VERIFIED);
  const outsiderDb = userDb(OUTSIDER_UID);
  const aDb = adminDb();

  // Peserta sah boleh membaca dokumen createdByServer: true
  await assertSucceeds(getDoc(doc(patientDb, 'video_calls', 'call_srv_100')));
  await assertSucceeds(getDoc(doc(doctorDb, 'video_calls', 'call_srv_100')));

  // Dokumen non-server (createdByServer: false) tidak boleh dianggap sah / dibaca
  await assertFails(getDoc(doc(patientDb, 'video_calls', 'call_legacy_client')));

  // Pihak ketiga, unauthenticated, dan Admin ditolak membaca
  await assertFails(getDoc(doc(unauthDb(), 'video_calls', 'call_srv_100')));
  await assertFails(getDoc(doc(outsiderDb, 'video_calls', 'call_srv_100')));
  await assertFails(getDoc(doc(aDb, 'video_calls', 'call_srv_100')));

  // Semua create/update/delete ditolak bagi klien (termasuk peserta & Admin)
  await assertFails(
    setDoc(doc(patientDb, 'video_calls', 'call_client_new'), {
      patientId: PATIENT_A,
      doctorId: DOCTOR_VERIFIED,
      createdByServer: true,
    }),
  );
  await assertFails(
    updateDoc(doc(doctorDb, 'video_calls', 'call_srv_100'), {
      status: 'connected',
    }),
  );
  await assertFails(deleteDoc(doc(patientDb, 'video_calls', 'call_srv_100')));
  await assertFails(
    updateDoc(doc(aDb, 'video_calls', 'call_srv_100'), { status: 'ended' }),
  );
});

test('S8: call_locks dan consultation_bookings tertutup penuh (default-deny) bagi seluruh klien', async () => {
  const patientDb = userDb(PATIENT_A);
  const doctorDb = userDb(DOCTOR_VERIFIED);
  const aDb = adminDb();

  for (const db of [unauthDb(), patientDb, doctorDb, aDb]) {
    await assertFails(getDoc(doc(db, 'call_locks', PATIENT_A)));
    await assertFails(
      setDoc(doc(db, 'call_locks', PATIENT_A), { activeCallId: 'hack' }),
    );
    await assertFails(deleteDoc(doc(db, 'call_locks', PATIENT_A)));

    await assertFails(getDoc(doc(db, 'consultation_bookings', 'book_1')));
    await assertFails(
      setDoc(doc(db, 'consultation_bookings', 'book_new'), {
        doctorId: DOCTOR_VERIFIED,
        status: 'booked',
      }),
    );
  }
});

// ============================================================================
// G. ARTICLES, SPOOF ADMIN ROLE, DAN DEFAULT-DENY KOLEKSI TAK DIKENAL
// ============================================================================

test('S9: Artikel published vs draft, Admin Custom Claims, penolakan Firestore role:admin, dan default-deny koleksi lain', async () => {
  const patientDb = userDb(PATIENT_A);
  const spoofAdminDb = userDb(SPOOF_ADMIN_UID);
  const aDb = adminDb();

  // Pasien hanya bisa baca published, tidak bisa baca draft/archived atau tulis artikel
  await assertSucceeds(getDoc(doc(patientDb, 'articles', 'art_pub')));
  await assertFails(getDoc(doc(patientDb, 'articles', 'art_draft')));
  await assertFails(getDoc(doc(patientDb, 'articles', 'art_archived')));
  await assertFails(getDoc(doc(unauthDb(), 'articles', 'art_pub')));
  await assertFails(
    setDoc(doc(patientDb, 'articles', 'art_new_by_p'), buildArticlePayload()),
  );

  // Query terfilter status == 'published' berhasil untuk pasien, tanpa filter gagal
  const pubSnap = await assertSucceeds(
    getDocs(query(collection(patientDb, 'articles'), where('status', '==', 'published'))),
  );
  assert.equal(pubSnap.size, 1);
  await assertFails(getDocs(collection(patientDb, 'articles')));

  // Firestore role: admin TANPA Custom Claim admin == true tidak mendapat hak Admin
  await assertSucceeds(getDoc(doc(spoofAdminDb, 'articles', 'art_pub')));
  await assertFails(getDoc(doc(spoofAdminDb, 'articles', 'art_draft')));
  await assertFails(
    setDoc(
      doc(spoofAdminDb, 'articles', 'art_spoof'),
      buildArticlePayload({ authorUid: SPOOF_ADMIN_UID }),
    ),
  );
  await assertFails(
    updateDoc(doc(spoofAdminDb, 'doctors', DOCTOR_UNVERIFIED), {
      verifiedByAdmin: true,
    }),
  );
  await assertFails(getDocs(collection(spoofAdminDb, 'users')));

  // Admin Custom Claims dapat membuat, mempublikasikan, mengarsipkan, dan menghapus artikel
  await assertSucceeds(
    setDoc(doc(aDb, 'articles', 'art_admin_new'), buildArticlePayload({ status: 'draft' })),
  );
  await assertSucceeds(
    updateDoc(doc(aDb, 'articles', 'art_admin_new'), {
      status: 'published',
      publishedAt: T_PUB,
      dateFormatted: '15 November 2026',
      updatedAt: T_NOW,
    }),
  );
  await assertSucceeds(deleteDoc(doc(aDb, 'articles', 'art_archived')));

  // Default-deny untuk koleksi tidak terdaftar eksplisit
  for (const db of [unauthDb(), patientDb, doctorDb(userDb), aDb]) {
    await assertFails(getDoc(doc(db, 'unknown_collection', 'doc1')));
    await assertFails(
      setDoc(doc(db, 'unknown_collection', 'doc1'), { hello: 'world' }),
    );
  }
});

// ============================================================================
// H. STAGE 1B-4 REMEDIATION TESTS (S10 - S14)
// ============================================================================

test('S10: Admin least privilege pada /users dan /users/*/screenings', async () => {
  const pDb = userDb(PATIENT_A);
  const pBDb = userDb(PATIENT_B);
  const dDb = userDb(DOCTOR_VERIFIED);
  const aDb = adminDb();
  const spoofAdminDb = userDb(SPOOF_ADMIN_UID);

  // Pasien tetap dapat membaca & memperbarui field profil miliknya sendiri
  await assertSucceeds(getDoc(doc(pDb, 'users', PATIENT_A)));
  await assertSucceeds(
    updateDoc(doc(pDb, 'users', PATIENT_A), {
      alamat: 'Jl. Merdeka Baru No. 9',
      updatedAt: T_NOW,
    }),
  );

  // Pasien lain & dokter dilarang membaca profil pasien melalui /users
  await assertFails(getDoc(doc(pBDb, 'users', PATIENT_A)));
  await assertFails(getDoc(doc(dDb, 'users', PATIENT_A)));

  // Admin Custom Claims TIDAK boleh membaca, list, membuat, mengubah, atau menghapus /users pasien
  await assertFails(getDoc(doc(aDb, 'users', PATIENT_A)));
  await assertFails(getDocs(collection(aDb, 'users')));
  await assertFails(
    setDoc(doc(aDb, 'users', 'CreatedByAdminUid'), {
      nama: 'Bypass Admin',
      role: 'patient',
    }),
  );
  await assertFails(
    updateDoc(doc(aDb, 'users', PATIENT_A), {
      nama: 'Diubah Admin',
    }),
  );
  await assertFails(deleteDoc(doc(aDb, 'users', PATIENT_A)));

  // Admin Custom Claims TIDAK boleh membaca/menulis subkoleksi data medis screenings pasien
  await assertFails(getDoc(doc(aDb, 'users', PATIENT_A, 'screenings', 'scr_a1')));
  await assertFails(
    setDoc(doc(aDb, 'users', PATIENT_A, 'screenings', 'scr_by_admin'), {
      id: 'scr_by_admin',
      userId: PATIENT_A,
    }),
  );

  // Akun Firestore role:admin tanpa Custom Claim tetap ditolak
  await assertFails(getDoc(doc(spoofAdminDb, 'users', PATIENT_A)));
  await assertFails(getDocs(collection(spoofAdminDb, 'users')));
  await assertFails(updateDoc(doc(spoofAdminDb, 'users', PATIENT_A), { nama: 'Spoof' }));
});

test('S11: Integritas senderRole, senderId, dan skema pesan pada /chats/{chatId}/messages', async () => {
  const chatId = `chat_${PATIENT_A.toLowerCase()}_${DOCTOR_VERIFIED.toLowerCase()}`;
  const pDb = userDb(PATIENT_A);
  const dDb = userDb(DOCTOR_VERIFIED);
  const oDb = userDb(OUTSIDER_UID);

  // Pasien valid mengirim pesan teks & lampiran gambar sebagai patient
  await assertSucceeds(
    setDoc(doc(pDb, 'chats', chatId, 'messages', 'msg_p_ok'), {
      id: 'msg_p_ok',
      senderId: PATIENT_A,
      senderRole: 'patient',
      senderName: 'Budi Pasien',
      message: 'Saya mengalami nyeri dada ringan.',
      attachmentType: null,
      imagePath: null,
      localTimestamp: 1796500010000,
      isRead: false,
    }),
  );
  await assertSucceeds(
    setDoc(doc(pDb, 'chats', chatId, 'messages', 'msg_p_img'), {
      id: 'msg_p_img',
      senderId: PATIENT_A,
      senderRole: 'patient',
      senderName: 'Budi Pasien',
      message: '',
      attachmentType: 'image',
      imagePath: 'https://example.com/ekg.jpg',
      localTimestamp: 1796500011000,
      isRead: false,
    }),
  );

  // Pasien dengan senderId sendiri tetapi senderRole palsu ('doctor' / 'admin' / '') ditolak
  await assertFails(
    setDoc(doc(pDb, 'chats', chatId, 'messages', 'msg_p_spoof_doc_role'), {
      id: 'msg_p_spoof_doc_role',
      senderId: PATIENT_A,
      senderRole: 'doctor',
      senderName: 'dr. Andi Wijaya, Sp.JP',
      message: 'Resep palsu oleh pasien',
      localTimestamp: 1796500012000,
      isRead: false,
    }),
  );
  await assertFails(
    setDoc(doc(pDb, 'chats', chatId, 'messages', 'msg_p_spoof_admin_role'), {
      id: 'msg_p_spoof_admin_role',
      senderId: PATIENT_A,
      senderRole: 'admin',
      senderName: 'Admin',
      message: 'Pesan palsu',
      isRead: false,
    }),
  );

  // Pasien memakai senderId milik dokter ditolak
  await assertFails(
    setDoc(doc(pDb, 'chats', chatId, 'messages', 'msg_p_spoof_uid'), {
      id: 'msg_p_spoof_uid',
      senderId: DOCTOR_VERIFIED,
      senderRole: 'doctor',
      senderName: 'dr. Andi Wijaya, Sp.JP',
      message: 'UID dokter dipalsukan',
      isRead: false,
    }),
  );

  // Pasien tidak boleh membuat pesan yang sudah ditandai isRead: true sejak awal
  await assertFails(
    setDoc(doc(pDb, 'chats', chatId, 'messages', 'msg_p_preread'), {
      id: 'msg_p_preread',
      senderId: PATIENT_A,
      senderRole: 'patient',
      senderName: 'Budi Pasien',
      message: 'Sudah terbaca sejak create',
      isRead: true,
    }),
  );

  // Dokter sah mengirim pesan sebagai doctor berhasil, tetapi sebagai patient ditolak
  await assertSucceeds(
    setDoc(doc(dDb, 'chats', chatId, 'messages', 'msg_d_ok'), {
      id: 'msg_d_ok',
      senderId: DOCTOR_VERIFIED,
      senderRole: 'doctor',
      senderName: 'dr. Andi Wijaya, Sp.JP',
      message: 'Baik, mari kita evaluasi keluhan Anda.',
      localTimestamp: 1796500013000,
      isRead: false,
    }),
  );
  await assertFails(
    setDoc(doc(dDb, 'chats', chatId, 'messages', 'msg_d_spoof_pat'), {
      id: 'msg_d_spoof_pat',
      senderId: DOCTOR_VERIFIED,
      senderRole: 'patient',
      senderName: 'Budi Pasien',
      message: 'Dokter menyamar jadi pasien',
      isRead: false,
    }),
  );

  // Pihak luar & unauthenticated ditolak mengirim pesan
  await assertFails(
    setDoc(doc(oDb, 'chats', chatId, 'messages', 'msg_outsider'), {
      id: 'msg_outsider',
      senderId: OUTSIDER_UID,
      senderRole: 'patient',
      senderName: 'Penyusup',
      message: 'Halo',
      isRead: false,
    }),
  );
  await assertFails(
    setDoc(doc(unauthDb(), 'chats', chatId, 'messages', 'msg_unauth'), {
      id: 'msg_unauth',
      senderId: PATIENT_A,
      senderRole: 'patient',
      senderName: 'Anonim',
      message: 'Halo',
      isRead: false,
    }),
  );
});

test('S12: Hanya penerima pesan yang dapat mengubah status isRead bertipe boolean', async () => {
  const chatId = `chat_${PATIENT_A.toLowerCase()}_${DOCTOR_VERIFIED.toLowerCase()}`;
  const pDb = userDb(PATIENT_A);
  const dDb = userDb(DOCTOR_VERIFIED);
  const oDb = userDb(OUTSIDER_UID);
  const aDb = adminDb();

  // Seed pesan dari dokter untuk menguji patient sebagai penerima
  await assertSucceeds(
    setDoc(doc(dDb, 'chats', chatId, 'messages', 'msg_from_doc'), {
      id: 'msg_from_doc',
      senderId: DOCTOR_VERIFIED,
      senderRole: 'doctor',
      senderName: 'dr. Andi Wijaya, Sp.JP',
      message: 'Silakan minum obat sesuai jadwal.',
      isRead: false,
    }),
  );

  // Pengirim tidak boleh menandai pesannya sendiri terbaca
  await assertFails(updateDoc(doc(pDb, 'chats', chatId, 'messages', 'msg_1'), { isRead: true }));
  await assertFails(
    updateDoc(doc(dDb, 'chats', chatId, 'messages', 'msg_from_doc'), { isRead: true }),
  );

  // Penerima sah dapat menandai pesan lawan sebagai terbaca (boolean)
  await assertSucceeds(updateDoc(doc(dDb, 'chats', chatId, 'messages', 'msg_1'), { isRead: true }));
  await assertSucceeds(
    updateDoc(doc(pDb, 'chats', chatId, 'messages', 'msg_from_doc'), { isRead: true }),
  );

  // Nilai non-boolean maupun mutasi field lain oleh penerima tetap ditolak
  await assertFails(
    updateDoc(doc(dDb, 'chats', chatId, 'messages', 'msg_1'), { isRead: 'yes' }),
  );
  await assertFails(
    updateDoc(doc(dDb, 'chats', chatId, 'messages', 'msg_1'), {
      isRead: false,
      senderName: 'Diubah',
    }),
  );

  // Pihak luar, Admin, & unauthenticated ditolak mengubah isRead
  await assertFails(updateDoc(doc(oDb, 'chats', chatId, 'messages', 'msg_1'), { isRead: true }));
  await assertFails(updateDoc(doc(aDb, 'chats', chatId, 'messages', 'msg_1'), { isRead: true }));
  await assertFails(
    updateDoc(doc(unauthDb(), 'chats', chatId, 'messages', 'msg_1'), { isRead: true }),
  );
});

test('S13: Pembuatan room chat wajib oleh patientId == auth.uid ke dokter terverifikasi dan konsisten metadata pengirim', async () => {
  const patientBDb = userDb(PATIENT_B);
  const doctorDbVerified = userDb(DOCTOR_VERIFIED);

  const validChatId = `chat_${PATIENT_B.toLowerCase()}_${DOCTOR_VERIFIED.toLowerCase()}`;
  await assertSucceeds(
    setDoc(doc(patientBDb, 'chats', validChatId), {
      chatId: validChatId,
      patientId: PATIENT_B,
      doctorId: DOCTOR_VERIFIED,
      patientName: 'Siti Rahma',
      doctorName: 'dr. Andi Wijaya, Sp.JP',
      lastMessage: '',
      lastSenderRole: 'patient',
      lastSenderId: PATIENT_B,
      unreadCountDoctor: 0,
      unreadCountPatient: 0,
      createdAt: T_NOW,
      updatedAt: T_NOW,
    }),
  );

  // Pasien dilarang menyamar sebagai dokter pada metadata awal create room
  const spoofRoleChatId = `chat_${PATIENT_A.toLowerCase()}_${DOCTOR_VERIFIED.toLowerCase()}_spoof`;
  await assertFails(
    setDoc(doc(userDb(PATIENT_A), 'chats', spoofRoleChatId), {
      chatId: spoofRoleChatId,
      patientId: PATIENT_A,
      doctorId: DOCTOR_VERIFIED,
      lastMessage: 'Selamat datang',
      lastSenderRole: 'doctor',
      lastSenderId: PATIENT_A,
      unreadCountDoctor: 0,
      unreadCountPatient: 0,
    }),
  );
  await assertFails(
    setDoc(doc(userDb(PATIENT_A), 'chats', `${spoofRoleChatId}_2`), {
      chatId: `${spoofRoleChatId}_2`,
      patientId: PATIENT_A,
      doctorId: DOCTOR_VERIFIED,
      lastSenderRole: 'patient',
      lastSenderId: DOCTOR_VERIFIED,
    }),
  );

  // Target doctorId wajib dokter aktif & terverifikasi (bukan unverified/inactive/bukan dokter/diri sendiri)
  for (const invalidTarget of [DOCTOR_UNVERIFIED, DOCTOR_INACTIVE, OUTSIDER_UID, PATIENT_B]) {
    const badChatId = `chat_${PATIENT_B.toLowerCase()}_${invalidTarget.toLowerCase()}`;
    await assertFails(
      setDoc(doc(patientBDb, 'chats', badChatId), {
        chatId: badChatId,
        patientId: PATIENT_B,
        doctorId: invalidTarget,
        lastMessage: '',
        lastSenderRole: 'patient',
        lastSenderId: PATIENT_B,
        unreadCountDoctor: 0,
        unreadCountPatient: 0,
      }),
    );
  }

  // Dokter tidak boleh membuat room baru dengan mengatasnamakan patientId orang lain
  const docSpoofChatId = `chat_${PATIENT_B.toLowerCase()}_${DOCTOR_VERIFIED.toLowerCase()}_doc`;
  await assertFails(
    setDoc(doc(doctorDbVerified, 'chats', docSpoofChatId), {
      chatId: docSpoofChatId,
      patientId: PATIENT_B,
      doctorId: DOCTOR_VERIFIED,
      lastMessage: '',
      unreadCountDoctor: 0,
      unreadCountPatient: 0,
    }),
  );
});

test('S14: Unauthenticated user ditolak mengakses /users, /screenings, /chats, /messages, dan list /doctors', async () => {
  const db = unauthDb();
  const chatId = `chat_${PATIENT_A.toLowerCase()}_${DOCTOR_VERIFIED.toLowerCase()}`;

  await assertFails(getDoc(doc(db, 'users', PATIENT_A)));
  await assertFails(getDocs(collection(db, 'users')));
  await assertFails(getDoc(doc(db, 'users', PATIENT_A, 'screenings', 'scr_a1')));
  await assertFails(getDocs(collection(db, 'users', PATIENT_A, 'screenings')));

  await assertFails(getDoc(doc(db, 'chats', chatId)));
  await assertFails(getDocs(collection(db, 'chats')));
  await assertFails(getDoc(doc(db, 'chats', chatId, 'messages', 'msg_1')));
  await assertFails(getDocs(collection(db, 'chats', chatId, 'messages')));

  await assertFails(getDocs(collection(db, 'doctors')));
  await assertFails(
    getDocs(
      query(
        collection(db, 'doctors'),
        where('role', '==', 'doctor'),
        where('isActive', '==', true),
        where('verifiedByAdmin', '==', true),
      ),
    ),
  );
});

test('S15: Pembaruan metadata /chats/{chatId} yang sah untuk sendMessage, markMessagesAsRead, profil sendiri, bot flag, dan room legacy', async () => {
  const chatId = `chat_${PATIENT_A.toLowerCase()}_${DOCTOR_VERIFIED.toLowerCase()}`;
  const pDb = userDb(PATIENT_A);
  const dDb = userDb(DOCTOR_VERIFIED);

  // 1. Pasien mengirim pesan sah dengan ringkasan & metadata milik pasien saja
  await assertSucceeds(
    updateDoc(doc(pDb, 'chats', chatId), {
      lastMessage: 'Keluhan saya muncul saat olahraga.',
      lastMessageTime: T_NOW,
      lastMessageLocalTime: 1796500020000,
      lastSenderRole: 'patient',
      lastSenderId: PATIENT_A,
      lastSenderName: 'Budi Pasien',
      lastMessageId: 'msg_p_summary_1',
      senderSessionId: 'sess_pat_1',
      patientName: 'Budi Santoso',
      patientPhoto: 'https://example.com/budi.jpg',
      unreadCountDoctor: increment(1),
      updatedAt: T_NOW,
    }),
  );

  // 2. Dokter menandai pesan pasien terbaca via markMessagesAsRead
  await assertSucceeds(
    updateDoc(doc(dDb, 'chats', chatId), {
      unreadCountDoctor: 0,
      lastSenderRole: 'doctor_read',
    }),
  );

  // 3. Dokter mengirim pesan sah dengan ringkasan & metadata milik dokter saja
  await assertSucceeds(
    updateDoc(doc(dDb, 'chats', chatId), {
      lastMessage: 'Hindari olahraga berat dulu.',
      lastMessageTime: T_NOW,
      lastMessageLocalTime: 1796500030000,
      lastSenderRole: 'doctor',
      lastSenderId: DOCTOR_VERIFIED,
      lastSenderName: 'dr. Andi Wijaya, Sp.JP',
      lastMessageId: 'msg_d_summary_1',
      senderSessionId: 'sess_doc_1',
      doctorName: 'dr. Andi Wijaya, Sp.JP(K)',
      doctorPhoto: 'https://example.com/andi.jpg',
      doctorSpecialty: 'Kardiologi Klinis',
      unreadCountPatient: increment(1),
      updatedAt: T_NOW,
    }),
  );

  // 4. Pasien menandai pesan dokter terbaca via markMessagesAsRead
  await assertSucceeds(
    updateDoc(doc(pDb, 'chats', chatId), {
      unreadCountPatient: 0,
      lastSenderRole: 'patient_read',
    }),
  );

  // 5. Pembaruan profil sendiri & bot flag oleh aktor yang berhak
  await assertSucceeds(
    updateDoc(doc(pDb, 'chats', chatId), {
      patientPhoto: 'https://example.com/budi_v2.jpg',
      updatedAt: T_NOW,
    }),
  );
  await assertSucceeds(
    updateDoc(doc(pDb, 'chats', chatId), {
      hasInitialBotReplied: true,
    }),
  );
  await assertSucceeds(
    updateDoc(doc(dDb, 'chats', chatId), {
      doctorSpecialty: 'Kardiologi Intervensi',
      updatedAt: T_NOW,
    }),
  );

  // 6. Room legacy tanpa field opsional (unreadCount*, lastSenderId, lastMessageId) tetap kompatibel
  const legacyChatId = `chat_${PATIENT_B.toLowerCase()}_${DOCTOR_VERIFIED.toLowerCase()}_legacy`;
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'chats', legacyChatId), {
      chatId: legacyChatId,
      patientId: PATIENT_B,
      doctorId: DOCTOR_VERIFIED,
      lastMessage: 'Room lama',
    });
  });

  await assertSucceeds(
    updateDoc(doc(userDb(PATIENT_B), 'chats', legacyChatId), {
      lastMessage: 'Halo dok dari room legacy',
      lastMessageId: 'msg_legacy_1',
      lastSenderRole: 'patient',
      lastSenderId: PATIENT_B,
      lastSenderName: 'Siti Rahma',
      unreadCountDoctor: increment(1),
      updatedAt: T_NOW,
    }),
  );
  await assertSucceeds(
    updateDoc(doc(dDb, 'chats', legacyChatId), {
      unreadCountDoctor: 0,
      lastSenderRole: 'doctor_read',
    }),
  );
});

test('S16: Penolakan spoofing identitas, manipulasi counter, penghapusan field, mode campuran, dan field liar pada update /chats/{chatId}', async () => {
  const chatId = `chat_${PATIENT_A.toLowerCase()}_${DOCTOR_VERIFIED.toLowerCase()}`;
  const pDb = userDb(PATIENT_A);
  const dDb = userDb(DOCTOR_VERIFIED);

  // Pasien menyamar sebagai dokter / admin / read-role pada ringkasan pesan
  await assertFails(
    updateDoc(doc(pDb, 'chats', chatId), {
      lastMessage: 'Hentikan obat sekarang (palsu)',
      lastMessageId: 'msg_spoof_doc_1',
      lastSenderRole: 'doctor',
      lastSenderId: DOCTOR_VERIFIED,
      unreadCountPatient: increment(1),
    }),
  );
  await assertFails(
    updateDoc(doc(pDb, 'chats', chatId), {
      lastMessage: 'Palsu dengan UID sendiri',
      lastMessageId: 'msg_spoof_doc_2',
      lastSenderRole: 'doctor',
      lastSenderId: PATIENT_A,
    }),
  );
  await assertFails(
    updateDoc(doc(pDb, 'chats', chatId), {
      lastMessage: 'Palsu role admin',
      lastMessageId: 'msg_spoof_admin',
      lastSenderRole: 'admin',
      lastSenderId: PATIENT_A,
    }),
  );
  await assertFails(
    updateDoc(doc(pDb, 'chats', chatId), {
      lastMessage: 'Palsu lewat read role',
      lastMessageId: 'msg_spoof_read_1',
      lastSenderRole: 'doctor_read',
      lastSenderId: PATIENT_A,
    }),
  );
  await assertFails(
    updateDoc(doc(pDb, 'chats', chatId), {
      lastMessage: 'Mix mode patient_read + lastMessage',
      lastSenderRole: 'patient_read',
      unreadCountPatient: 0,
    }),
  );

  // Pasien memakai UID dokter sebagai lastSenderId atau menghilangkan lastMessageId
  await assertFails(
    updateDoc(doc(pDb, 'chats', chatId), {
      lastMessage: 'Spoof lastSenderId',
      lastMessageId: 'msg_spoof_sid',
      lastSenderRole: 'patient',
      lastSenderId: DOCTOR_VERIFIED,
    }),
  );
  await assertFails(
    updateDoc(doc(pDb, 'chats', chatId), {
      lastMessage: 'Tanpa lastMessageId baru',
      lastSenderRole: 'patient',
      lastSenderId: PATIENT_A,
    }),
  );

  // Dokter menyamar sebagai pasien atau mengubah metadata milik pasien / bot flag
  await assertFails(
    updateDoc(doc(dDb, 'chats', chatId), {
      lastMessage: 'Dokter mengaku pasien',
      lastMessageId: 'msg_doc_as_pat',
      lastSenderRole: 'patient',
      lastSenderId: PATIENT_A,
    }),
  );
  await assertFails(
    updateDoc(doc(dDb, 'chats', chatId), {
      lastMessage: 'Dokter reset pat read',
      lastSenderRole: 'patient_read',
      unreadCountPatient: 0,
    }),
  );
  await assertFails(
    updateDoc(doc(dDb, 'chats', chatId), {
      patientName: 'Nama Pasien Diubah Dokter',
    }),
  );
  await assertFails(
    updateDoc(doc(dDb, 'chats', chatId), {
      hasInitialBotReplied: true,
    }),
  );

  // Pasien mengubah identitas dokter
  await assertFails(
    updateDoc(doc(pDb, 'chats', chatId), {
      doctorName: 'dr. Palsu, Sp.JP',
    }),
  );
  await assertFails(
    updateDoc(doc(pDb, 'chats', chatId), {
      doctorPhoto: 'https://evil.example/a.jpg',
    }),
  );

  // Manipulasi tipe data atau lonjakan unread counter tidak sah
  await assertFails(
    updateDoc(doc(pDb, 'chats', chatId), {
      lastMessage: 'String counter',
      lastMessageId: 'msg_bad_cnt_1',
      lastSenderRole: 'patient',
      lastSenderId: PATIENT_A,
      unreadCountDoctor: '5',
    }),
  );
  await assertFails(
    updateDoc(doc(pDb, 'chats', chatId), {
      lastMessage: 'Negative counter',
      lastMessageId: 'msg_bad_cnt_2',
      lastSenderRole: 'patient',
      lastSenderId: PATIENT_A,
      unreadCountDoctor: -1,
    }),
  );
  await assertFails(
    updateDoc(doc(pDb, 'chats', chatId), {
      lastMessage: 'Jump counter',
      lastMessageId: 'msg_bad_cnt_3',
      lastSenderRole: 'patient',
      lastSenderId: PATIENT_A,
      unreadCountDoctor: 10,
    }),
  );
  await assertFails(
    updateDoc(doc(pDb, 'chats', chatId), {
      unreadCountDoctor: 0,
      lastSenderRole: 'doctor_read',
    }),
  );
  await assertFails(
    updateDoc(doc(dDb, 'chats', chatId), {
      lastMessage: 'Doc bad counter',
      lastMessageId: 'msg_doc_bad_cnt',
      lastSenderRole: 'doctor',
      lastSenderId: DOCTOR_VERIFIED,
      unreadCountPatient: 50,
    }),
  );
  await assertFails(
    updateDoc(doc(dDb, 'chats', chatId), {
      unreadCountPatient: 0,
      lastSenderRole: 'patient_read',
    }),
  );

  // Penghapusan field terlindungi / wajib dan penambahan field tidak dikenal
  await assertFails(updateDoc(doc(pDb, 'chats', chatId), { patientId: deleteField() }));
  await assertFails(updateDoc(doc(pDb, 'chats', chatId), { doctorId: deleteField() }));
  await assertFails(updateDoc(doc(pDb, 'chats', chatId), { chatId: deleteField() }));
  await assertFails(
    updateDoc(doc(pDb, 'chats', chatId), {
      lastMessage: 'Hapus senderId',
      lastMessageId: 'msg_del_sid',
      lastSenderRole: 'patient',
      lastSenderId: deleteField(),
    }),
  );
  await assertFails(updateDoc(doc(pDb, 'chats', chatId), { patientName: deleteField() }));
  await assertFails(updateDoc(doc(pDb, 'chats', chatId), { unknownEvilField: true }));
});

function doctorDb(factory) {
  return factory(DOCTOR_VERIFIED);
}
