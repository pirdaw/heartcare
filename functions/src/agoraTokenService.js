const { FieldValue } = require('firebase-admin/firestore');
const { RtcRole, RtcTokenBuilder } = require('agora-token');
const { HttpsError } = require('firebase-functions/v2/https');

const {
  ACTIVE_CALL_STATUSES,
  DEFAULT_AGORA_APP_ID,
  DEFAULT_RING_TTL_MS,
  DEFAULT_SESSION_TTL_MS,
  DEFAULT_TOKEN_TTL_SECONDS,
  TERMINAL_CALL_STATUSES,
  classifyParticipantRecords,
  computeChatId,
  deriveAgoraUid,
  deriveChannelName,
  getAuthenticatedCallerUid,
  isFallbackOrInvalidParticipantId,
  verifyAuthAccount,
} = require('./callValidation');
const {
  defaultServerTimestamp,
  evaluateCallLifecycleState,
  writeTerminalCallStateInTx,
} = require('./callSessionService');

const DEFAULT_MIN_CALLING_TOKEN_SECONDS = 5;

/**
 * Factory handler untuk `generateAgoraToken` (Stage 1B-1.2A.2):
 * - Membaca `video_calls` dan `chats` secara konsisten dalam satu transaksi.
 * - Saat status `calling`, hanya `callerId` yang boleh meminta token dengan TTL <= sisa `ringExpiresAt`.
 * - Saat status `connected`, kedua peserta boleh meminta/memperpanjang token dengan TTL <= sisa `sessionExpiresAt`.
 * - Catatan keamanan Agora: token RTC yang sudah terbit tidak dapat dicabut secara instan dari backend
 *   tanpa mekanisme kick eksternal, sehingga masa berlaku (TTL) dibatasi sesingkat mungkin.
 */
function createGenerateAgoraTokenHandler({
  db,
  auth,
  getAppId = () => DEFAULT_AGORA_APP_ID,
  getAppCertificate = () => '',
  buildTokenWithUid = RtcTokenBuilder.buildTokenWithUid.bind(RtcTokenBuilder),
  tokenTtlSeconds = DEFAULT_TOKEN_TTL_SECONDS,
  sessionTtlMs = DEFAULT_SESSION_TTL_MS,
  minCallingTokenSeconds = DEFAULT_MIN_CALLING_TOKEN_SECONDS,
  nowMs = () => Date.now(),
  serverTimestamp = defaultServerTimestamp || (() => FieldValue.serverTimestamp()),
  logger = console,
} = {}) {
  if (!db || !auth) {
    throw new Error('createGenerateAgoraTokenHandler membutuhkan instance db dan auth.');
  }

  return async function generateAgoraTokenHandler(request) {
    // 1. Identitas pemanggil selalu dari request.auth.uid (tolak unauthenticated & Admin)
    const callerUid = getAuthenticatedCallerUid(request);

    // 2. Validasi input klien (hanya membaca callId; abaikan role/uid/channel/ttl/patientId/doctorId dari klien)
    const rawData = request?.data;
    if (!rawData || typeof rawData !== 'object' || Array.isArray(rawData)) {
      throw new HttpsError('invalid-argument', 'Payload permintaan tidak valid.');
    }

    const rawCallId = typeof rawData.callId === 'string' ? rawData.callId.trim() : '';
    const channelName = deriveChannelName(rawCallId);

    // 3. Validasi konfigurasi App ID & Secret Manager App Certificate di runtime
    const appId = String(getAppId() || '').trim();
    const appCertificate = String(getAppCertificate() || '').trim();
    if (!appId || !appCertificate) {
      logger.error('[AgoraToken] Konfigurasi App ID atau secret belum tersedia');
      throw new HttpsError(
        'failed-precondition',
        'Layanan token panggilan belum terkonfigurasi.',
      );
    }

    // 4. Pembacaan awal untuk mengetahui counterparty guna memverifikasi Firebase Auth
    // DI LUAR callback transaksi (menghindari RPC eksternal berulang saat retry).
    // Seluruh validasi status, chat, profil, dan TTL tetap diverifikasi atomik di dalam transaksi.
    const preCallSnap = await db.collection('video_calls').doc(rawCallId).get();
    if (!preCallSnap.exists) {
      throw new HttpsError('not-found', 'Sesi panggilan tidak ditemukan.');
    }

    const preCallData = preCallSnap.data() || {};
    if (preCallData.createdByServer !== true) {
      throw new HttpsError(
        'permission-denied',
        'Sesi panggilan tidak dibuat oleh server resmi.',
      );
    }

    const prePatientId =
      typeof preCallData.patientId === 'string' ? preCallData.patientId.trim() : '';
    const preDoctorId =
      typeof preCallData.doctorId === 'string' ? preCallData.doctorId.trim() : '';

    if (
      isFallbackOrInvalidParticipantId(prePatientId) ||
      isFallbackOrInvalidParticipantId(preDoctorId) ||
      prePatientId === preDoctorId
    ) {
      throw new HttpsError(
        'permission-denied',
        'Identitas peserta panggilan tidak valid.',
      );
    }

    if (callerUid !== prePatientId && callerUid !== preDoctorId) {
      throw new HttpsError(
        'permission-denied',
        'Anda bukan peserta sah pada sesi panggilan ini.',
      );
    }

    const preCounterpartyUid =
      callerUid === prePatientId ? preDoctorId : prePatientId;

    const [callerAuthRecord, counterpartyAuthRecord] = await Promise.all([
      verifyAuthAccount(auth, callerUid, { rejectAdmin: true }),
      verifyAuthAccount(auth, preCounterpartyUid, { rejectAdmin: true }),
    ]);

    const requestNowMs = nowMs();

    // 5. Baca dan validasi video_calls + chats + profil peserta + lock secara konsisten dalam satu transaksi.
    const txOutcome = await db.runTransaction(async (tx) => {
      const callRef = db.collection('video_calls').doc(rawCallId);
      const callSnap = await tx.get(callRef);
      if (!callSnap.exists) {
        throw new HttpsError('not-found', 'Sesi panggilan tidak ditemukan.');
      }

      const callData = callSnap.data() || {};
      if (callData.createdByServer !== true) {
        throw new HttpsError(
          'permission-denied',
          'Sesi panggilan tidak dibuat oleh server resmi.',
        );
      }

      const patientId =
        typeof callData.patientId === 'string' ? callData.patientId.trim() : '';
      const doctorId =
        typeof callData.doctorId === 'string' ? callData.doctorId.trim() : '';
      const callerId =
        typeof callData.callerId === 'string' ? callData.callerId.trim() : '';
      const chatId =
        typeof callData.chatId === 'string' ? callData.chatId.trim() : '';

      if (
        isFallbackOrInvalidParticipantId(patientId) ||
        isFallbackOrInvalidParticipantId(doctorId) ||
        patientId === doctorId ||
        patientId !== prePatientId ||
        doctorId !== preDoctorId
      ) {
        throw new HttpsError(
          'permission-denied',
          'Identitas peserta panggilan tidak valid.',
        );
      }

      if (callerUid !== patientId && callerUid !== doctorId) {
        throw new HttpsError(
          'permission-denied',
          'Anda bukan peserta sah pada sesi panggilan ini.',
        );
      }

      if (!chatId || chatId !== computeChatId(patientId, doctorId)) {
        throw new HttpsError(
          'permission-denied',
          'Referensi ruang konsultasi pada sesi panggilan tidak valid.',
        );
      }

      const chatRef = db.collection('chats').doc(chatId);
      const patientUserRef = db.collection('users').doc(patientId);
      const doctorUserRef = db.collection('users').doc(doctorId);
      const doctorProfileRef = db.collection('doctors').doc(doctorId);
      const patientLockRef = db.collection('call_locks').doc(patientId);
      const doctorLockRef = db.collection('call_locks').doc(doctorId);

      const [
        chatSnap,
        patientUserSnap,
        doctorUserSnap,
        doctorProfileSnap,
        patientLockSnap,
        doctorLockSnap,
      ] = await Promise.all([
        tx.get(chatRef),
        tx.get(patientUserRef),
        tx.get(doctorUserRef),
        tx.get(doctorProfileRef),
        tx.get(patientLockRef),
        tx.get(doctorLockRef),
      ]);

      const status = String(callData.status || '').trim().toLowerCase();
      if (TERMINAL_CALL_STATUSES.has(status) || !ACTIVE_CALL_STATUSES.has(status)) {
        throw new HttpsError(
          'failed-precondition',
          'Sesi panggilan sudah berakhir atau ditolak.',
        );
      }

      const evaluation = evaluateCallLifecycleState(
        callData,
        requestNowMs,
        sessionTtlMs,
      );

      const serverTs = serverTimestamp();
      if (
        evaluation.state === 'ring_expired' ||
        evaluation.state === 'session_expired'
      ) {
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
          nextStatus: evaluation.terminalStatus,
          endedBy: null,
          endReason: evaluation.reason,
          serverTs,
        });

        return {
          expiredMessage:
            evaluation.state === 'ring_expired'
              ? 'Waktu dering panggilan telah habis.'
              : 'Sesi panggilan telah melewati batas durasi maksimal.',
        };
      }

      if (evaluation.state !== 'active') {
        throw new HttpsError(
          'failed-precondition',
          'Sesi panggilan tidak dalam kondisi aktif.',
        );
      }

      // Saat status 'calling', HANYA callerId yang diizinkan memperoleh token (receiver wajib acceptCall dulu).
      if (status === 'calling' && callerUid !== callerId) {
        throw new HttpsError(
          'permission-denied',
          'Penerima panggilan hanya dapat memperoleh token setelah acceptCall berhasil.',
        );
      }

      // Verifikasi konsistensi chats/{chatId} dan chats.callSession dari snapshot yang sama.
      if (!chatSnap.exists) {
        throw new HttpsError(
          'failed-precondition',
          'Ruang konsultasi terkait sesi panggilan tidak ditemukan.',
        );
      }

      const chatData = chatSnap.data() || {};
      const chatPatientId =
        typeof chatData.patientId === 'string' ? chatData.patientId.trim() : '';
      const chatDoctorId =
        typeof chatData.doctorId === 'string' ? chatData.doctorId.trim() : '';
      if (chatPatientId !== patientId || chatDoctorId !== doctorId) {
        throw new HttpsError(
          'permission-denied',
          'Relasi peserta pada ruang konsultasi tidak cocok.',
        );
      }

      const linkedCallSession = chatData.callSession;
      const linkedCallId =
        linkedCallSession && typeof linkedCallSession.callId === 'string'
          ? linkedCallSession.callId.trim()
          : '';
      const linkedCallStatus =
        linkedCallSession && typeof linkedCallSession.status === 'string'
          ? linkedCallSession.status.trim().toLowerCase()
          : '';

      if (
        linkedCallSession?.createdByServer !== true ||
        linkedCallId !== rawCallId ||
        TERMINAL_CALL_STATUSES.has(linkedCallStatus) ||
        linkedCallStatus !== status
      ) {
        throw new HttpsError(
          'failed-precondition',
          'Status sesi panggilan pada ruang konsultasi tidak aktif atau tidak sesuai.',
        );
      }

      // Klasifikasi ulang peran resmi kedua peserta dari snapshot transaksi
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
          'Pasangan peserta tidak memenuhi syarat pasien-dokter aktif.',
        );
      }

      // Hitung TTL efektif:
      // - calling: tidak boleh melebihi sisa ringExpiresAt (dan ditolak jika sisa terlalu singkat).
      // - connected: tidak boleh melebihi sisa sessionExpiresAt.
      const remainingSeconds = Math.floor(
        (evaluation.expiresAtMs - requestNowMs) / 1000,
      );

      if (status === 'calling' && remainingSeconds < minCallingTokenSeconds) {
        throw new HttpsError(
          'failed-precondition',
          'Sisa waktu dering panggilan terlalu singkat untuk menerbitkan token.',
        );
      }

      if (status === 'connected' && remainingSeconds < 1) {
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
          nextStatus: 'ended',
          endedBy: null,
          endReason: 'session_expired',
          serverTs,
        });
        return {
          expiredMessage: 'Sesi panggilan telah melewati batas durasi maksimal.',
        };
      }

      const effectiveTtlSeconds = Math.min(tokenTtlSeconds, remainingSeconds);
      const participantRole = callerUid === patientId ? 'patient' : 'doctor';
      const agoraUid = deriveAgoraUid(callerUid, rawCallId, participantRole);

      return {
        status,
        participantRole,
        agoraUid,
        effectiveTtlSeconds,
      };
    });

    if (txOutcome.expiredMessage) {
      throw new HttpsError('failed-precondition', txOutcome.expiredMessage);
    }

    const token = buildTokenWithUid(
      appId,
      appCertificate,
      channelName,
      txOutcome.agoraUid,
      RtcRole.PUBLISHER,
      txOutcome.effectiveTtlSeconds,
      txOutcome.effectiveTtlSeconds,
    );

    if (typeof token !== 'string' || token.trim().length === 0) {
      throw new HttpsError('internal', 'Gagal menghasilkan token panggilan.');
    }

    const expiresAt =
      Math.floor(requestNowMs / 1000) + txOutcome.effectiveTtlSeconds;

    // Catat hanya metadata diagnostik aman (DILARANG mencatat token, secret, atau PII)
    logger.info('[AgoraToken] Token panggilan diterbitkan', {
      callId: rawCallId,
      channelName,
      participantRole: txOutcome.participantRole,
      agoraUid: txOutcome.agoraUid,
      sessionStatus: txOutcome.status,
      expiresAt,
      ttlSeconds: txOutcome.effectiveTtlSeconds,
    });

    return {
      token,
      appId,
      channelName,
      uid: txOutcome.agoraUid,
      role: txOutcome.participantRole,
      sessionStatus: txOutcome.status,
      expiresAt,
      ttlSeconds: txOutcome.effectiveTtlSeconds,
    };
  };
}

module.exports = {
  DEFAULT_AGORA_APP_ID,
  DEFAULT_MIN_CALLING_TOKEN_SECONDS,
  DEFAULT_RING_TTL_MS,
  DEFAULT_SESSION_TTL_MS,
  DEFAULT_TOKEN_TTL_SECONDS,
  createGenerateAgoraTokenHandler,
  deriveAgoraUid,
  deriveChannelName,
  isFallbackOrInvalidParticipantId,
};
