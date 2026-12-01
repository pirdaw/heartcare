const test = require('node:test');
const assert = require('node:assert/strict');
const { Timestamp } = require('firebase-admin/firestore');

const {
  createAcceptCallHandler,
  createCreateCallSessionHandler,
  createEndCallHandler,
} = require('../src/callSessionService');
const {
  createGenerateAgoraTokenHandler,
  DEFAULT_RING_TTL_MS,
  DEFAULT_SESSION_TTL_MS,
} = require('../src/agoraTokenService');
const { computeChatId } = require('../src/callValidation');
const {
  createCapturingLogger,
  createTransactionalFirebaseMocks,
} = require('./helpers/mockFirebase');

const TEST_APP_ID = '0123456789abcdef0123456789abcdef';
const TEST_APP_CERT = 'fedcba9876543210fedcba9876543210';

const PATIENT_A = 'PatientUid_Alpha111';
const PATIENT_B = 'PatientUid_Beta222';
const DOCTOR_A = 'DoctorUid_Gamma333';
const DOCTOR_B = 'DoctorUid_Delta444';
const DISABLED_USER = 'DisabledUid_555';
const ADMIN_UID = 'AdminUid_Root999';
const INACTIVE_DOCTOR = 'DoctorUid_Inactive666';
const FAKE_HEURISTIC_PATIENT = 'PatientUid_Heuristic777';
const NO_PROFILE_USER = 'OrphanUid_NoProfile888';

function buildScenario({ nowMsRef } = {}) {
  let clock = 1_796_500_000_000;
  const getNow = nowMsRef || (() => clock);
  const advanceClock = (ms) => {
    clock += ms;
  };

  const collections = {
    video_calls: {},
    chats: {},
    call_locks: {},
    users: {
      [PATIENT_A]: {
        uid: PATIENT_A,
        role: 'patient',
        nama: 'Budi Santoso',
        fotoProfil: 'https://example.com/p1.png',
        isActive: true,
      },
      [PATIENT_B]: {
        uid: PATIENT_B,
        role: 'patient',
        nama: 'Siti Rahma',
        isActive: true,
      },
      [DOCTOR_A]: {
        uid: DOCTOR_A,
        role: 'doctor',
        nama: 'dr. Andi Wijaya, Sp.JP',
        foto: 'https://example.com/d1.png',
        spesialis: 'Spesialis Jantung',
        isActive: true,
      },
      [DOCTOR_B]: {
        uid: DOCTOR_B,
        role: 'doctor',
        nama: 'dr. Rina Hartono, Sp.JP',
        isActive: true,
      },
      [DISABLED_USER]: {
        uid: DISABLED_USER,
        role: 'patient',
        nama: 'Akun Nonaktif',
        isActive: true,
      },
      [INACTIVE_DOCTOR]: {
        uid: INACTIVE_DOCTOR,
        role: 'doctor',
        nama: 'dr. Nonaktif',
        isActive: false,
      },
      [FAKE_HEURISTIC_PATIENT]: {
        uid: FAKE_HEURISTIC_PATIENT,
        role: 'patient',
        nama: 'dr. Valent Menyamar',
        sip: 'SIP-9999',
        spesialis: 'Kardiologi',
        isActive: true,
      },
    },
    doctors: {
      [DOCTOR_A]: {
        uid: DOCTOR_A,
        role: 'doctor',
        nama: 'dr. Andi Wijaya, Sp.JP',
        sip: '101/SIP/2026',
        spesialis: 'Spesialis Jantung',
        isActive: true,
      },
      [DOCTOR_B]: {
        uid: DOCTOR_B,
        role: 'doctor',
        nama: 'dr. Rina Hartono, Sp.JP',
        sip: '202/SIP/2026',
        spesialis: 'Spesialis Jantung',
        isActive: true,
      },
      [INACTIVE_DOCTOR]: {
        uid: INACTIVE_DOCTOR,
        role: 'doctor',
        nama: 'dr. Nonaktif',
        isActive: false,
      },
    },
  };

  const authUsers = {
    [PATIENT_A]: { uid: PATIENT_A, disabled: false, customClaims: {} },
    [PATIENT_B]: { uid: PATIENT_B, disabled: false, customClaims: {} },
    [DOCTOR_A]: { uid: DOCTOR_A, disabled: false, customClaims: {} },
    [DOCTOR_B]: { uid: DOCTOR_B, disabled: false, customClaims: {} },
    [DISABLED_USER]: { uid: DISABLED_USER, disabled: true, customClaims: {} },
    [ADMIN_UID]: {
      uid: ADMIN_UID,
      disabled: false,
      customClaims: { admin: true },
    },
    [INACTIVE_DOCTOR]: { uid: INACTIVE_DOCTOR, disabled: false, customClaims: {} },
    [FAKE_HEURISTIC_PATIENT]: {
      uid: FAKE_HEURISTIC_PATIENT,
      disabled: false,
      customClaims: {},
    },
    [NO_PROFILE_USER]: { uid: NO_PROFILE_USER, disabled: false, customClaims: {} },
  };

  const logger = createCapturingLogger();
  let authGetUserCalls = 0;
  const mocks = createTransactionalFirebaseMocks({
    collections,
    authUsers,
    nowMs: getNow,
  });

  const wrappedAuth = {
    async getUser(uid) {
      authGetUserCalls += 1;
      return mocks.auth.getUser(uid);
    },
  };

  const createCallSession = createCreateCallSessionHandler({
    db: mocks.db,
    auth: wrappedAuth,
    nowMs: getNow,
    logger,
  });
  const acceptCall = createAcceptCallHandler({
    db: mocks.db,
    auth: wrappedAuth,
    nowMs: getNow,
    logger,
  });
  const endCall = createEndCallHandler({
    db: mocks.db,
    auth: wrappedAuth,
    nowMs: getNow,
    logger,
  });
  const generateAgoraToken = createGenerateAgoraTokenHandler({
    db: mocks.db,
    auth: wrappedAuth,
    getAppId: () => TEST_APP_ID,
    getAppCertificate: () => TEST_APP_CERT,
    nowMs: getNow,
    logger,
  });

  return {
    db: mocks.db,
    auth: wrappedAuth,
    store: mocks.store,
    stats: mocks.stats,
    getAuthGetUserCalls: () => authGetUserCalls,
    resetAuthGetUserCalls: () => {
      authGetUserCalls = 0;
    },
    authUsers,
    logger,
    getNow,
    advanceClock,
    createCallSession,
    acceptCall,
    endCall,
    generateAgoraToken,
  };
}

test('1. Unauthenticated ditolak di seluruh endpoint lifecycle & token', async () => {
  const ctx = buildScenario();
  for (const fn of [
    () => ctx.createCallSession({ auth: null, data: { targetUserId: DOCTOR_A } }),
    () => ctx.acceptCall({ auth: null, data: { callId: 'call_1234' } }),
    () => ctx.endCall({ auth: null, data: { callId: 'call_1234' } }),
    () => ctx.generateAgoraToken({ auth: null, data: { callId: 'call_1234' } }),
  ]) {
    await assert.rejects(fn, (err) => err.code === 'unauthenticated');
  }
});

test('2. Admin ditolak baik sebagai pemanggil maupun sebagai target penerima', async () => {
  const ctx = buildScenario();

  await assert.rejects(
    () =>
      ctx.createCallSession({
        auth: { uid: ADMIN_UID, token: { admin: true } },
        data: { targetUserId: DOCTOR_A },
      }),
    (err) => err.code === 'permission-denied',
  );

  await assert.rejects(
    () =>
      ctx.createCallSession({
        auth: { uid: DOCTOR_A, token: {} },
        data: { targetUserId: ADMIN_UID },
      }),
    (err) => err.code === 'permission-denied',
  );
});

test('3. Akun disabled & akun tanpa profil users valid ditolak', async () => {
  const ctx = buildScenario();

  await assert.rejects(
    () =>
      ctx.createCallSession({
        auth: { uid: DISABLED_USER, token: {} },
        data: { targetUserId: DOCTOR_A },
      }),
    (err) => err.code === 'permission-denied',
  );

  await assert.rejects(
    () =>
      ctx.createCallSession({
        auth: { uid: DOCTOR_A, token: {} },
        data: { targetUserId: DISABLED_USER },
      }),
    (err) => err.code === 'permission-denied',
  );

  await assert.rejects(
    () =>
      ctx.createCallSession({
        auth: { uid: NO_PROFILE_USER, token: {} },
        data: { targetUserId: DOCTOR_A },
      }),
    (err) => err.code === 'permission-denied',
  );
});

test('4. Pasangan pasien-dokter valid membuat video_calls & lock; caller mendapat token saat calling dan receiver setelah acceptCall', async () => {
  const ctx = buildScenario();

  const res = await ctx.createCallSession({
    auth: { uid: PATIENT_A, token: {} },
    data: {
      targetUserId: DOCTOR_A,
      patientId: PATIENT_B,
      doctorId: DOCTOR_B,
      callerId: PATIENT_B,
      receiverId: DOCTOR_B,
      role: 'doctor',
    },
  });

  assert.equal(res.status, 'calling');
  assert.equal(res.patientId, PATIENT_A);
  assert.equal(res.doctorId, DOCTOR_A);
  assert.equal(res.callerId, PATIENT_A);
  assert.equal(res.receiverId, DOCTOR_A);
  assert.equal(res.callerRole, 'patient');
  assert.equal(res.receiverRole, 'doctor');

  const doc = ctx.store.video_calls[res.callId];
  assert.ok(doc);
  assert.equal(doc.createdByServer, true);
  assert.equal(doc.acceptedAt, null);
  assert.equal(doc.endedAt, null);
  assert.equal(doc.sessionExpiresAt, null);
  assert.ok(doc.createdAt instanceof Timestamp);
  assert.ok(doc.ringExpiresAt instanceof Timestamp);
  assert.equal(ctx.store.call_locks[PATIENT_A].activeCallId, res.callId);
  assert.equal(ctx.store.call_locks[DOCTOR_A].activeCallId, res.callId);

  // Caller memperoleh token calling; receiver ditolak hingga acceptCall
  const tokenCaller = await ctx.generateAgoraToken({
    auth: { uid: PATIENT_A, token: {} },
    data: { callId: res.callId },
  });
  assert.equal(tokenCaller.channelName, res.channelName);
  assert.ok(tokenCaller.ttlSeconds <= 90);

  await assert.rejects(
    () =>
      ctx.generateAgoraToken({
        auth: { uid: DOCTOR_A, token: {} },
        data: { callId: res.callId },
      }),
    (err) => err.code === 'permission-denied',
  );

  // Setelah acceptCall, receiver juga memperoleh token connected
  await ctx.acceptCall({
    auth: { uid: DOCTOR_A, token: {} },
    data: { callId: res.callId },
  });
  const tokenDoctor = await ctx.generateAgoraToken({
    auth: { uid: DOCTOR_A, token: {} },
    data: { callId: res.callId },
  });
  assert.equal(tokenDoctor.channelName, res.channelName);
  assert.notEqual(tokenCaller.uid, tokenDoctor.uid);
});

test('5. Pasangan dokter-dokter & pasien-pasien ditolak; heuristik nama/SIP tidak diakui sebagai dokter', async () => {
  const ctx = buildScenario();

  await assert.rejects(
    () =>
      ctx.createCallSession({
        auth: { uid: DOCTOR_A, token: {} },
        data: { targetUserId: DOCTOR_B },
      }),
    (err) => err.code === 'permission-denied',
  );

  await assert.rejects(
    () =>
      ctx.createCallSession({
        auth: { uid: PATIENT_A, token: {} },
        data: { targetUserId: PATIENT_B },
      }),
    (err) => err.code === 'permission-denied',
  );

  await assert.rejects(
    () =>
      ctx.createCallSession({
        auth: { uid: PATIENT_A, token: {} },
        data: { targetUserId: FAKE_HEURISTIC_PATIENT },
      }),
    (err) => err.code === 'permission-denied',
  );
});

test('6. Dokter tidak aktif (isActive: false) & UID fallback ditolak', async () => {
  const ctx = buildScenario();

  await assert.rejects(
    () =>
      ctx.createCallSession({
        auth: { uid: PATIENT_A, token: {} },
        data: { targetUserId: INACTIVE_DOCTOR },
      }),
    (err) => err.code === 'permission-denied',
  );

  for (const badId of [
    'doctor_default',
    'patient_user',
    'patient_nadea',
    'guest_user',
    'abc',
    'bad uid with spaces',
  ]) {
    await assert.rejects(
      () =>
        ctx.createCallSession({
          auth: { uid: PATIENT_A, token: {} },
          data: { targetUserId: badId },
        }),
      (err) => err.code === 'permission-denied',
    );
  }
});

test('7. Panggilan ganda ditolak saat caller atau receiver masih calling/connected', async () => {
  const ctx = buildScenario();

  const first = await ctx.createCallSession({
    auth: { uid: PATIENT_A, token: {} },
    data: { targetUserId: DOCTOR_A },
  });

  await assert.rejects(
    () =>
      ctx.createCallSession({
        auth: { uid: PATIENT_A, token: {} },
        data: { targetUserId: DOCTOR_B },
      }),
    (err) => err.code === 'failed-precondition',
  );

  await ctx.acceptCall({
    auth: { uid: DOCTOR_A, token: {} },
    data: { callId: first.callId },
  });

  await assert.rejects(
    () =>
      ctx.createCallSession({
        auth: { uid: PATIENT_B, token: {} },
        data: { targetUserId: DOCTOR_A },
      }),
    (err) => err.code === 'failed-precondition',
  );
});

test('8. Konkurensi: 2 create sama, arah berlawanan (Pasien->Dokter vs Dokter->Pasien), dan Pasien A->Dokter B vs Dokter C', async () => {
  // Kasus 8a: Dua create bersamaan dengan lock yang sama
  {
    const ctx = buildScenario();
    const results = await Promise.allSettled([
      ctx.createCallSession({
        auth: { uid: PATIENT_A, token: {} },
        data: { targetUserId: DOCTOR_A },
      }),
      ctx.createCallSession({
        auth: { uid: PATIENT_A, token: {} },
        data: { targetUserId: DOCTOR_A },
      }),
    ]);
    assert.equal(results.filter((r) => r.status === 'fulfilled').length, 1);
    assert.equal(results.filter((r) => r.status === 'rejected').length, 1);
  }

  // Kasus 8b: Pasien A memanggil Dokter A bersamaan dengan Dokter A memanggil Pasien A
  {
    const ctx = buildScenario();
    const results = await Promise.allSettled([
      ctx.createCallSession({
        auth: { uid: PATIENT_A, token: {} },
        data: { targetUserId: DOCTOR_A },
      }),
      ctx.createCallSession({
        auth: { uid: DOCTOR_A, token: {} },
        data: { targetUserId: PATIENT_A },
      }),
    ]);

    const fulfilled = results.filter((r) => r.status === 'fulfilled');
    const rejected = results.filter((r) => r.status === 'rejected');
    assert.equal(fulfilled.length, 1);
    assert.equal(rejected.length, 1);
    assert.equal(rejected[0].reason.code, 'failed-precondition');

    const winnerId = fulfilled[0].value.callId;
    assert.equal(ctx.store.call_locks[PATIENT_A].activeCallId, winnerId);
    assert.equal(ctx.store.call_locks[DOCTOR_A].activeCallId, winnerId);
    assert.equal(Object.keys(ctx.store.video_calls).length, 1);
  }

  // Kasus 8c: Pasien A memanggil Dokter A bersamaan dengan Pasien A memanggil Dokter B
  {
    const ctx = buildScenario();
    const results = await Promise.allSettled([
      ctx.createCallSession({
        auth: { uid: PATIENT_A, token: {} },
        data: { targetUserId: DOCTOR_A },
      }),
      ctx.createCallSession({
        auth: { uid: PATIENT_A, token: {} },
        data: { targetUserId: DOCTOR_B },
      }),
    ]);

    const fulfilled = results.filter((r) => r.status === 'fulfilled');
    const rejected = results.filter((r) => r.status === 'rejected');
    assert.equal(fulfilled.length, 1);
    assert.equal(rejected.length, 1);
    assert.equal(rejected[0].reason.code, 'failed-precondition');

    const winner = fulfilled[0].value;
    const loserDoctor = winner.doctorId === DOCTOR_A ? DOCTOR_B : DOCTOR_A;
    assert.equal(ctx.store.call_locks[loserDoctor], undefined);
    assert.equal(Object.keys(ctx.store.video_calls).length, 1);
  }
});

test('9. Retry transaksi pada createCallSession menjaga callId identik dan tidak menulis dokumen parsial', async () => {
  const ctx = buildScenario();
  const seenCallIds = [];
  let injectedConflict = false;

  ctx.db._setBeforeCommitHook(async ({ attempt, pendingOps, bumpVersion }) => {
    const setCallOp = pendingOps.find(
      (op) => op.type === 'set' && op.col === 'video_calls',
    );
    if (setCallOp) {
      seenCallIds.push(setCallOp.id);
    }
    if (!injectedConflict && attempt === 1) {
      injectedConflict = true;
      // Paksa version conflict pada call_locks/PATIENT_A sehingga transaksi harus retry
      bumpVersion('call_locks', PATIENT_A);
    }
  });

  const res = await ctx.createCallSession({
    auth: { uid: PATIENT_A, token: {} },
    data: { targetUserId: DOCTOR_A },
  });

  assert.equal(ctx.stats.lastTransactionAttempts, 2);
  assert.equal(seenCallIds.length, 2);
  assert.equal(seenCallIds[0], seenCallIds[1]);
  assert.equal(res.callId, seenCallIds[0]);
  assert.equal(Object.keys(ctx.store.video_calls).length, 1);
});

test('10. Receiver menerima panggilan; caller accept sendiri & pihak ketiga ditolak; Auth RPC tidak diulang pada retry acceptCall', async () => {
  const ctx = buildScenario();
  const call = await ctx.createCallSession({
    auth: { uid: DOCTOR_A, token: {} },
    data: { targetUserId: PATIENT_A },
  });

  await assert.rejects(
    () =>
      ctx.acceptCall({
        auth: { uid: DOCTOR_A, token: {} },
        data: { callId: call.callId },
      }),
    (err) => err.code === 'permission-denied',
  );

  await assert.rejects(
    () =>
      ctx.acceptCall({
        auth: { uid: PATIENT_B, token: {} },
        data: { callId: call.callId },
      }),
    (err) => err.code === 'permission-denied',
  );

  await assert.rejects(
    () =>
      ctx.endCall({
        auth: { uid: PATIENT_B, token: {} },
        data: { callId: call.callId },
      }),
    (err) => err.code === 'permission-denied',
  );

  // Paksa 1x retry pada acceptCall dan pastikan auth.getUser tetap hanya dipanggil sekali per peserta (total 2)
  ctx.resetAuthGetUserCalls();
  let forcedAcceptConflict = false;
  ctx.db._setBeforeCommitHook(async ({ attempt, bumpVersion }) => {
    if (!forcedAcceptConflict && attempt === 1) {
      forcedAcceptConflict = true;
      bumpVersion('call_locks', PATIENT_A);
    }
  });

  const accepted = await ctx.acceptCall({
    auth: { uid: PATIENT_A, token: {} },
    data: { callId: call.callId },
  });
  ctx.db._setBeforeCommitHook(null);

  assert.equal(ctx.stats.lastTransactionAttempts, 2);
  assert.equal(ctx.getAuthGetUserCalls(), 2);
  assert.equal(accepted.status, 'connected');
  assert.ok(ctx.store.video_calls[call.callId].acceptedAt instanceof Timestamp);
  assert.ok(
    ctx.store.video_calls[call.callId].sessionExpiresAt instanceof Timestamp,
  );
});

test('11. Akun peserta dinonaktifkan sebelum acceptCall ditolak tanpa mengubah status menjadi connected', async () => {
  const ctx = buildScenario();
  const call = await ctx.createCallSession({
    auth: { uid: PATIENT_A, token: {} },
    data: { targetUserId: DOCTOR_A },
  });

  ctx.authUsers[PATIENT_A].disabled = true;

  await assert.rejects(
    () =>
      ctx.acceptCall({
        auth: { uid: DOCTOR_A, token: {} },
        data: { callId: call.callId },
      }),
    (err) => err.code === 'permission-denied',
  );
  assert.equal(ctx.store.video_calls[call.callId].status, 'calling');
});

test('12. Race condition acceptCall vs endCall bersamaan selalu konsisten dan aman', async () => {
  const ctx = buildScenario();
  const call = await ctx.createCallSession({
    auth: { uid: PATIENT_A, token: {} },
    data: { targetUserId: DOCTOR_A },
  });

  const [acceptRes, endRes] = await Promise.allSettled([
    ctx.acceptCall({
      auth: { uid: DOCTOR_A, token: {} },
      data: { callId: call.callId },
    }),
    ctx.endCall({
      auth: { uid: PATIENT_A, token: {} },
      data: { callId: call.callId },
    }),
  ]);

  assert.equal(endRes.status, 'fulfilled');
  const finalStatus = ctx.store.video_calls[call.callId].status;
  assert.ok(finalStatus === 'ended' || finalStatus === 'cancelled');
  if (finalStatus === 'cancelled') {
    assert.equal(acceptRes.status, 'rejected');
    assert.equal(acceptRes.reason.code, 'failed-precondition');
  }
  assert.equal(ctx.store.call_locks[PATIENT_A], undefined);
  assert.equal(ctx.store.call_locks[DOCTOR_A], undefined);
});

test('13. Validasi endCall: tolak non-server-owned, chatId tidak cocok, outsider, dan callId tidak ditemukan', async () => {
  const ctx = buildScenario();
  const targetChatId = computeChatId(PATIENT_A, DOCTOR_A);
  ctx.store.chats[targetChatId] = {
    chatId: targetChatId,
    patientId: PATIENT_A,
    doctorId: DOCTOR_A,
  };

  ctx.store.video_calls.call_non_server = {
    callId: 'call_non_server',
    chatId: targetChatId,
    patientId: PATIENT_A,
    doctorId: DOCTOR_A,
    callerId: PATIENT_A,
    receiverId: DOCTOR_A,
    status: 'calling',
    createdByServer: false,
  };

  ctx.store.video_calls.call_bad_chat = {
    callId: 'call_bad_chat',
    chatId: computeChatId(PATIENT_B, DOCTOR_A),
    patientId: PATIENT_A,
    doctorId: DOCTOR_A,
    callerId: PATIENT_A,
    receiverId: DOCTOR_A,
    status: 'calling',
    createdByServer: true,
  };

  await assert.rejects(
    () =>
      ctx.endCall({
        auth: { uid: PATIENT_A, token: {} },
        data: { callId: 'call_non_server' },
      }),
    (err) => err.code === 'permission-denied',
  );
  assert.equal(ctx.store.chats[targetChatId].callSession, undefined);

  await assert.rejects(
    () =>
      ctx.endCall({
        auth: { uid: PATIENT_A, token: {} },
        data: { callId: 'call_bad_chat' },
      }),
    (err) => err.code === 'permission-denied',
  );

  await assert.rejects(
    () =>
      ctx.endCall({
        auth: { uid: PATIENT_A, token: {} },
        data: { callId: 'call_missing_404' },
      }),
    (err) => err.code === 'not-found',
  );
});

test('14. Lock sesi lama tidak menghapus lock sesi baru & kegagalan transaksi tidak meninggalkan dokumen parsial', async () => {
  const ctx = buildScenario();
  const staleCall = await ctx.createCallSession({
    auth: { uid: PATIENT_A, token: {} },
    data: { targetUserId: DOCTOR_A },
  });

  // Simulasikan sesi baru DOCTOR_B <-> PATIENT_A setelah stale timeout
  ctx.advanceClock(DEFAULT_RING_TTL_MS + 1000);
  const freshCall = await ctx.createCallSession({
    auth: { uid: DOCTOR_B, token: {} },
    data: { targetUserId: PATIENT_A },
  });

  assert.equal(ctx.store.video_calls[staleCall.callId].status, 'missed');
  assert.equal(ctx.store.call_locks[PATIENT_A].activeCallId, freshCall.callId);

  // Memanggil endCall lagi secara idempoten pada staleCall TIDAK boleh menghapus lock freshCall!
  const idempotentEnd = await ctx.endCall({
    auth: { uid: PATIENT_A, token: {} },
    data: { callId: staleCall.callId },
  });
  assert.equal(idempotentEnd.alreadyEnded, true);
  assert.equal(ctx.store.call_locks[PATIENT_A].activeCallId, freshCall.callId);
  assert.equal(ctx.store.call_locks[DOCTOR_B].activeCallId, freshCall.callId);

  // Uji kegagalan transaksi (chats peserta tidak cocok) -> tidak ada video_calls / lock tambahan yang tersisa
  const preCallCount = Object.keys(ctx.store.video_calls).length;
  const mismatchChatId = computeChatId(PATIENT_B, DOCTOR_A);
  ctx.store.chats[mismatchChatId] = {
    chatId: mismatchChatId,
    patientId: PATIENT_A, // Salah pemilik!
    doctorId: DOCTOR_A,
  };

  await assert.rejects(
    () =>
      ctx.createCallSession({
        auth: { uid: PATIENT_B, token: {} },
        data: { targetUserId: DOCTOR_A },
      }),
    (err) => err.code === 'permission-denied',
  );

  assert.equal(Object.keys(ctx.store.video_calls).length, preCallCount);
  assert.equal(ctx.store.call_locks[PATIENT_B], undefined);
  assert.equal(ctx.store.call_locks[DOCTOR_A], undefined);
});

test('15. Ring timeout (90 detik) & sesi connected kedaluwarsa (> 2 jam) membersihkan lock', async () => {
  const ctx = buildScenario();
  const first = await ctx.createCallSession({
    auth: { uid: PATIENT_A, token: {} },
    data: { targetUserId: DOCTOR_A },
  });

  ctx.advanceClock(DEFAULT_RING_TTL_MS + 500);
  await assert.rejects(
    () =>
      ctx.acceptCall({
        auth: { uid: DOCTOR_A, token: {} },
        data: { callId: first.callId },
      }),
    (err) => err.code === 'failed-precondition',
  );
  assert.equal(ctx.store.video_calls[first.callId].status, 'missed');
  assert.equal(ctx.store.call_locks[PATIENT_A], undefined);
  assert.equal(ctx.store.call_locks[DOCTOR_A], undefined);

  const second = await ctx.createCallSession({
    auth: { uid: PATIENT_A, token: {} },
    data: { targetUserId: DOCTOR_A },
  });
  ctx.advanceClock(5_000);
  await ctx.acceptCall({
    auth: { uid: DOCTOR_A, token: {} },
    data: { callId: second.callId },
  });

  ctx.advanceClock(DEFAULT_SESSION_TTL_MS + 1000);
  await assert.rejects(
    () =>
      ctx.generateAgoraToken({
        auth: { uid: DOCTOR_A, token: {} },
        data: { callId: second.callId },
      }),
    (err) => err.code === 'failed-precondition',
  );
  assert.equal(ctx.store.video_calls[second.callId].status, 'ended');
  assert.equal(ctx.store.call_locks[PATIENT_A], undefined);
  assert.equal(ctx.store.call_locks[DOCTOR_A], undefined);
});

test('16. Penolakan panggilan (rejected), cancel (cancelled), dan kompatibilitas chat lama', async () => {
  const ctx = buildScenario();
  const legacyChatId = computeChatId(PATIENT_A, DOCTOR_A);
  ctx.store.chats[legacyChatId] = {
    chatId: legacyChatId,
    patientId: PATIENT_A,
    doctorId: DOCTOR_A,
    lastMessage: 'Dok, saya sering berdebar malam hari',
    unreadCountDoctor: 3,
  };

  const rejectedCall = await ctx.createCallSession({
    auth: { uid: PATIENT_A, token: {} },
    data: { targetUserId: DOCTOR_A, chatId: legacyChatId },
  });
  assert.equal(ctx.store.chats[legacyChatId].patientId, PATIENT_A);
  assert.equal(
    ctx.store.chats[legacyChatId].lastMessage,
    'Dok, saya sering berdebar malam hari',
  );
  assert.equal(ctx.store.chats[legacyChatId].unreadCountDoctor, 3);

  const rejectRes = await ctx.endCall({
    auth: { uid: DOCTOR_A, token: {} },
    data: { callId: rejectedCall.callId, reason: 'rejected' },
  });
  assert.equal(rejectRes.status, 'rejected');
  assert.equal(ctx.store.call_locks[PATIENT_A], undefined);

  const cancelledCall = await ctx.createCallSession({
    auth: { uid: PATIENT_A, token: {} },
    data: { targetUserId: DOCTOR_A },
  });
  const cancelRes = await ctx.endCall({
    auth: { uid: PATIENT_A, token: {} },
    data: { callId: cancelledCall.callId, reason: 'rejected' },
  });
  assert.equal(cancelRes.status, 'cancelled');
  assert.equal(ctx.store.call_locks[PATIENT_A], undefined);
});
