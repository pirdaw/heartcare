const crypto = require('node:crypto');
const { FieldValue, Timestamp } = require('firebase-admin/firestore');
const { HttpsError } = require('firebase-functions/v2/https');

const {
  ACTIVE_CALL_STATUSES,
  CALL_ID_PATTERN,
  CHAT_ID_PATTERN,
  DEFAULT_RING_TTL_MS,
  DEFAULT_SESSION_TTL_MS,
  TERMINAL_CALL_STATUSES,
  classifyParticipantRecords,
  computeChatId,
  deriveChannelName,
  getAuthenticatedCallerUid,
  isFallbackOrInvalidParticipantId,
  toMillis,
  verifyAuthAccount,
  verifyAuthorizedPair,
} = require('./callValidation');

function defaultGenerateCallId(nowMs) {
  const rand = crypto.randomBytes(6).toString('hex');
  return `call_${Math.floor(nowMs)}_${rand}`;
}

function defaultServerTimestamp() {
  return FieldValue.serverTimestamp();
}

function defaultTimestampFromMillis(ms) {
  return Timestamp.fromMillis(ms);
}

/**
 * Mengevaluasi apakah dokumen call masih aktif atau sudah masuk kondisi terminal/kedaluwarsa.
 */
function evaluateCallLifecycleState(callData, currentNowMs, sessionTtlMs) {
  if (!callData || typeof callData !== 'object') {
    return { state: 'missing' };
  }

  const status = String(callData.status || '').trim().toLowerCase();
  if (TERMINAL_CALL_STATUSES.has(status)) {
    return { state: 'terminal', status };
  }

  if (status === 'calling') {
    const ringExpiresAtMs = toMillis(callData.ringExpiresAt);
    if (!Number.isFinite(ringExpiresAtMs) || currentNowMs >= ringExpiresAtMs) {
      return {
        state: 'ring_expired',
        terminalStatus: 'missed',
        reason: 'ring_timeout',
      };
    }
    return { state: 'active', status: 'calling', expiresAtMs: ringExpiresAtMs };
  }

  if (status === 'connected') {
    let sessionExpiresAtMs = toMillis(callData.sessionExpiresAt);
    if (!Number.isFinite(sessionExpiresAtMs)) {
      const acceptedAtMs = toMillis(callData.acceptedAt);
      if (Number.isFinite(acceptedAtMs)) {
        sessionExpiresAtMs = acceptedAtMs + sessionTtlMs;
      }
    }
    if (!Number.isFinite(sessionExpiresAtMs) || currentNowMs >= sessionExpiresAtMs) {
      return {
        state: 'session_expired',
        terminalStatus: 'ended',
        reason: 'session_expired',
      };
    }
    return { state: 'active', status: 'connected', expiresAtMs: sessionExpiresAtMs };
  }

  return { state: 'terminal', status: 'ended' };
}

function buildCallSessionMirror(fields) {
  return {
    callId: fields.callId,
    chatId: fields.chatId,
    patientId: fields.patientId,
    doctorId: fields.doctorId,
    callerId: fields.callerId,
    receiverId: fields.receiverId,
    callerRole: fields.callerRole,
    receiverRole: fields.receiverRole,
    callerName: fields.callerName,
    callerPhoto: fields.callerPhoto,
    doctorName: fields.doctorName,
    doctorPhoto: fields.doctorPhoto,
    doctorSpecialty: fields.doctorSpecialty,
    patientName: fields.patientName,
    patientPhoto: fields.patientPhoto,
    callerSessionId: fields.callerSessionId || null,
    status: fields.status,
    createdAt: fields.createdAt,
    updatedAt: fields.updatedAt,
    acceptedAt: fields.acceptedAt,
    endedAt: fields.endedAt,
    ringExpiresAt: fields.ringExpiresAt,
    sessionExpiresAt: fields.sessionExpiresAt,
    endedBy: fields.endedBy || null,
    endReason: fields.endReason || null,
    createdByServer: true,
  };
}

function releaseParticipantLocksInTx(tx, { callId, lockEntries }) {
  for (const entry of lockEntries) {
    if (!entry || !entry.snap || !entry.snap.exists) continue;
    const lockData = entry.snap.data() || {};
    if (lockData.activeCallId === callId) {
      tx.delete(entry.ref);
    } else if (
      !lockData.activeCallId &&
      TERMINAL_CALL_STATUSES.has(String(lockData.status || '').toLowerCase())
    ) {
      tx.delete(entry.ref);
    }
  }
}

function writeTerminalCallStateInTx(
  tx,
  {
    callId,
    callRef,
    callData,
    chatRef,
    chatSnap,
    lockEntries,
    nextStatus,
    endedBy,
    endReason,
    serverTs,
    skipChatUpdate = false,
  },
) {
  tx.set(
    callRef,
    {
      status: nextStatus,
      endedAt: serverTs,
      updatedAt: serverTs,
      endedBy: endedBy || null,
      endReason: endReason || nextStatus,
    },
    { merge: true },
  );

  if (!skipChatUpdate && chatSnap && chatSnap.exists) {
    const chatData = chatSnap.data() || {};
    const chatPatientId =
      typeof chatData.patientId === 'string' ? chatData.patientId.trim() : '';
    const chatDoctorId =
      typeof chatData.doctorId === 'string' ? chatData.doctorId.trim() : '';
    const currentSession =
      chatData.callSession && typeof chatData.callSession === 'object'
        ? chatData.callSession
        : {};
    if (
      chatPatientId === callData.patientId &&
      chatDoctorId === callData.doctorId &&
      (!currentSession.callId || currentSession.callId === callId)
    ) {
      tx.set(
        chatRef,
        {
          callSession: {
            ...currentSession,
            callId,
            chatId: callData.chatId || chatSnap.id,
            patientId: callData.patientId,
            doctorId: callData.doctorId,
            callerId: callData.callerId,
            receiverId: callData.receiverId,
            status: nextStatus,
            endedAt: serverTs,
            updatedAt: serverTs,
            endedBy: endedBy || null,
            endReason: endReason || nextStatus,
            createdByServer: true,
          },
          updatedAt: serverTs,
        },
        { merge: true },
      );
    }
  }

  releaseParticipantLocksInTx(tx, {
    callId,
    lockEntries,
  });
}

function resolveEndStatusForActor({
  currentStatus,
  callerUid,
  callData,
  requestedReason,
}) {
  const cleanReason =
    typeof requestedReason === 'string'
      ? requestedReason.trim().toLowerCase()
      : '';

  if (currentStatus === 'calling') {
    if (callerUid === callData.receiverId) {
      if (cleanReason === 'missed') {
        return { nextStatus: 'missed', endReason: 'ring_timeout' };
      }
      if (cleanReason === 'ended') {
        return { nextStatus: 'ended', endReason: 'receiver_ended' };
      }
      return { nextStatus: 'rejected', endReason: 'receiver_rejected' };
    }

    // Caller tidak dapat memalsukan status rejected atas nama receiver.
    if (cleanReason === 'ended') {
      return { nextStatus: 'ended', endReason: 'caller_cancelled' };
    }
    return { nextStatus: 'cancelled', endReason: 'caller_cancelled' };
  }

  if (currentStatus === 'connected') {
    return {
      nextStatus: 'ended',
      endReason:
        callerUid === callData.doctorId ? 'doctor_hangup' : 'patient_hangup',
    };
  }

  return { nextStatus: 'ended', endReason: cleanReason || 'ended' };
}

/**
 * Factory handler untuk `createCallSession`.
 */
function createCreateCallSessionHandler({
  db,
  auth,
  ringTtlMs = DEFAULT_RING_TTL_MS,
  sessionTtlMs = DEFAULT_SESSION_TTL_MS,
  nowMs = () => Date.now(),
  generateCallId = defaultGenerateCallId,
  serverTimestamp = defaultServerTimestamp,
  timestampFromMillis = defaultTimestampFromMillis,
  logger = console,
} = {}) {
  if (!db || !auth) {
    throw new Error('createCreateCallSessionHandler membutuhkan instance db dan auth.');
  }

  return async function createCallSessionHandler(request) {
    const callerUid = getAuthenticatedCallerUid(request);

    const rawData = request?.data;
    if (!rawData || typeof rawData !== 'object' || Array.isArray(rawData)) {
      throw new HttpsError('invalid-argument', 'Payload permintaan tidak valid.');
    }

    const targetUserId =
      typeof rawData.targetUserId === 'string' ? rawData.targetUserId.trim() : '';
    if (!targetUserId) {
      throw new HttpsError('invalid-argument', 'targetUserId wajib diisi.');
    }
    if (isFallbackOrInvalidParticipantId(targetUserId)) {
      throw new HttpsError(
        'permission-denied',
        'UID penerima tidak valid atau menggunakan ID fallback.',
      );
    }

    let requestedChatId = '';
    if (rawData.chatId !== undefined && rawData.chatId !== null) {
      if (typeof rawData.chatId !== 'string') {
        throw new HttpsError('invalid-argument', 'chatId harus berupa string.');
      }
      requestedChatId = rawData.chatId.trim();
      if (requestedChatId && !CHAT_ID_PATTERN.test(requestedChatId)) {
        throw new HttpsError('invalid-argument', 'Format chatId tidak valid.');
      }
    }

    const callerSessionId =
      typeof rawData.callerSessionId === 'string' &&
      rawData.callerSessionId.trim().length > 0
        ? rawData.callerSessionId.trim().slice(0, 128)
        : null;

    // 1. Verifikasi kedua akun secara otoritatif di luar transaksi.
    const { caller, receiver } = await verifyAuthorizedPair(
      db,
      auth,
      callerUid,
      targetUserId,
    );

    const patient = caller.role === 'patient' ? caller : receiver;
    const doctor = caller.role === 'doctor' ? caller : receiver;

    // 2. Hitung chatId kompatibel ChatService.computeChatId(),
    // namun pertahankan UID asli (case-sensitive) pada seluruh field dokumen.
    const expectedChatId = computeChatId(patient.uid, doctor.uid);
    if (requestedChatId && requestedChatId !== expectedChatId) {
      throw new HttpsError(
        'permission-denied',
        'chatId tidak sesuai dengan pasangan peserta panggilan resmi.',
      );
    }

    // 3. Tentukan requestNowMs, callId, channelName, dan ringExpiresAtMs di LUAR callback transaksi
    // agar retry transaksi bersifat deterministik/idempoten dan tidak mengganti ID sesi.
    const requestNowMs = nowMs();
    const callId = String(generateCallId(requestNowMs)).trim();
    const channelName = deriveChannelName(callId);
    const ringExpiresAtMs = requestNowMs + ringTtlMs;
    const ringExpiresAtTs = timestampFromMillis(ringExpiresAtMs);

    // 4. Jalankan Firestore Transaction murni (tanpa I/O eksternal & tanpa generator acak).
    const txResult = await db.runTransaction(async (tx) => {
      const patientLockRef = db.collection('call_locks').doc(patient.uid);
      const doctorLockRef = db.collection('call_locks').doc(doctor.uid);
      const chatRef = db.collection('chats').doc(expectedChatId);

      const [patientLockSnap, doctorLockSnap, chatSnap] = await Promise.all([
        tx.get(patientLockRef),
        tx.get(doctorLockRef),
        tx.get(chatRef),
      ]);

      if (chatSnap.exists) {
        const existingChat = chatSnap.data() || {};
        const storedPatientId =
          typeof existingChat.patientId === 'string'
            ? existingChat.patientId.trim()
            : '';
        const storedDoctorId =
          typeof existingChat.doctorId === 'string'
            ? existingChat.doctorId.trim()
            : '';
        if (storedPatientId !== patient.uid || storedDoctorId !== doctor.uid) {
          throw new HttpsError(
            'permission-denied',
            'Peserta pada ruang chat tidak cocok dengan pasangan panggilan.',
          );
        }
      }

      const candidateCallIds = new Set();
      for (const lockSnap of [patientLockSnap, doctorLockSnap]) {
        if (lockSnap.exists) {
          const activeId = String(lockSnap.data()?.activeCallId || '').trim();
          if (activeId) candidateCallIds.add(activeId);
        }
      }
      if (chatSnap.exists) {
        const chatCallSession = chatSnap.data()?.callSession;
        const chatCallId =
          chatCallSession && typeof chatCallSession.callId === 'string'
            ? chatCallSession.callId.trim()
            : '';
        if (chatCallId) candidateCallIds.add(chatCallId);
      }

      const oldCallRefs = [];
      const oldCallSnaps = [];
      for (const oldId of candidateCallIds) {
        oldCallRefs.push(db.collection('video_calls').doc(oldId));
      }
      if (oldCallRefs.length > 0) {
        const snaps = await Promise.all(oldCallRefs.map((ref) => tx.get(ref)));
        oldCallSnaps.push(...snaps);
      }

      const staleToClose = [];
      const extraChatIds = new Set();
      const extraLockUids = new Set();

      for (const oldSnap of oldCallSnaps) {
        if (!oldSnap.exists) continue;
        const oldData = oldSnap.data() || {};
        const evaluation = evaluateCallLifecycleState(
          oldData,
          requestNowMs,
          sessionTtlMs,
        );

        if (evaluation.state === 'active') {
          throw new HttpsError(
            'failed-precondition',
            'Salah satu peserta masih berada dalam panggilan aktif.',
          );
        }

        if (
          evaluation.state === 'ring_expired' ||
          evaluation.state === 'session_expired'
        ) {
          const oldChatId = String(oldData.chatId || '').trim();
          if (oldChatId && oldChatId !== expectedChatId) {
            extraChatIds.add(oldChatId);
          }
          if (
            typeof oldData.patientId === 'string' &&
            oldData.patientId !== patient.uid &&
            oldData.patientId !== doctor.uid
          ) {
            extraLockUids.add(oldData.patientId);
          }
          if (
            typeof oldData.doctorId === 'string' &&
            oldData.doctorId !== patient.uid &&
            oldData.doctorId !== doctor.uid
          ) {
            extraLockUids.add(oldData.doctorId);
          }

          staleToClose.push({
            callId: oldSnap.id,
            callRef: db.collection('video_calls').doc(oldSnap.id),
            callData: oldData,
            nextStatus: evaluation.terminalStatus,
            endReason: evaluation.reason,
          });
        }
      }

      const extraChatSnapMap = new Map();
      if (extraChatIds.size > 0) {
        const extraChatList = Array.from(extraChatIds);
        const extraSnaps = await Promise.all(
          extraChatList.map((id) => tx.get(db.collection('chats').doc(id))),
        );
        extraChatList.forEach((id, idx) => {
          extraChatSnapMap.set(id, {
            ref: db.collection('chats').doc(id),
            snap: extraSnaps[idx],
          });
        });
      }

      const extraLockSnapMap = new Map();
      if (extraLockUids.size > 0) {
        const extraLockList = Array.from(extraLockUids);
        const extraSnaps = await Promise.all(
          extraLockList.map((uid) => tx.get(db.collection('call_locks').doc(uid))),
        );
        extraLockList.forEach((uid, idx) => {
          extraLockSnapMap.set(uid, {
            ref: db.collection('call_locks').doc(uid),
            snap: extraSnaps[idx],
          });
        });
      }

      const serverTs = serverTimestamp();

      // Seluruh pembacaan selesai -> tutup sesi basi terlebih dahulu jika ada.
      for (const stale of staleToClose) {
        const staleChatId = String(stale.callData.chatId || '').trim();
        const extraChat = staleChatId ? extraChatSnapMap.get(staleChatId) : null;
        const staleLocks = [];
        for (const uid of [stale.callData.patientId, stale.callData.doctorId]) {
          if (uid === patient.uid) {
            staleLocks.push({ ref: patientLockRef, snap: patientLockSnap });
          } else if (uid === doctor.uid) {
            staleLocks.push({ ref: doctorLockRef, snap: doctorLockSnap });
          } else if (extraLockSnapMap.has(uid)) {
            staleLocks.push(extraLockSnapMap.get(uid));
          }
        }

        writeTerminalCallStateInTx(tx, {
          callId: stale.callId,
          callRef: stale.callRef,
          callData: stale.callData,
          chatRef: extraChat ? extraChat.ref : chatRef,
          chatSnap: extraChat ? extraChat.snap : chatSnap,
          lockEntries: staleLocks,
          nextStatus: stale.nextStatus,
          endedBy: null,
          endReason: stale.endReason,
          serverTs,
          skipChatUpdate: staleChatId === expectedChatId,
        });
      }

      const newCallRef = db.collection('video_calls').doc(callId);
      const callPayload = buildCallSessionMirror({
        callId,
        chatId: expectedChatId,
        patientId: patient.uid,
        doctorId: doctor.uid,
        callerId: caller.uid,
        receiverId: receiver.uid,
        callerRole: caller.role,
        receiverRole: receiver.role,
        callerName: caller.displayName,
        callerPhoto: caller.photo,
        doctorName: doctor.displayName,
        doctorPhoto: doctor.photo,
        doctorSpecialty: doctor.specialty,
        patientName: patient.displayName,
        patientPhoto: patient.photo,
        callerSessionId,
        status: 'calling',
        createdAt: serverTs,
        updatedAt: serverTs,
        acceptedAt: null,
        endedAt: null,
        ringExpiresAt: ringExpiresAtTs,
        sessionExpiresAt: null,
        endedBy: null,
        endReason: null,
      });
      callPayload.receiverName = receiver.displayName;

      tx.set(newCallRef, callPayload);

      const lockBase = {
        activeCallId: callId,
        chatId: expectedChatId,
        status: 'calling',
        ringExpiresAt: ringExpiresAtTs,
        sessionExpiresAt: null,
        updatedAt: serverTs,
      };
      tx.set(patientLockRef, {
        ...lockBase,
        uid: patient.uid,
        peerUid: doctor.uid,
      });
      tx.set(doctorLockRef, {
        ...lockBase,
        uid: doctor.uid,
        peerUid: patient.uid,
      });

      if (chatSnap.exists) {
        tx.set(
          chatRef,
          {
            callSession: callPayload,
            updatedAt: serverTs,
          },
          { merge: true },
        );
      } else {
        tx.set(
          chatRef,
          {
            chatId: expectedChatId,
            patientId: patient.uid,
            doctorId: doctor.uid,
            patientName: patient.displayName,
            patientPhoto: patient.photo,
            doctorName: doctor.displayName,
            doctorPhoto: doctor.photo,
            doctorSpecialty: doctor.specialty,
            lastMessage: '',
            lastMessageTime: serverTs,
            lastMessageLocalTime: requestNowMs,
            lastSenderRole: caller.role,
            lastSenderId: caller.uid,
            unreadCountDoctor: 0,
            unreadCountPatient: 0,
            createdAt: serverTs,
            updatedAt: serverTs,
            callSession: callPayload,
          },
          { merge: true },
        );
      }

      return {
        callId,
        channelName,
        chatId: expectedChatId,
        status: 'calling',
        patientId: patient.uid,
        doctorId: doctor.uid,
        callerId: caller.uid,
        receiverId: receiver.uid,
        callerRole: caller.role,
        receiverRole: receiver.role,
        ringExpiresAtMs,
      };
    });

    logger.info('[CallSession] Sesi panggilan dibuat server', {
      callId: txResult.callId,
      channelName: txResult.channelName,
      callerRole: txResult.callerRole,
      receiverRole: txResult.receiverRole,
      status: txResult.status,
    });

    return txResult;
  };
}

/**
 * Factory handler untuk `acceptCall`.
 */
function createAcceptCallHandler({
  db,
  auth,
  sessionTtlMs = DEFAULT_SESSION_TTL_MS,
  nowMs = () => Date.now(),
  serverTimestamp = defaultServerTimestamp,
  timestampFromMillis = defaultTimestampFromMillis,
  logger = console,
} = {}) {
  if (!db || !auth) {
    throw new Error('createAcceptCallHandler membutuhkan instance db dan auth.');
  }

  return async function acceptCallHandler(request) {
    const callerUid = getAuthenticatedCallerUid(request);

    const rawData = request?.data;
    if (!rawData || typeof rawData !== 'object' || Array.isArray(rawData)) {
      throw new HttpsError('invalid-argument', 'Payload permintaan tidak valid.');
    }

    const rawCallId = typeof rawData.callId === 'string' ? rawData.callId.trim() : '';
    const channelName = deriveChannelName(rawCallId);

    // Pembacaan awal semata-mata untuk mengidentifikasi counterparty guna memvalidasi Firebase Auth
    // DI LUAR callback transaksi (mencegah RPC jaringan eksternal berulang saat retry).
    // Batasan: perubahan flag `auth.disabled` setelah pemeriksaan awal ini tidak terdeteksi atomik
    // di dalam transaksi Firestore; pemeriksaan profil & status tetap dilakukan ulang di dalam transaksi.
    const preCallSnap = await db.collection('video_calls').doc(rawCallId).get();
    if (!preCallSnap.exists) {
      throw new HttpsError('not-found', 'Sesi panggilan tidak ditemukan.');
    }

    const preCallData = preCallSnap.data() || {};
    if (preCallData.createdByServer !== true) {
      throw new HttpsError(
        'permission-denied',
        'Sesi panggilan tidak berasal dari server resmi.',
      );
    }

    const prePatientId =
      typeof preCallData.patientId === 'string' ? preCallData.patientId.trim() : '';
    const preDoctorId =
      typeof preCallData.doctorId === 'string' ? preCallData.doctorId.trim() : '';
    const preReceiverId =
      typeof preCallData.receiverId === 'string' ? preCallData.receiverId.trim() : '';

    if (callerUid !== preReceiverId) {
      throw new HttpsError(
        'permission-denied',
        'Hanya penerima panggilan yang dapat menerima panggilan.',
      );
    }

    if (
      isFallbackOrInvalidParticipantId(prePatientId) ||
      isFallbackOrInvalidParticipantId(preDoctorId) ||
      prePatientId === preDoctorId
    ) {
      throw new HttpsError(
        'permission-denied',
        'Identitas peserta sesi panggilan tidak valid.',
      );
    }

    const preCounterpartyUid =
      callerUid === prePatientId ? preDoctorId : prePatientId;

    const [callerAuthRecord, counterpartyAuthRecord] = await Promise.all([
      verifyAuthAccount(auth, callerUid, { rejectAdmin: true }),
      verifyAuthAccount(auth, preCounterpartyUid, { rejectAdmin: true }),
    ]);

    const requestNowMs = nowMs();
    const sessionExpiresAtMs = requestNowMs + sessionTtlMs;
    const sessionExpiresAtTs = timestampFromMillis(sessionExpiresAtMs);

    // Transaksi Firestore murni: seluruh status, peserta, receiver, lock, dan TTL diverifikasi ulang atomik.
    const outcome = await db.runTransaction(async (tx) => {
      const callRef = db.collection('video_calls').doc(rawCallId);
      const callSnap = await tx.get(callRef);
      if (!callSnap.exists) {
        throw new HttpsError('not-found', 'Sesi panggilan tidak ditemukan.');
      }

      const callData = callSnap.data() || {};
      if (callData.createdByServer !== true) {
        throw new HttpsError(
          'permission-denied',
          'Sesi panggilan tidak berasal dari server resmi.',
        );
      }

      const patientId =
        typeof callData.patientId === 'string' ? callData.patientId.trim() : '';
      const doctorId =
        typeof callData.doctorId === 'string' ? callData.doctorId.trim() : '';
      const callerId =
        typeof callData.callerId === 'string' ? callData.callerId.trim() : '';
      const receiverId =
        typeof callData.receiverId === 'string' ? callData.receiverId.trim() : '';
      const chatId =
        typeof callData.chatId === 'string' ? callData.chatId.trim() : '';

      if (callerUid !== receiverId) {
        throw new HttpsError(
          'permission-denied',
          'Hanya penerima panggilan yang dapat menerima panggilan.',
        );
      }

      if (
        isFallbackOrInvalidParticipantId(patientId) ||
        isFallbackOrInvalidParticipantId(doctorId) ||
        patientId === doctorId ||
        patientId !== prePatientId ||
        doctorId !== preDoctorId ||
        chatId !== computeChatId(patientId, doctorId)
      ) {
        throw new HttpsError(
          'permission-denied',
          'Identitas atau ruang chat sesi panggilan tidak valid.',
        );
      }

      const chatRef = db.collection('chats').doc(chatId);
      const patientLockRef = db.collection('call_locks').doc(patientId);
      const doctorLockRef = db.collection('call_locks').doc(doctorId);
      const patientUserRef = db.collection('users').doc(patientId);
      const doctorUserRef = db.collection('users').doc(doctorId);
      const doctorProfileRef = db.collection('doctors').doc(doctorId);

      const [
        chatSnap,
        patientLockSnap,
        doctorLockSnap,
        patientUserSnap,
        doctorUserSnap,
        doctorProfileSnap,
      ] = await Promise.all([
        tx.get(chatRef),
        tx.get(patientLockRef),
        tx.get(doctorLockRef),
        tx.get(patientUserRef),
        tx.get(doctorUserRef),
        tx.get(doctorProfileRef),
      ]);

      if (!chatSnap.exists) {
        throw new HttpsError(
          'permission-denied',
          'Ruang konsultasi untuk sesi panggilan tidak ditemukan.',
        );
      }

      const chatData = chatSnap.data() || {};
      if (chatData.patientId !== patientId || chatData.doctorId !== doctorId) {
        throw new HttpsError(
          'permission-denied',
          'Peserta pada ruang chat tidak cocok dengan sesi panggilan.',
        );
      }

      const status = String(callData.status || '').trim().toLowerCase();
      if (TERMINAL_CALL_STATUSES.has(status)) {
        throw new HttpsError(
          'failed-precondition',
          'Sesi panggilan telah berakhir atau dibatalkan.',
        );
      }
      if (status !== 'calling') {
        throw new HttpsError(
          'failed-precondition',
          'Sesi panggilan sudah diterima sebelumnya.',
        );
      }

      const serverTs = serverTimestamp();
      const ringExpiresAtMs = toMillis(callData.ringExpiresAt);
      if (!Number.isFinite(ringExpiresAtMs) || requestNowMs >= ringExpiresAtMs) {
        writeTerminalCallStateInTx(tx, {
          callId: rawCallId,
          callRef,
          callData,
          chatRef,
          chatSnap,
          lockEntries: [
            { ref: patientLockRef, snap: patientLockSnap },
            { ref: doctorLockRef, snap: doctorLockSnap },
          ],
          nextStatus: 'missed',
          endedBy: null,
          endReason: 'ring_timeout',
          serverTs,
        });
        return {
          expiredCode: 'failed-precondition',
          expiredMessage: 'Waktu dering panggilan telah habis.',
        };
      }

      const patientAuthRecord =
        callerUid === patientId ? callerAuthRecord : counterpartyAuthRecord;
      const doctorAuthRecord =
        callerUid === doctorId ? callerAuthRecord : counterpartyAuthRecord;

      const verifiedPatient = classifyParticipantRecords({
        uid: patientId,
        userRecord: patientAuthRecord,
        userData: patientUserSnap.exists ? patientUserSnap.data() || {} : null,
        doctorData: null,
      });
      const verifiedDoctor = classifyParticipantRecords({
        uid: doctorId,
        userRecord: doctorAuthRecord,
        userData: doctorUserSnap.exists ? doctorUserSnap.data() || {} : null,
        doctorData: doctorProfileSnap.exists
          ? doctorProfileSnap.data() || {}
          : null,
      });

      if (verifiedPatient.role !== 'patient' || verifiedDoctor.role !== 'doctor') {
        throw new HttpsError(
          'permission-denied',
          'Peran peserta sesi panggilan tidak valid.',
        );
      }

      tx.set(
        callRef,
        {
          status: 'connected',
          acceptedAt: serverTs,
          updatedAt: serverTs,
          sessionExpiresAt: sessionExpiresAtTs,
        },
        { merge: true },
      );

      const currentSession =
        chatData.callSession && typeof chatData.callSession === 'object'
          ? chatData.callSession
          : {};
      tx.set(
        chatRef,
        {
          callSession: {
            ...currentSession,
            callId: rawCallId,
            chatId,
            patientId,
            doctorId,
            callerId,
            receiverId,
            status: 'connected',
            acceptedAt: serverTs,
            updatedAt: serverTs,
            sessionExpiresAt: sessionExpiresAtTs,
            createdByServer: true,
          },
          updatedAt: serverTs,
        },
        { merge: true },
      );

      for (const entry of [
        { ref: patientLockRef, snap: patientLockSnap, uid: patientId, peerUid: doctorId },
        { ref: doctorLockRef, snap: doctorLockSnap, uid: doctorId, peerUid: patientId },
      ]) {
        if (!entry.snap.exists || entry.snap.data()?.activeCallId === rawCallId) {
          tx.set(
            entry.ref,
            {
              uid: entry.uid,
              peerUid: entry.peerUid,
              activeCallId: rawCallId,
              chatId,
              status: 'connected',
              sessionExpiresAt: sessionExpiresAtTs,
              updatedAt: serverTs,
            },
            { merge: true },
          );
        }
      }

      return {
        callId: rawCallId,
        chatId,
        channelName,
        status: 'connected',
        patientId,
        doctorId,
        acceptedAtMs: requestNowMs,
        sessionExpiresAtMs,
      };
    });

    if (outcome.expiredCode) {
      throw new HttpsError(outcome.expiredCode, outcome.expiredMessage);
    }

    logger.info('[CallSession] Panggilan diterima', {
      callId: outcome.callId,
      channelName: outcome.channelName,
      status: outcome.status,
    });

    return outcome;
  };
}

/**
 * Factory handler untuk `endCall`.
 */
function createEndCallHandler({
  db,
  auth,
  sessionTtlMs = DEFAULT_SESSION_TTL_MS,
  nowMs = () => Date.now(),
  serverTimestamp = defaultServerTimestamp,
  logger = console,
} = {}) {
  if (!db || !auth) {
    throw new Error('createEndCallHandler membutuhkan instance db dan auth.');
  }

  return async function endCallHandler(request) {
    const callerUid = getAuthenticatedCallerUid(request);

    const rawData = request?.data;
    if (!rawData || typeof rawData !== 'object' || Array.isArray(rawData)) {
      throw new HttpsError('invalid-argument', 'Payload permintaan tidak valid.');
    }

    const rawCallId = typeof rawData.callId === 'string' ? rawData.callId.trim() : '';
    const channelName = deriveChannelName(rawCallId);
    const requestedReason = rawData.reason;

    await verifyAuthAccount(auth, callerUid, { rejectAdmin: true });
    const requestNowMs = nowMs();

    const txResult = await db.runTransaction(async (tx) => {
      const callRef = db.collection('video_calls').doc(rawCallId);
      const callSnap = await tx.get(callRef);
      if (!callSnap.exists) {
        throw new HttpsError('not-found', 'Sesi panggilan tidak ditemukan.');
      }

      const callData = callSnap.data() || {};
      if (callData.createdByServer !== true) {
        throw new HttpsError(
          'permission-denied',
          'Sesi panggilan tidak berasal dari server resmi.',
        );
      }

      const patientId =
        typeof callData.patientId === 'string' ? callData.patientId.trim() : '';
      const doctorId =
        typeof callData.doctorId === 'string' ? callData.doctorId.trim() : '';
      const chatId =
        typeof callData.chatId === 'string' ? callData.chatId.trim() : '';

      if (
        isFallbackOrInvalidParticipantId(patientId) ||
        isFallbackOrInvalidParticipantId(doctorId) ||
        patientId === doctorId ||
        !chatId ||
        chatId !== computeChatId(patientId, doctorId)
      ) {
        throw new HttpsError(
          'permission-denied',
          'Identitas peserta atau chatId sesi panggilan tidak valid.',
        );
      }

      if (callerUid !== patientId && callerUid !== doctorId) {
        throw new HttpsError(
          'permission-denied',
          'Hanya peserta panggilan yang dapat mengakhiri sesi ini.',
        );
      }

      const chatRef = db.collection('chats').doc(chatId);
      const patientLockRef = db.collection('call_locks').doc(patientId);
      const doctorLockRef = db.collection('call_locks').doc(doctorId);

      const [chatSnap, patientLockSnap, doctorLockSnap] = await Promise.all([
        tx.get(chatRef),
        tx.get(patientLockRef),
        tx.get(doctorLockRef),
      ]);

      const currentStatus = String(callData.status || '').trim().toLowerCase();
      const serverTs = serverTimestamp();
      const lockEntries = [
        { ref: patientLockRef, snap: patientLockSnap },
        { ref: doctorLockRef, snap: doctorLockSnap },
      ];

      if (TERMINAL_CALL_STATUSES.has(currentStatus)) {
        releaseParticipantLocksInTx(tx, {
          callId: rawCallId,
          lockEntries,
        });
        return {
          callId: rawCallId,
          chatId,
          channelName,
          status: currentStatus,
          endedBy: callData.endedBy || callerUid,
          alreadyEnded: true,
        };
      }

      if (!ACTIVE_CALL_STATUSES.has(currentStatus)) {
        throw new HttpsError(
          'failed-precondition',
          'Status sesi panggilan tidak valid untuk diakhiri.',
        );
      }

      const evaluation = evaluateCallLifecycleState(
        callData,
        requestNowMs,
        sessionTtlMs,
      );

      let nextStatus;
      let endReason;
      const endedBy = callerUid;

      if (evaluation.state === 'ring_expired') {
        nextStatus = 'missed';
        endReason = 'ring_timeout';
      } else if (evaluation.state === 'session_expired') {
        nextStatus = 'ended';
        endReason = 'session_expired';
      } else {
        ({ nextStatus, endReason } = resolveEndStatusForActor({
          currentStatus,
          callerUid,
          callData,
          requestedReason,
        }));
      }

      writeTerminalCallStateInTx(tx, {
        callId: rawCallId,
        callRef,
        callData,
        chatRef,
        chatSnap,
        lockEntries,
        nextStatus,
        endedBy,
        endReason,
        serverTs,
      });

      return {
        callId: rawCallId,
        chatId,
        channelName,
        status: nextStatus,
        endedBy,
        endReason,
        alreadyEnded: false,
      };
    });

    logger.info('[CallSession] Sesi panggilan diakhiri', {
      callId: txResult.callId,
      channelName: txResult.channelName,
      status: txResult.status,
      alreadyEnded: txResult.alreadyEnded,
    });

    return txResult;
  };
}

module.exports = {
  ACTIVE_CALL_STATUSES,
  buildCallSessionMirror,
  createAcceptCallHandler,
  createCreateCallSessionHandler,
  createEndCallHandler,
  defaultServerTimestamp,
  evaluateCallLifecycleState,
  writeTerminalCallStateInTx,
};
