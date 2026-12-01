const crypto = require('node:crypto');
const { HttpsError } = require('firebase-functions/v2/https');

const DEFAULT_AGORA_APP_ID = 'c491ba3311ed431a845b4970e17d51a3';
const DEFAULT_TOKEN_TTL_SECONDS = 1800; // 30 menit
const DEFAULT_RING_TTL_MS = 90 * 1000; // 90 detik
const DEFAULT_SESSION_TTL_MS = 2 * 60 * 60 * 1000; // 2 jam

const CALL_ID_PATTERN = /^[a-zA-Z0-9_-]{3,64}$/;
const CHAT_ID_PATTERN = /^[a-zA-Z0-9_-]{5,300}$/;

const ACTIVE_CALL_STATUSES = new Set(['calling', 'connected']);
const TERMINAL_CALL_STATUSES = new Set([
  'ended',
  'rejected',
  'missed',
  'cancelled',
]);

const FALLBACK_ID_VALUES = new Set([
  'doctor_default',
  'guest_user',
  'patient_user',
  'anon',
  'anonymous',
  'unknown',
  'null',
  'undefined',
]);

/**
 * Menolak ID kosong, mengandung spasi/slash, atau pola placeholder/fallback client-side.
 */
function isFallbackOrInvalidParticipantId(rawId) {
  if (typeof rawId !== 'string') return true;
  const trimmed = rawId.trim();
  if (trimmed.length < 4 || trimmed.length > 128) return true;
  if (/[\s/]/.test(trimmed)) return true;

  const lower = trimmed.toLowerCase();
  if (FALLBACK_ID_VALUES.has(lower)) return true;
  if (
    lower.startsWith('patient_') ||
    lower.startsWith('dummy_') ||
    lower.startsWith('dr_valent_') ||
    lower.startsWith('mock_') ||
    lower.startsWith('doc_mock_')
  ) {
    return true;
  }

  return false;
}

/**
 * Normalisasi segmen chatId agar identik dengan `ChatService._cleanId` di Flutter.
 * Catatan: hanya digunakan untuk membentuk document ID `chats/{chatId}`,
 * BUKAN untuk mengubah huruf besar/kecil Firebase Auth UID yang tersimpan di field.
 */
function cleanChatIdSegment(input) {
  return String(input || '')
    .replace(/[^a-zA-Z0-9]/g, '_')
    .toLowerCase();
}

/**
 * Format chatId deterministik kompatibel dengan `ChatService.computeChatId()`.
 */
function computeChatId(patientId, doctorId) {
  return `chat_${cleanChatIdSegment(patientId)}_${cleanChatIdSegment(doctorId)}`;
}

/**
 * Menurunkan nama channel Agora secara deterministik dari callId yang sudah tervalidasi.
 * Diselaraskan dengan AgoraConfig.formatChannelName pada klien Flutter.
 */
function deriveChannelName(callId) {
  if (typeof callId !== 'string') {
    throw new HttpsError('invalid-argument', 'callId tidak valid.');
  }
  const trimmed = callId.trim();
  if (!CALL_ID_PATTERN.test(trimmed)) {
    throw new HttpsError(
      'invalid-argument',
      'Format callId tidak memenuhi syarat channel Agora.',
    );
  }
  return trimmed.replace(/[^a-zA-Z0-9_-]/g, '_').slice(0, 64);
}

/**
 * Menghasilkan UID Agora 31-bit positif yang deterministik dan terjamin berbeda
 * antara peserta pasien dan dokter dalam satu sesi panggilan.
 * - Pasien: rentang 1 .. 1,073,741,823
 * - Dokter: rentang 1,073,741,825 .. 2,147,483,647
 */
function deriveAgoraUid(firebaseUid, callId, roleInCall) {
  if (roleInCall !== 'patient' && roleInCall !== 'doctor') {
    throw new HttpsError('permission-denied', 'Peran peserta panggilan tidak valid.');
  }
  if (typeof firebaseUid !== 'string' || firebaseUid.trim().length === 0) {
    throw new HttpsError('unauthenticated', 'UID autentikasi tidak valid.');
  }

  const digest = crypto
    .createHash('sha256')
    .update(`heartcare:agora:v1:${callId}:${firebaseUid}:${roleInCall}`)
    .digest();

  const masked = digest.readUInt32BE(0) & 0x3fffffff;
  const baseUid = (masked % 0x3ffffffe) + 1;

  return roleInCall === 'doctor' ? baseUid + 0x40000000 : baseUid;
}

function isRecordDeactivated(data) {
  if (!data || typeof data !== 'object') return false;
  if (data.deleted === true || data.isDeleted === true) return true;

  const val = data.isActive !== undefined ? data.isActive : data.active;
  if (typeof val === 'boolean' && !val) return true;
  if (typeof val === 'string' && val.trim().toLowerCase() === 'false') {
    return true;
  }

  const statusVal = String(data.status || '').trim().toLowerCase();
  return (
    statusVal === 'disabled' ||
    statusVal === 'inactive' ||
    statusVal === 'suspended' ||
    statusVal === 'deleted' ||
    statusVal === 'banned'
  );
}

function toMillis(value) {
  if (typeof value === 'number') {
    return Number.isFinite(value) ? value : Number.NaN;
  }
  if (value instanceof Date) {
    return value.getTime();
  }
  if (value && typeof value.toMillis === 'function') {
    return value.toMillis();
  }
  if (value && typeof value.seconds === 'number') {
    return value.seconds * 1000 + Math.floor((value.nanoseconds || 0) / 1e6);
  }
  if (value && typeof value._seconds === 'number') {
    return value._seconds * 1000 + Math.floor((value._nanoseconds || 0) / 1e6);
  }
  return Number.NaN;
}

function getAuthenticatedCallerUid(request) {
  const authContext = request?.auth;
  const callerUid =
    typeof authContext?.uid === 'string' ? authContext.uid.trim() : '';

  if (!callerUid) {
    throw new HttpsError(
      'unauthenticated',
      'Autentikasi Firebase wajib sebelum mengakses layanan panggilan.',
    );
  }

  if (
    authContext?.token?.admin === true ||
    String(authContext?.token?.role || '').trim().toLowerCase() === 'admin'
  ) {
    throw new HttpsError(
      'permission-denied',
      'Administrator tidak memiliki akses ke panggilan video pasien-dokter.',
    );
  }

  if (isFallbackOrInvalidParticipantId(callerUid)) {
    throw new HttpsError(
      'permission-denied',
      'Identitas pengguna autentikasi tidak valid.',
    );
  }

  return callerUid;
}

async function verifyAuthAccount(auth, uid, { rejectAdmin = true } = {}) {
  if (isFallbackOrInvalidParticipantId(uid)) {
    throw new HttpsError(
      'permission-denied',
      'UID peserta tidak valid atau merupakan ID fallback.',
    );
  }

  let userRecord;
  try {
    userRecord = await auth.getUser(uid);
  } catch {
    throw new HttpsError(
      'permission-denied',
      'Identitas pengguna tidak terverifikasi di Firebase Authentication.',
    );
  }

  if (!userRecord || userRecord.disabled) {
    throw new HttpsError('permission-denied', 'Akun pengguna dinonaktifkan.');
  }

  const claimRole = String(userRecord.customClaims?.role || '')
    .trim()
    .toLowerCase();
  if (
    rejectAdmin &&
    (userRecord.customClaims?.admin === true || claimRole === 'admin')
  ) {
    throw new HttpsError(
      'permission-denied',
      'Akun Administrator tidak diizinkan mengakses sesi panggilan medis.',
    );
  }

  return userRecord;
}

function classifyParticipantRecords({ uid, userRecord, userData, doctorData }) {
  if (isRecordDeactivated(userData) || isRecordDeactivated(doctorData)) {
    throw new HttpsError(
      'permission-denied',
      'Akun peserta dinonaktifkan dan tidak dapat mengikuti sesi panggilan.',
    );
  }

  const userRole = String(userData?.role || '').trim().toLowerCase();
  const docRole = String(doctorData?.role || '').trim().toLowerCase();

  if (
    userRole === 'admin' ||
    docRole === 'admin' ||
    userRecord?.customClaims?.admin === true
  ) {
    throw new HttpsError(
      'permission-denied',
      'Akun Administrator tidak diizinkan mengakses sesi panggilan medis.',
    );
  }

  const userClaimsDoctor = userRole === 'doctor' || userRole === 'dokter';
  const docClaimsDoctor = docRole === 'doctor' || docRole === 'dokter';
  const userClaimsPatient = userRole === 'patient' || userRole === 'pasien';

  // Tolak profil yang bertentangan antara koleksi users dan doctors.
  if (userClaimsPatient && doctorData) {
    throw new HttpsError(
      'permission-denied',
      'Profil akun pasien dan dokter bertentangan.',
    );
  }

  if (userClaimsDoctor && doctorData && docRole && !docClaimsDoctor) {
    throw new HttpsError(
      'permission-denied',
      'Role pada profil dokter tidak valid.',
    );
  }

  // Validasi dokter HANYA berdasarkan role resmi di users/{uid} atau doctors/{uid},
  // tanpa heuristik nama, gelar, SIP, atau spesialis.
  if (userClaimsDoctor || docClaimsDoctor) {
    if (userData && userRole && !userClaimsDoctor) {
      throw new HttpsError(
        'permission-denied',
        'Role akun dokter di koleksi users tidak konsisten.',
      );
    }

    const displayName = pickNonEmptyString(
      doctorData?.nama,
      doctorData?.name,
      userData?.nama,
      userData?.name,
      userRecord?.displayName,
      'dr. Dokter HeartCare',
    );
    const photo = pickNonEmptyString(doctorData?.foto, userData?.foto, '');
    const specialty = pickNonEmptyString(
      doctorData?.spesialis,
      userData?.spesialis,
      'Spesialis Jantung & Pembuluh Darah',
    );

    return {
      uid,
      role: 'doctor',
      userRecord,
      userData,
      doctorData,
      displayName,
      photo,
      specialty,
    };
  }

  // Pasien wajib memiliki dokumen profil users/{uid} yang sah dan tidak memiliki dokumen doctors/{uid}.
  if (!userData || doctorData) {
    throw new HttpsError(
      'permission-denied',
      'Profil akun pasien tidak ditemukan atau belum valid.',
    );
  }

  const hasValidPatientRole =
    userClaimsPatient ||
    (userRole === '' && hasBasicUserIdentity(userData, userRecord));
  if (!hasValidPatientRole) {
    throw new HttpsError(
      'permission-denied',
      'Role atau kelengkapan profil pasien tidak valid untuk panggilan medis.',
    );
  }

  const displayName = pickNonEmptyString(
    userData?.nama,
    userData?.name,
    userRecord?.displayName,
    'Pasien HeartCare',
  );
  const photo = pickNonEmptyString(
    userData?.fotoProfil,
    userData?.foto,
    '',
  );

  return {
    uid,
    role: 'patient',
    userRecord,
    userData,
    doctorData: null,
    displayName,
    photo,
    specialty: '',
  };
}

function hasBasicUserIdentity(userData, userRecord) {
  const candidates = [
    userData?.nama,
    userData?.name,
    userData?.email,
    userRecord?.email,
    userRecord?.displayName,
  ];
  return candidates.some((val) => typeof val === 'string' && val.trim().length > 0);
}

function pickNonEmptyString(...values) {
  for (const val of values) {
    if (typeof val === 'string' && val.trim().length > 0) {
      return val.trim();
    }
  }
  return '';
}

async function resolveVerifiedParticipant(db, auth, uid) {
  const userRecord = await verifyAuthAccount(auth, uid, { rejectAdmin: true });
  const [userSnap, doctorSnap] = await Promise.all([
    db.collection('users').doc(uid).get(),
    db.collection('doctors').doc(uid).get(),
  ]);

  const userData = userSnap.exists ? userSnap.data() || {} : null;
  const doctorData = doctorSnap.exists ? doctorSnap.data() || {} : null;

  return classifyParticipantRecords({
    uid,
    userRecord,
    userData,
    doctorData,
  });
}

async function verifyAuthorizedPair(db, auth, uidA, uidB) {
  if (uidA === uidB) {
    throw new HttpsError(
      'invalid-argument',
      'Tidak dapat membuat panggilan ke akun sendiri.',
    );
  }

  const [participantA, participantB] = await Promise.all([
    resolveVerifiedParticipant(db, auth, uidA),
    resolveVerifiedParticipant(db, auth, uidB),
  ]);

  if (participantA.role === participantB.role) {
    throw new HttpsError(
      'permission-denied',
      'Panggilan hanya diizinkan antara satu pasien aktif dan satu dokter aktif.',
    );
  }

  return { caller: participantA, receiver: participantB };
}

module.exports = {
  ACTIVE_CALL_STATUSES,
  CALL_ID_PATTERN,
  CHAT_ID_PATTERN,
  DEFAULT_AGORA_APP_ID,
  DEFAULT_RING_TTL_MS,
  DEFAULT_SESSION_TTL_MS,
  DEFAULT_TOKEN_TTL_SECONDS,
  FALLBACK_ID_VALUES,
  TERMINAL_CALL_STATUSES,
  classifyParticipantRecords,
  cleanChatIdSegment,
  computeChatId,
  deriveAgoraUid,
  deriveChannelName,
  getAuthenticatedCallerUid,
  isFallbackOrInvalidParticipantId,
  isRecordDeactivated,
  resolveVerifiedParticipant,
  toMillis,
  verifyAuthAccount,
  verifyAuthorizedPair,
};
