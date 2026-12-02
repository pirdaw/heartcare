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
  doc,
  getDoc,
  getDocs,
  collection,
  query,
  where,
  runTransaction,
  serverTimestamp,
  setDoc,
  updateDoc,
  increment,
} from 'firebase/firestore';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const TEST_PROJECT_ID = 'demo-heartcare-booking-chat';
const PROD_PROJECT_ID = 'heart-care-firebase-d19a0';
const FIRESTORE_HOST = '127.0.0.1';
const FIRESTORE_PORT = 8080;
const RULES_PATH = path.resolve(
  __dirname,
  '../../firestore.rules.booking-chat.draft',
);

const PATIENT_A = 'PatientUid_Alpha111';
const DOCTOR_A = 'DoctorUid_Verified333';
const OUTSIDER = 'OutsiderUid_666';
const ADMIN_UID = 'AdminUid_Root999';
const CHAT_ID = `chat_${PATIENT_A.toLowerCase()}_${DOCTOR_A.toLowerCase()}`;

let testEnv;

function userDb(uid, claims = {}) {
  return testEnv.authenticatedContext(uid, claims).firestore();
}

function makeWindow(offsetStartMinutes, durationMinutes = 30) {
  const startMs = Date.now() + offsetStartMinutes * 60 * 1000;
  const endMs = startMs + durationMinutes * 60 * 1000;
  return {
    startAt: Timestamp.fromMillis(startMs),
    endAt: Timestamp.fromMillis(endMs),
    startAtMillis: startMs,
    endAtMillis: endMs,
  };
}

async function seedDoctorsAndUsers() {
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'doctors', DOCTOR_A), {
      uid: DOCTOR_A,
      role: 'doctor',
      nama: 'dr. Andi Wijaya, Sp.JP',
      spesialis: 'Spesialis Jantung',
      isActive: true,
      verifiedByAdmin: true,
    });
    await setDoc(doc(db, 'users', PATIENT_A), {
      uid: PATIENT_A,
      role: 'patient',
      nama: 'Budi Pasien',
    });
  });
}

async function seedBookingAndChat({
  bookingId = 'booking_1',
  status = 'confirmed',
  offsetStartMinutes = -5,
  durationMinutes = 30,
  seedMessage = true,
}) {
  const win = makeWindow(offsetStartMinutes, durationMinutes);
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'consultation_bookings', bookingId), {
      id: bookingId,
      doctorId: DOCTOR_A,
      doctorName: 'dr. Andi Wijaya, Sp.JP',
      doctorSpecialty: 'Spesialis Jantung',
      doctorPhoto: '',
      dateKey: '2026-12-02',
      dateDisplay: '2 Des 2026',
      startMinutes: 540,
      endMinutes: 540 + durationMinutes,
      durationMinutes,
      timeSlot: '09.00 – 09.30',
      status,
      patientId: PATIENT_A,
      patientName: 'Budi Pasien',
      patientPhoto: '',
      patientPhone: '08123456789',
      chatId: CHAT_ID,
      startAt: win.startAt.toDate().toISOString(),
      endAt: win.endAt.toDate().toISOString(),
      createdAt: new Date().toISOString(),
    });
    await setDoc(doc(db, 'chats', CHAT_ID), {
      chatId: CHAT_ID,
      bookingId,
      patientId: PATIENT_A,
      patientName: 'Budi Pasien',
      patientPhoto: '',
      doctorId: DOCTOR_A,
      doctorName: 'dr. Andi Wijaya, Sp.JP',
      doctorPhoto: '',
      doctorSpecialty: 'Spesialis Jantung',
      startAt: win.startAt,
      endAt: win.endAt,
      startAtMillis: win.startAtMillis,
      endAtMillis: win.endAtMillis,
      dateKey: '2026-12-02',
      startMinutes: 540,
      endMinutes: 540 + durationMinutes,
      durationMinutes,
      status,
      bookingStatus: status,
      lastMessage: seedMessage ? 'Riwayat pesan sesi' : '',
      unreadCountDoctor: 0,
      unreadCountPatient: 0,
      createdAt: win.startAt,
      updatedAt: win.startAt,
    });
    if (seedMessage) {
      await setDoc(doc(db, 'chats', CHAT_ID, 'messages', 'msg_seed_1'), {
        id: 'msg_seed_1',
        senderId: PATIENT_A,
        senderRole: 'patient',
        senderName: 'Budi Pasien',
        message: 'Riwayat pesan sesi',
        localTimestamp: win.startAtMillis,
        isRead: false,
      });
    }
  });
  return win;
}

before(async () => {
  assert.notEqual(TEST_PROJECT_ID, PROD_PROJECT_ID);
  assert.ok(fs.existsSync(RULES_PATH), 'firestore.rules.booking-chat.draft harus ada');
  const rules = fs.readFileSync(RULES_PATH, 'utf8');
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
  await seedDoctorsAndUsers();
});

test('1. Transaksi atomik membuat booking confirmed + lock + chat room 30 menit secara sah', async () => {
  const db = userDb(PATIENT_A);
  const win = makeWindow(-5, 30);
  const bookingId = 'booking_tx_1';
  const lockId = `slot_${DOCTOR_A.toLowerCase()}_2026_12_02_540`;

  await assertSucceeds(
    runTransaction(db, async (tx) => {
      tx.set(doc(db, 'consultation_bookings', bookingId), {
        id: bookingId,
        doctorId: DOCTOR_A,
        doctorName: 'dr. Andi Wijaya, Sp.JP',
        doctorSpecialty: 'Spesialis Jantung',
        doctorPhoto: '',
        dateKey: '2026-12-02',
        dateDisplay: '2 Des 2026',
        startMinutes: 540,
        endMinutes: 570,
        durationMinutes: 30,
        timeSlot: '09.00 – 09.30',
        status: 'confirmed',
        patientId: PATIENT_A,
        patientName: 'Budi Pasien',
        patientPhoto: '',
        patientPhone: '',
        chatId: CHAT_ID,
        startAt: win.startAt.toDate().toISOString(),
        endAt: win.endAt.toDate().toISOString(),
        createdAt: new Date().toISOString(),
      });
      tx.set(doc(db, 'consultation_slot_locks', lockId), {
        lockId,
        bookingId,
        doctorId: DOCTOR_A,
        patientId: PATIENT_A,
        dateKey: '2026-12-02',
        startMinutes: 540,
        endMinutes: 570,
        durationMinutes: 30,
        status: 'confirmed',
        isBlocked: true,
        chatId: CHAT_ID,
      });
      tx.set(doc(db, 'chats', CHAT_ID), {
        chatId: CHAT_ID,
        bookingId,
        patientId: PATIENT_A,
        patientName: 'Budi Pasien',
        patientPhoto: '',
        doctorId: DOCTOR_A,
        doctorName: 'dr. Andi Wijaya, Sp.JP',
        doctorPhoto: '',
        doctorSpecialty: 'Spesialis Jantung',
        startAt: win.startAt,
        endAt: win.endAt,
        startAtMillis: win.startAtMillis,
        endAtMillis: win.endAtMillis,
        dateKey: '2026-12-02',
        startMinutes: 540,
        endMinutes: 570,
        durationMinutes: 30,
        status: 'confirmed',
        bookingStatus: 'confirmed',
        lastMessage: '',
        lastMessageTime: serverTimestamp(),
        lastMessageLocalTime: win.startAtMillis,
        lastSenderRole: 'patient',
        lastSenderId: PATIENT_A,
        unreadCountDoctor: 0,
        unreadCountPatient: 0,
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
    }),
  );
});

test('2. Hanya peserta booking yang dapat membaca room & riwayat pesan (non-peserta & admin ditolak)', async () => {
  await seedBookingAndChat({ status: 'confirmed', offsetStartMinutes: -5 });

  await assertSucceeds(getDoc(doc(userDb(PATIENT_A), 'chats', CHAT_ID)));
  await assertSucceeds(getDoc(doc(userDb(DOCTOR_A), 'chats', CHAT_ID)));
  await assertSucceeds(getDocs(collection(userDb(PATIENT_A), 'chats', CHAT_ID, 'messages')));
  await assertSucceeds(getDocs(collection(userDb(DOCTOR_A), 'chats', CHAT_ID, 'messages')));

  await assertFails(getDoc(doc(userDb(OUTSIDER), 'chats', CHAT_ID)));
  await assertFails(getDocs(collection(userDb(OUTSIDER), 'chats', CHAT_ID, 'messages')));
  await assertFails(getDoc(doc(userDb(ADMIN_UID, { admin: true }), 'chats', CHAT_ID)));
});

test('3. Mengirim pesan ditolak sebelum startAt berdasarkan server request.time', async () => {
  await seedBookingAndChat({ status: 'confirmed', offsetStartMinutes: 15, durationMinutes: 30 });

  await assertFails(
    setDoc(doc(userDb(PATIENT_A), 'chats', CHAT_ID, 'messages', 'msg_early'), {
      id: 'msg_early',
      senderId: PATIENT_A,
      senderRole: 'patient',
      senderName: 'Budi Pasien',
      message: 'Saya kirim sebelum jam mulai',
      timestamp: serverTimestamp(),
      localTimestamp: Date.now(),
      isRead: false,
    }),
  );
  await assertFails(
    updateDoc(doc(userDb(PATIENT_A), 'chats', CHAT_ID), {
      lastMessage: 'Sebelum jam mulai',
      lastMessageId: 'msg_early',
      lastSenderRole: 'patient',
      lastSenderId: PATIENT_A,
      unreadCountDoctor: increment(1),
    }),
  );
});

test('4. Mengirim pesan diizinkan saat sesi aktif [startAt, endAt)', async () => {
  await seedBookingAndChat({ status: 'confirmed', offsetStartMinutes: -5, durationMinutes: 30 });

  await assertSucceeds(
    setDoc(doc(userDb(PATIENT_A), 'chats', CHAT_ID, 'messages', 'msg_active_pat'), {
      id: 'msg_active_pat',
      senderId: PATIENT_A,
      senderRole: 'patient',
      senderName: 'Budi Pasien',
      message: 'Keluhan saat sesi aktif',
      timestamp: serverTimestamp(),
      localTimestamp: Date.now(),
      isRead: false,
    }),
  );
  await assertSucceeds(
    setDoc(doc(userDb(DOCTOR_A), 'chats', CHAT_ID, 'messages', 'msg_active_doc'), {
      id: 'msg_active_doc',
      senderId: DOCTOR_A,
      senderRole: 'doctor',
      senderName: 'dr. Andi Wijaya, Sp.JP',
      message: 'Baik, silakan jelaskan keluhannya.',
      timestamp: serverTimestamp(),
      localTimestamp: Date.now(),
      isRead: false,
    }),
  );
});

test('5. Setelah endAt lewat, chat read-only (riwayat terbaca, kirim pesan baru ditolak)', async () => {
  await seedBookingAndChat({ status: 'confirmed', offsetStartMinutes: -45, durationMinutes: 30 });

  // Membaca room dan riwayat tetap diizinkan
  await assertSucceeds(getDoc(doc(userDb(PATIENT_A), 'chats', CHAT_ID)));
  await assertSucceeds(getDocs(collection(userDb(PATIENT_A), 'chats', CHAT_ID, 'messages')));
  await assertSucceeds(getDocs(collection(userDb(DOCTOR_A), 'chats', CHAT_ID, 'messages')));

  // Mengirim pesan baru ditolak oleh request.time >= endAt
  await assertFails(
    setDoc(doc(userDb(PATIENT_A), 'chats', CHAT_ID, 'messages', 'msg_late'), {
      id: 'msg_late',
      senderId: PATIENT_A,
      senderRole: 'patient',
      senderName: 'Budi Pasien',
      message: 'Pesan setelah endAt',
      timestamp: serverTimestamp(),
      localTimestamp: Date.now(),
      isRead: false,
    }),
  );
  await assertFails(
    setDoc(doc(userDb(DOCTOR_A), 'chats', CHAT_ID, 'messages', 'msg_late_doc'), {
      id: 'msg_late_doc',
      senderId: DOCTOR_A,
      senderRole: 'doctor',
      senderName: 'dr. Andi Wijaya, Sp.JP',
      message: 'Balasan dokter setelah endAt',
      timestamp: serverTimestamp(),
      localTimestamp: Date.now(),
      isRead: false,
    }),
  );
});

test('6. Klien dilarang mengubah identitas peserta, bookingId, startAt, endAt, atau durasi', async () => {
  await seedBookingAndChat({ status: 'confirmed', offsetStartMinutes: -5, durationMinutes: 30 });
  const futureWin = makeWindow(60, 30);

  await assertFails(
    updateDoc(doc(userDb(PATIENT_A), 'chats', CHAT_ID), {
      patientId: OUTSIDER,
    }),
  );
  await assertFails(
    updateDoc(doc(userDb(PATIENT_A), 'chats', CHAT_ID), {
      bookingId: 'booking_palsu',
    }),
  );
  await assertFails(
    updateDoc(doc(userDb(PATIENT_A), 'chats', CHAT_ID), {
      startAt: futureWin.startAt,
      endAt: futureWin.endAt,
    }),
  );
  await assertFails(
    updateDoc(doc(userDb(DOCTOR_A), 'chats', CHAT_ID), {
      durationMinutes: 60,
    }),
  );
});

test('7. Akses ke chat room dan riwayat booking yang dibatalkan ditolak', async () => {
  await seedBookingAndChat({ status: 'Dibatalkan', offsetStartMinutes: -5, durationMinutes: 30 });

  await assertFails(getDoc(doc(userDb(PATIENT_A), 'chats', CHAT_ID)));
  await assertFails(getDoc(doc(userDb(DOCTOR_A), 'chats', CHAT_ID)));
  await assertFails(getDocs(collection(userDb(PATIENT_A), 'chats', CHAT_ID, 'messages')));
  await assertFails(
    setDoc(doc(userDb(PATIENT_A), 'chats', CHAT_ID, 'messages', 'msg_cancelled'), {
      id: 'msg_cancelled',
      senderId: PATIENT_A,
      senderRole: 'patient',
      senderName: 'Budi Pasien',
      message: 'Coba kirim pada booking dibatalkan',
      timestamp: serverTimestamp(),
      localTimestamp: Date.now(),
      isRead: false,
    }),
  );
});

test('8. Kompatibilitas chat umum tanpa booking tetap terjaga', async () => {
  const generalChatId = `chat_${PATIENT_A.toLowerCase()}_${DOCTOR_A.toLowerCase()}_gen`;
  const patientDb = userDb(PATIENT_A);

  await assertSucceeds(
    setDoc(doc(patientDb, 'chats', generalChatId), {
      chatId: generalChatId,
      patientId: PATIENT_A,
      doctorId: DOCTOR_A,
      patientName: 'Budi Pasien',
      doctorName: 'dr. Andi Wijaya, Sp.JP',
      lastMessage: '',
      unreadCountDoctor: 0,
      unreadCountPatient: 0,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    }),
  );
  await assertSucceeds(
    setDoc(doc(patientDb, 'chats', generalChatId, 'messages', 'msg_gen_1'), {
      id: 'msg_gen_1',
      senderId: PATIENT_A,
      senderRole: 'patient',
      senderName: 'Budi Pasien',
      message: 'Halo dokter',
      timestamp: serverTimestamp(),
      localTimestamp: Date.now(),
      isRead: false,
    }),
  );
});

test('9. Update ringkasan room chat saat sesi aktif berhasil, ditolak setelah endAt, dan reset unread read-only tetap diizinkan', async () => {
  await seedBookingAndChat({ status: 'confirmed', offsetStartMinutes: -5, durationMinutes: 30 });

  await assertSucceeds(
    updateDoc(doc(userDb(PATIENT_A), 'chats', CHAT_ID), {
      lastMessage: 'Pesan aktif',
      lastMessageTime: serverTimestamp(),
      lastMessageLocalTime: Date.now(),
      lastSenderRole: 'patient',
      lastSenderId: PATIENT_A,
      lastSenderName: 'Budi Pasien',
      lastMessageId: 'msg_upd_1',
      unreadCountDoctor: increment(1),
      updatedAt: serverTimestamp(),
    }),
  );

  // Setelah endAt lewat -> summary message update ditolak, reset unread read-only tetap diizinkan
  await testEnv.clearFirestore();
  await seedDoctorsAndUsers();
  await seedBookingAndChat({ status: 'confirmed', offsetStartMinutes: -45, durationMinutes: 30 });

  await assertFails(
    updateDoc(doc(userDb(PATIENT_A), 'chats', CHAT_ID), {
      lastMessage: 'Pesan terlambat',
      lastMessageId: 'msg_upd_late',
      lastSenderRole: 'patient',
      lastSenderId: PATIENT_A,
      unreadCountDoctor: increment(1),
      updatedAt: serverTimestamp(),
    }),
  );

  await assertSucceeds(
    updateDoc(doc(userDb(PATIENT_A), 'chats', CHAT_ID), {
      unreadCountPatient: 0,
      lastSenderRole: 'patient_read',
      updatedAt: serverTimestamp(),
    }),
  );
});

test('10. Transaksi pembatalan booking menyinkronkan status chats/{chatId} dan memblokir akses setelah dibatalkan', async () => {
  await seedBookingAndChat({ bookingId: 'booking_cancel_1', status: 'confirmed', offsetStartMinutes: -5 });
  const db = userDb(PATIENT_A);

  await assertSucceeds(
    runTransaction(db, async (tx) => {
      tx.update(doc(db, 'consultation_bookings', 'booking_cancel_1'), {
        status: 'Dibatalkan',
        updatedAt: new Date().toISOString(),
      });
      tx.update(doc(db, 'chats', CHAT_ID), {
        bookingId: 'booking_cancel_1',
        status: 'Dibatalkan',
        bookingStatus: 'Dibatalkan',
        updatedAt: serverTimestamp(),
      });
    }),
  );

  await assertFails(getDoc(doc(db, 'chats', CHAT_ID)));
});

test('11. Re-binding room yang sudah berakhir ke booking baru dalam transaksi berhasil tanpa duplikasi room', async () => {
  await seedBookingAndChat({
    bookingId: 'booking_old_ended',
    status: 'confirmed',
    offsetStartMinutes: -60,
    durationMinutes: 30,
  });

  const db = userDb(PATIENT_A);
  const newWin = makeWindow(-2, 30);
  const newBookingId = 'booking_new_2';

  await assertSucceeds(
    runTransaction(db, async (tx) => {
      tx.set(doc(db, 'consultation_bookings', newBookingId), {
        id: newBookingId,
        doctorId: DOCTOR_A,
        doctorName: 'dr. Andi Wijaya, Sp.JP',
        doctorSpecialty: 'Spesialis Jantung',
        doctorPhoto: '',
        dateKey: '2026-12-02',
        dateDisplay: '2 Des 2026',
        startMinutes: 600,
        endMinutes: 630,
        durationMinutes: 30,
        timeSlot: '10.00 – 10.30',
        status: 'confirmed',
        patientId: PATIENT_A,
        patientName: 'Budi Pasien',
        patientPhoto: '',
        patientPhone: '',
        chatId: CHAT_ID,
        startAt: newWin.startAt.toDate().toISOString(),
        endAt: newWin.endAt.toDate().toISOString(),
        createdAt: new Date().toISOString(),
      });
      tx.set(
        doc(db, 'chats', CHAT_ID),
        {
          bookingId: newBookingId,
          bookingStatus: 'confirmed',
          status: 'confirmed',
          startAt: newWin.startAt,
          endAt: newWin.endAt,
          startAtMillis: newWin.startAtMillis,
          endAtMillis: newWin.endAtMillis,
          dateKey: '2026-12-02',
          startMinutes: 600,
          endMinutes: 630,
          durationMinutes: 30,
          updatedAt: serverTimestamp(),
        },
        { merge: true },
      );
    }),
  );
});

test('12. Query booking terfilter patientId / doctorId & query slot locks diizinkan; query koleksi penuh atau lintas pasien ditolak', async () => {
  const lockId = `slot_${DOCTOR_A.toLowerCase()}_2026_12_02_540`;
  await seedBookingAndChat({ bookingId: 'booking_q_1', status: 'confirmed', offsetStartMinutes: -5 });
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'consultation_slot_locks', lockId), {
      lockId,
      bookingId: 'booking_q_1',
      doctorId: DOCTOR_A,
      patientId: PATIENT_A,
      dateKey: '2026-12-02',
      startMinutes: 540,
      endMinutes: 570,
      durationMinutes: 30,
      status: 'confirmed',
      isBlocked: true,
      chatId: CHAT_ID,
    });
  });

  // Pasien membaca booking miliknya (patientId == PATIENT_A) + cek ketersediaan slot via consultation_slot_locks
  await assertSucceeds(
    getDocs(
      query(
        collection(userDb(PATIENT_A), 'consultation_bookings'),
        where('patientId', '==', PATIENT_A),
      ),
    ),
  );
  await assertSucceeds(
    getDocs(
      query(
        collection(userDb('PatientUid_Beta222'), 'consultation_slot_locks'),
        where('doctorId', '==', DOCTOR_A),
        where('dateKey', '==', '2026-12-02'),
      ),
    ),
  );

  // Dokter membaca booking miliknya (doctorId == DOCTOR_A)
  await assertSucceeds(
    getDocs(
      query(
        collection(userDb(DOCTOR_A), 'consultation_bookings'),
        where('doctorId', '==', DOCTOR_A),
      ),
    ),
  );

  // Query tanpa filter peserta atau query consultation_bookings milik pihak lain ditolak
  await assertFails(getDocs(collection(userDb(PATIENT_A), 'consultation_bookings')));
  await assertFails(
    getDocs(
      query(
        collection(userDb('PatientUid_Beta222'), 'consultation_bookings'),
        where('doctorId', '==', DOCTOR_A),
      ),
    ),
  );
  await assertFails(
    getDocs(
      query(
        collection(userDb(OUTSIDER), 'consultation_bookings'),
        where('patientId', '==', PATIENT_A),
      ),
    ),
  );
});

test('13. Non-peserta ditolak membaca dokumen booking maupun melepaskan slot lock orang lain', async () => {
  const lockId = `slot_${DOCTOR_A.toLowerCase()}_2026_12_02_540`;
  await seedBookingAndChat({ bookingId: 'booking_q_2', status: 'confirmed', offsetStartMinutes: -5 });
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'consultation_slot_locks', lockId), {
      lockId,
      bookingId: 'booking_q_2',
      doctorId: DOCTOR_A,
      patientId: PATIENT_A,
      dateKey: '2026-12-02',
      startMinutes: 540,
      endMinutes: 570,
      durationMinutes: 30,
      status: 'confirmed',
      isBlocked: true,
      chatId: CHAT_ID,
    });
  });

  await assertFails(getDoc(doc(userDb(OUTSIDER), 'consultation_bookings', 'booking_q_2')));
  await assertFails(
    updateDoc(doc(userDb(OUTSIDER), 'consultation_bookings', 'booking_q_2'), {
      status: 'Dibatalkan',
    }),
  );
  await assertFails(
    updateDoc(doc(userDb(OUTSIDER), 'consultation_slot_locks', lockId), {
      isBlocked: false,
      status: 'Dibatalkan',
    }),
  );
});

test('14. Status in_progress mengizinkan chat di [startAt, endAt) & chat tetap read-only tepat saat endAt walau status belum completed', async () => {
  // 14a. Status in_progress dalam rentang [startAt, endAt): pasien & dokter boleh kirim pesan
  await seedBookingAndChat({
    bookingId: 'booking_ip_1',
    status: 'in_progress',
    offsetStartMinutes: -5,
    durationMinutes: 30,
  });

  await assertSucceeds(
    setDoc(doc(userDb(PATIENT_A), 'chats', CHAT_ID, 'messages', 'msg_ip_1'), {
      id: 'msg_ip_1',
      senderId: PATIENT_A,
      senderRole: 'patient',
      senderName: 'Budi Pasien',
      message: 'Selamat pagi dok, sesi sedang berlangsung.',
      localTimestamp: Date.now(),
      isRead: false,
    }),
  );
  await assertSucceeds(
    setDoc(doc(userDb(DOCTOR_A), 'chats', CHAT_ID, 'messages', 'msg_ip_2'), {
      id: 'msg_ip_2',
      senderId: DOCTOR_A,
      senderRole: 'doctor',
      senderName: 'dr. Andi Wijaya, Sp.JP',
      message: 'Halo Budi, silakan ceritakan keluhannya.',
      localTimestamp: Date.now(),
      isRead: false,
    }),
  );

  // 14b. Lewat endAt tetapi status masih in_progress (update status terlambat): Rules TETAP menolak pesan baru (read-only)
  await testEnv.clearFirestore();
  await seedDoctorsAndUsers();
  await seedBookingAndChat({
    bookingId: 'booking_ip_expired',
    status: 'in_progress',
    offsetStartMinutes: -35,
    durationMinutes: 30,
  });

  await assertSucceeds(getDoc(doc(userDb(PATIENT_A), 'chats', CHAT_ID)));
  await assertSucceeds(
    getDoc(doc(userDb(PATIENT_A), 'chats', CHAT_ID, 'messages', 'msg_seed_1')),
  );
  await assertFails(
    setDoc(doc(userDb(PATIENT_A), 'chats', CHAT_ID, 'messages', 'msg_late_ip'), {
      id: 'msg_late_ip',
      senderId: PATIENT_A,
      senderRole: 'patient',
      senderName: 'Budi Pasien',
      message: 'Pesan setelah endAt walau status masih in_progress',
      localTimestamp: Date.now(),
      isRead: false,
    }),
  );
});

test('15. Transisi terjadwal confirmed -> in_progress -> completed divalidasi ketat dengan request.time', async () => {
  // 15a. Sebelum startAt: transisi confirmed -> in_progress HARUS ditolak
  await seedBookingAndChat({
    bookingId: 'booking_sched_1',
    status: 'confirmed',
    offsetStartMinutes: 10,
    durationMinutes: 30,
  });
  await assertFails(
    updateDoc(doc(userDb(PATIENT_A), 'consultation_bookings', 'booking_sched_1'), {
      status: 'in_progress',
      updatedAt: new Date().toISOString(),
    }),
  );

  // 15b. Dalam [startAt, endAt): transisi confirmed -> in_progress diizinkan, tetapi -> completed oleh pasien ditolak
  await testEnv.clearFirestore();
  await seedDoctorsAndUsers();
  await seedBookingAndChat({
    bookingId: 'booking_sched_2',
    status: 'confirmed',
    offsetStartMinutes: -5,
    durationMinutes: 30,
  });
  await assertFails(
    updateDoc(doc(userDb(PATIENT_A), 'consultation_bookings', 'booking_sched_2'), {
      status: 'completed',
      updatedAt: new Date().toISOString(),
    }),
  );
  await assertSucceeds(
    (() => {
      const patDb = userDb(PATIENT_A);
      return runTransaction(patDb, async (tx) => {
        tx.set(
          doc(patDb, 'consultation_bookings', 'booking_sched_2'),
          { status: 'in_progress', updatedAt: new Date().toISOString() },
          { merge: true },
        );
        tx.set(
          doc(patDb, 'chats', CHAT_ID),
          {
            bookingId: 'booking_sched_2',
            status: 'in_progress',
            bookingStatus: 'in_progress',
            updatedAt: serverTimestamp(),
          },
          { merge: true },
        );
      });
    })(),
  );

  // 15c. Setelah endAt: transisi in_progress -> completed diizinkan bagi peserta (meski peserta tidak sempat chat)
  await testEnv.clearFirestore();
  await seedDoctorsAndUsers();
  await seedBookingAndChat({
    bookingId: 'booking_sched_3',
    status: 'in_progress',
    offsetStartMinutes: -35,
    durationMinutes: 30,
  });
  await assertSucceeds(
    (() => {
      const patDb = userDb(PATIENT_A);
      return runTransaction(patDb, async (tx) => {
        tx.set(
          doc(patDb, 'consultation_bookings', 'booking_sched_3'),
          { status: 'completed', updatedAt: new Date().toISOString() },
          { merge: true },
        );
        tx.set(
          doc(patDb, 'chats', CHAT_ID),
          {
            bookingId: 'booking_sched_3',
            status: 'completed',
            bookingStatus: 'completed',
            updatedAt: serverTimestamp(),
          },
          { merge: true },
        );
      });
    })(),
  );
});

test('16. Kompatibilitas query Flutter (/doctors terfilter verified, /users owner & admin, serta /doctor_schedules)', async () => {
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'doctors', 'DoctorUid_Unverified'), {
      uid: 'DoctorUid_Unverified',
      role: 'doctor',
      nama: 'dr. Belum Verifikasi',
      isActive: true,
      verifiedByAdmin: false,
    });
  });

  // Query Flutter verifiedActiveDoctorsQuery berhasil meski ada dokter belum terverifikasi di koleksi
  await assertSucceeds(
    getDocs(
      query(
        collection(userDb(PATIENT_A), 'doctors'),
        where('role', '==', 'doctor'),
        where('isActive', '==', true),
        where('verifiedByAdmin', '==', true),
      ),
    ),
  );

  // Pasien dapat membaca status online dokter spesifik, tetapi tidak boleh list koleksi /doctors tanpa filter atau list /users
  await assertSucceeds(getDoc(doc(userDb(PATIENT_A), 'doctors', DOCTOR_A)));
  await assertFails(getDocs(collection(userDb(PATIENT_A), 'doctors')));
  await assertFails(getDocs(collection(userDb(PATIENT_A), 'users')));
  await assertSucceeds(getDoc(doc(userDb(PATIENT_A), 'users', PATIENT_A)));
  await assertFails(getDoc(doc(userDb(PATIENT_A), 'users', DOCTOR_A)));

  // Least privilege: Admin dapat melist /doctors, tetapi tetap ditolak membaca/melist profil medis /users
  await assertFails(getDocs(collection(userDb(ADMIN_UID, { admin: true }), 'users')));
  await assertSucceeds(getDocs(collection(userDb(ADMIN_UID, { admin: true }), 'doctors')));

  // Dokter terverifikasi dapat mengatur jadwal praktik 30 menit dan pasien dapat membacanya
  await assertSucceeds(
    setDoc(doc(userDb(DOCTOR_A), 'doctor_schedules', `${DOCTOR_A}_2026-12-02`), {
      id: `${DOCTOR_A}_2026-12-02`,
      doctorId: DOCTOR_A,
      dateKey: '2026-12-02',
      startMinutes: 480,
      endMinutes: 720,
      durationMinutes: 30,
      isActive: true,
    }),
  );
  await assertSucceeds(
    getDocs(
      query(
        collection(userDb(PATIENT_A), 'doctor_schedules'),
        where('doctorId', '==', DOCTOR_A),
      ),
    ),
  );
});
