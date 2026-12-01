const test = require('node:test');
const assert = require('node:assert/strict');
const { Timestamp } = require('firebase-admin/firestore');
const { AccessToken2 } = require('../node_modules/agora-token/src/AccessToken2');

const {
  DEFAULT_RING_TTL_MS,
  DEFAULT_SESSION_TTL_MS,
  createGenerateAgoraTokenHandler,
  deriveAgoraUid,
  deriveChannelName,
  isFallbackOrInvalidParticipantId,
} = require('../src/agoraTokenService');
const {
  createAcceptCallHandler,
  createCreateCallSessionHandler,
  createEndCallHandler,
} = require('../src/callSessionService');
const { computeChatId } = require('../src/callValidation');
const {
  createCapturingLogger,
  createTransactionalFirebaseMocks,
} = require('./helpers/mockFirebase');

// Dummy non-production test credentials for offline unit testing only
const TEST_APP_ID = '0123456789abcdef0123456789abcdef';
const TEST_APP_CERT = 'fedcba9876543210fedcba9876543210';

const PATIENT_UID = 'PatientUid_AbC101';
const DOCTOR_UID = 'DoctorUid_XyZ202';
const OUTSIDER_UID = 'OutsiderUid_303';
const ADMIN_UID = 'AdminUid_999';

const START_NOW_MS = 1_796_000_000_000;

function buildTokenTestFixture({ nowMsRef } = {}) {
  const getNow = nowMsRef || (() => START_NOW_MS);
  const callId = 'call_1796000000_4321';
  const chatId = computeChatId(PATIENT_UID, DOCTOR_UID);

  const collections = {
    video_calls: {
      [callId]: {
        callId,
        chatId,
        patientId: PATIENT_UID,
        doctorId: DOCTOR_UID,
        callerId: PATIENT_UID,
        receiverId: DOCTOR_UID,
        callerRole: 'patient',
        receiverRole: 'doctor',
        status: 'calling',
        createdAt: Timestamp.fromMillis(START_NOW_MS - 10_000),
        updatedAt: Timestamp.fromMillis(START_NOW_MS - 10_000),
        acceptedAt: null,
        endedAt: null,
        ringExpiresAt: Timestamp.fromMillis(START_NOW_MS + 80_000),
        sessionExpiresAt: null,
        createdByServer: true,
      },
    },
    chats: {
      [chatId]: {
        chatId,
        patientId: PATIENT_UID,
        doctorId: DOCTOR_UID,
        callSession: {
          callId,
          chatId,
          patientId: PATIENT_UID,
          doctorId: DOCTOR_UID,
          status: 'calling',
          createdByServer: true,
        },
      },
    },
    call_locks: {
      [PATIENT_UID]: {
        uid: PATIENT_UID,
        activeCallId: callId,
        chatId,
        status: 'calling',
      },
      [DOCTOR_UID]: {
        uid: DOCTOR_UID,
        activeCallId: callId,
        chatId,
        status: 'calling',
      },
    },
    users: {
      [PATIENT_UID]: {
        uid: PATIENT_UID,
        role: 'patient',
        nama: 'Pasien Uji',
        isActive: true,
      },
      [DOCTOR_UID]: {
        uid: DOCTOR_UID,
        role: 'doctor',
        nama: 'dr. Dokter Uji, Sp.JP',
        isActive: true,
      },
      [OUTSIDER_UID]: {
        uid: OUTSIDER_UID,
        role: 'patient',
        nama: 'Pengguna Lain',
        isActive: true,
      },
    },
    doctors: {
      [DOCTOR_UID]: {
        uid: DOCTOR_UID,
        role: 'doctor',
        nama: 'dr. Dokter Uji, Sp.JP',
        sip: '1823/SIP/2026',
        spesialis: 'Spesialis Jantung',
        isActive: true,
      },
    },
  };

  const authUsers = {
    [PATIENT_UID]: { uid: PATIENT_UID, disabled: false, customClaims: {} },
    [DOCTOR_UID]: { uid: DOCTOR_UID, disabled: false, customClaims: {} },
    [OUTSIDER_UID]: { uid: OUTSIDER_UID, disabled: false, customClaims: {} },
    [ADMIN_UID]: {
      uid: ADMIN_UID,
      disabled: false,
      customClaims: { admin: true },
    },
  };

  const mocks = createTransactionalFirebaseMocks({
    collections,
    authUsers,
    nowMs: getNow,
  });

  return { callId, chatId, authUsers, ...mocks };
}

test('Token: pengguna tidak login ditolak (unauthenticated)', async () => {
  const { db, auth } = buildTokenTestFixture();
  const handler = createGenerateAgoraTokenHandler({
    db,
    auth,
    getAppId: () => TEST_APP_ID,
    getAppCertificate: () => TEST_APP_CERT,
    nowMs: () => START_NOW_MS,
    logger: createCapturingLogger(),
  });

  await assert.rejects(
    () => handler({ auth: null, data: { callId: 'call_1796000000_4321' } }),
    (err) => err.code === 'unauthenticated',
  );
});

test('Token: admin ditolak melalui token claim maupun live Auth claim', async () => {
  const { callId, db, auth, store } = buildTokenTestFixture();
  store.video_calls.call_admin = {
    ...store.video_calls[callId],
    callId: 'call_admin',
    patientId: ADMIN_UID,
    callerId: ADMIN_UID,
    chatId: computeChatId(ADMIN_UID, DOCTOR_UID),
  };
  store.chats[computeChatId(ADMIN_UID, DOCTOR_UID)] = {
    chatId: computeChatId(ADMIN_UID, DOCTOR_UID),
    patientId: ADMIN_UID,
    doctorId: DOCTOR_UID,
    callSession: {
      callId: 'call_admin',
      status: 'calling',
      createdByServer: true,
    },
  };

  const handler = createGenerateAgoraTokenHandler({
    db,
    auth,
    getAppId: () => TEST_APP_ID,
    getAppCertificate: () => TEST_APP_CERT,
    nowMs: () => START_NOW_MS,
    logger: createCapturingLogger(),
  });

  await assert.rejects(
    () =>
      handler({
        auth: { uid: ADMIN_UID, token: { admin: true } },
        data: { callId },
      }),
    (err) => err.code === 'permission-denied',
  );

  await assert.rejects(
    () =>
      handler({
        auth: { uid: ADMIN_UID, token: {} },
        data: { callId: 'call_admin' },
      }),
    (err) => err.code === 'permission-denied',
  );
});

test('Token: saat calling hanya caller yang mendapat token ber-TTL <= sisa ringExpiresAt; receiver ditolak hingga acceptCall', async () => {
  let clockMs = START_NOW_MS;
  const { callId, db, auth } = buildTokenTestFixture({ nowMsRef: () => clockMs });
  const logger = createCapturingLogger();

  const genToken = createGenerateAgoraTokenHandler({
    db,
    auth,
    getAppId: () => TEST_APP_ID,
    getAppCertificate: () => TEST_APP_CERT,
    nowMs: () => clockMs,
    logger,
  });
  const acceptCall = createAcceptCallHandler({
    db,
    auth,
    nowMs: () => clockMs,
    logger,
  });

  // 1. Caller mendapat token saat calling; TTL dipotong sesuai sisa ringExpiresAt (80 detik)
  const callerCallingRes = await genToken({
    auth: { uid: PATIENT_UID, token: {} },
    data: {
      callId,
      role: 'doctor',
      uid: 999999,
      channelName: 'spoofed_channel',
      ttlSeconds: 999999,
      patientId: OUTSIDER_UID,
    },
  });

  assert.equal(callerCallingRes.appId, TEST_APP_ID);
  assert.equal(callerCallingRes.channelName, callId);
  assert.equal(callerCallingRes.role, 'patient');
  assert.equal(callerCallingRes.ttlSeconds, 80);

  const parsedCallingToken = new AccessToken2();
  assert.equal(parsedCallingToken.from_string(callerCallingRes.token), true);
  assert.equal(parsedCallingToken.expire, 80);

  // 2. Receiver ditolak meminta token saat status masih calling (sebelum acceptCall)
  await assert.rejects(
    () =>
      genToken({
        auth: { uid: DOCTOR_UID, token: {} },
        data: { callId },
      }),
    (err) => err.code === 'permission-denied',
  );

  // 3. Receiver melakukan acceptCall -> kini keduanya mendapat token connected dengan UID berbeda
  clockMs += 5_000;
  await acceptCall({
    auth: { uid: DOCTOR_UID, token: {} },
    data: { callId },
  });

  const doctorConnectedRes = await genToken({
    auth: { uid: DOCTOR_UID, token: {} },
    data: { callId },
  });
  const patientConnectedRes = await genToken({
    auth: { uid: PATIENT_UID, token: {} },
    data: { callId },
  });

  assert.equal(doctorConnectedRes.role, 'doctor');
  assert.equal(doctorConnectedRes.sessionStatus, 'connected');
  assert.equal(doctorConnectedRes.ttlSeconds, 1800);
  assert.equal(patientConnectedRes.uid, callerCallingRes.uid);
  assert.notEqual(doctorConnectedRes.uid, patientConnectedRes.uid);

  const parsedDoctorToken = new AccessToken2();
  assert.equal(parsedDoctorToken.from_string(doctorConnectedRes.token), true);
  assert.equal(parsedDoctorToken.expire, 1800);
});

test('Token: sisa waktu ring terlalu singkat (< 5 detik) ditolak dengan failed-precondition', async () => {
  let clockMs = START_NOW_MS;
  const { callId, db, auth } = buildTokenTestFixture({ nowMsRef: () => clockMs });
  const genToken = createGenerateAgoraTokenHandler({
    db,
    auth,
    getAppId: () => TEST_APP_ID,
    getAppCertificate: () => TEST_APP_CERT,
    nowMs: () => clockMs,
    logger: createCapturingLogger(),
  });

  // ringExpiresAt adalah START_NOW_MS + 80_000; majukan sehingga tersisa hanya 3 detik
  clockMs = START_NOW_MS + 77_000;
  await assert.rejects(
    () =>
      genToken({
        auth: { uid: PATIENT_UID, token: {} },
        data: { callId },
      }),
    (err) => err.code === 'failed-precondition',
  );
});

test('Token: sesi non-server, pihak ketiga, dan ketidaksesuaian chats.callSession ditolak', async () => {
  const { callId, chatId, db, auth, store } = buildTokenTestFixture();
  store.video_calls.call_client_spoof = {
    ...store.video_calls[callId],
    callId: 'call_client_spoof',
    createdByServer: false,
  };

  const handler = createGenerateAgoraTokenHandler({
    db,
    auth,
    getAppId: () => TEST_APP_ID,
    getAppCertificate: () => TEST_APP_CERT,
    nowMs: () => START_NOW_MS,
    logger: createCapturingLogger(),
  });

  await assert.rejects(
    () =>
      handler({
        auth: { uid: OUTSIDER_UID, token: {} },
        data: { callId },
      }),
    (err) => err.code === 'permission-denied',
  );

  await assert.rejects(
    () =>
      handler({
        auth: { uid: PATIENT_UID, token: {} },
        data: { callId: 'call_client_spoof' },
      }),
    (err) => err.code === 'permission-denied',
  );

  // Simulasikan chats.callSession status tidak cocok (sudah terminal)
  store.chats[chatId].callSession.status = 'ended';
  await assert.rejects(
    () =>
      handler({
        auth: { uid: PATIENT_UID, token: {} },
        data: { callId },
      }),
    (err) => err.code === 'failed-precondition',
  );
});

test('Token: sesi terminal ditolak, sesi connected renewal berhasil & dipotong mendekati batas 2 jam', async () => {
  let clockMs = START_NOW_MS;
  const { db, auth, store } = buildTokenTestFixture({ nowMsRef: () => clockMs });
  store.video_calls = {};
  store.chats = {};
  store.call_locks = {};
  const logger = createCapturingLogger();

  const createCall = createCreateCallSessionHandler({
    db,
    auth,
    nowMs: () => clockMs,
    logger,
  });
  const acceptCall = createAcceptCallHandler({
    db,
    auth,
    nowMs: () => clockMs,
    logger,
  });
  const endCall = createEndCallHandler({
    db,
    auth,
    nowMs: () => clockMs,
    logger,
  });
  const genToken = createGenerateAgoraTokenHandler({
    db,
    auth,
    getAppId: () => TEST_APP_ID,
    getAppCertificate: () => TEST_APP_CERT,
    nowMs: () => clockMs,
    logger,
  });

  const created = await createCall({
    auth: { uid: PATIENT_UID, token: {} },
    data: { targetUserId: DOCTOR_UID },
  });

  clockMs += 10_000;
  await acceptCall({
    auth: { uid: DOCTOR_UID, token: {} },
    data: { callId: created.callId },
  });

  // Token awal & renewal saat connected
  const firstToken = await genToken({
    auth: { uid: PATIENT_UID, token: {} },
    data: { callId: created.callId },
  });
  assert.equal(firstToken.ttlSeconds, 1800);

  // Mendekati akhir batas 2 jam (tersisa 400 detik) -> TTL dipotong agar tidak melampaui sessionExpiresAt
  clockMs += DEFAULT_SESSION_TTL_MS - 400_000;
  const renewedNearEnd = await genToken({
    auth: { uid: PATIENT_UID, token: {} },
    data: { callId: created.callId },
  });
  assert.equal(renewedNearEnd.uid, firstToken.uid);
  assert.equal(renewedNearEnd.ttlSeconds, 400);

  // Akhiri panggilan -> token ditolak & lock bersih
  await endCall({
    auth: { uid: PATIENT_UID, token: {} },
    data: { callId: created.callId },
  });

  assert.equal(store.call_locks[PATIENT_UID], undefined);
  assert.equal(store.call_locks[DOCTOR_UID], undefined);

  await assert.rejects(
    () =>
      genToken({
        auth: { uid: DOCTOR_UID, token: {} },
        data: { callId: created.callId },
      }),
    (err) => err.code === 'failed-precondition',
  );
});

test('Token: akun peserta dinonaktifkan sebelum token renewal ditolak', async () => {
  let clockMs = START_NOW_MS;
  const { db, auth, store, authUsers } = buildTokenTestFixture({
    nowMsRef: () => clockMs,
  });
  store.video_calls = {};
  store.chats = {};
  store.call_locks = {};
  const logger = createCapturingLogger();

  const createCall = createCreateCallSessionHandler({
    db,
    auth,
    nowMs: () => clockMs,
    logger,
  });
  const acceptCall = createAcceptCallHandler({
    db,
    auth,
    nowMs: () => clockMs,
    logger,
  });
  const genToken = createGenerateAgoraTokenHandler({
    db,
    auth,
    getAppId: () => TEST_APP_ID,
    getAppCertificate: () => TEST_APP_CERT,
    nowMs: () => clockMs,
    logger,
  });

  const created = await createCall({
    auth: { uid: PATIENT_UID, token: {} },
    data: { targetUserId: DOCTOR_UID },
  });
  clockMs += 5_000;
  await acceptCall({
    auth: { uid: DOCTOR_UID, token: {} },
    data: { callId: created.callId },
  });

  // Dinonaktifkan sebelum renewal
  authUsers[DOCTOR_UID].disabled = true;
  await assert.rejects(
    () =>
      genToken({
        auth: { uid: PATIENT_UID, token: {} },
        data: { callId: created.callId },
      }),
    (err) => err.code === 'permission-denied',
  );
});

test('Token: ring timeout otomatis menandai missed, membersihkan lock, dan token serta cert tidak muncul di log', async () => {
  let clockMs = START_NOW_MS;
  const { db, auth, store } = buildTokenTestFixture({ nowMsRef: () => clockMs });
  store.video_calls = {};
  store.chats = {};
  store.call_locks = {};
  const logger = createCapturingLogger();

  const createCall = createCreateCallSessionHandler({
    db,
    auth,
    nowMs: () => clockMs,
    logger,
  });
  const genToken = createGenerateAgoraTokenHandler({
    db,
    auth,
    getAppId: () => TEST_APP_ID,
    getAppCertificate: () => TEST_APP_CERT,
    nowMs: () => clockMs,
    logger,
  });

  const created = await createCall({
    auth: { uid: PATIENT_UID, token: {} },
    data: { targetUserId: DOCTOR_UID },
  });

  const tokenWhileRinging = await genToken({
    auth: { uid: PATIENT_UID, token: {} },
    data: { callId: created.callId },
  });
  assert.ok(tokenWhileRinging.token.startsWith('007'));
  assert.equal(tokenWhileRinging.ttlSeconds, DEFAULT_RING_TTL_MS / 1000);

  // Lewati ring timeout (90 detik)
  clockMs += DEFAULT_RING_TTL_MS + 1000;

  await assert.rejects(
    () =>
      genToken({
        auth: { uid: PATIENT_UID, token: {} },
        data: { callId: created.callId },
      }),
    (err) => err.code === 'failed-precondition',
  );

  assert.equal(store.video_calls[created.callId].status, 'missed');
  assert.equal(store.call_locks[PATIENT_UID], undefined);
  assert.equal(store.call_locks[DOCTOR_UID], undefined);

  const serializedLogs = JSON.stringify(logger.entries);
  assert.equal(serializedLogs.includes(tokenWhileRinging.token), false);
  assert.equal(serializedLogs.includes(TEST_APP_CERT), false);
  assert.equal(serializedLogs.includes('007'), false);
});

test('Helper & exports: semua callable Stage 1B-1.2A diekspor dari functions/index.js tanpa secret runtime', () => {
  assert.equal(deriveChannelName('call_1796_01'), 'call_1796_01');
  assert.throws(() => deriveChannelName('bad channel!'), /Format callId/);
  assert.equal(isFallbackOrInvalidParticipantId('patient_nadea'), true);
  assert.equal(isFallbackOrInvalidParticipantId(PATIENT_UID), false);

  const pUid = deriveAgoraUid(PATIENT_UID, 'call_x', 'patient');
  const dUid = deriveAgoraUid(DOCTOR_UID, 'call_x', 'doctor');
  assert.ok(pUid >= 1 && pUid <= 1_073_741_823);
  assert.ok(dUid >= 1_073_741_825 && dUid <= 2_147_483_647);

  const functionsEntry = require('../index.js');
  assert.ok(functionsEntry.createCallSession);
  assert.ok(functionsEntry.acceptCall);
  assert.ok(functionsEntry.endCall);
  assert.ok(functionsEntry.generateAgoraToken);
});
