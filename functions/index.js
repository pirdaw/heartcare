const { initializeApp, getApps } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore } = require('firebase-admin/firestore');
const { onCall } = require('firebase-functions/v2/https');
const { defineSecret, defineString } = require('firebase-functions/params');
const logger = require('firebase-functions/logger');

const {
  createAcceptCallHandler,
  createCreateCallSessionHandler,
  createEndCallHandler,
} = require('./src/callSessionService');
const {
  DEFAULT_AGORA_APP_ID,
  createGenerateAgoraTokenHandler,
} = require('./src/agoraTokenService');

if (getApps().length === 0) {
  initializeApp();
}

// App Certificate disimpan aman di Firebase Secret Manager (tidak pernah di klien/repo).
const agoraAppCertificate = defineSecret('AGORA_APP_CERTIFICATE');
const agoraAppId = defineString('AGORA_APP_ID', {
  default: DEFAULT_AGORA_APP_ID,
});

const db = getFirestore();
const auth = getAuth();

const createCallSessionHandler = createCreateCallSessionHandler({
  db,
  auth,
  logger,
});

const acceptCallHandler = createAcceptCallHandler({
  db,
  auth,
  logger,
});

const endCallHandler = createEndCallHandler({
  db,
  auth,
  logger,
});

const generateAgoraTokenHandler = createGenerateAgoraTokenHandler({
  db,
  auth,
  getAppId: () => agoraAppId.value(),
  getAppCertificate: () => agoraAppCertificate.value(),
  logger,
});

exports.createCallSession = onCall(
  {
    region: 'asia-southeast2',
  },
  createCallSessionHandler,
);

exports.acceptCall = onCall(
  {
    region: 'asia-southeast2',
  },
  acceptCallHandler,
);

exports.endCall = onCall(
  {
    region: 'asia-southeast2',
  },
  endCallHandler,
);

exports.generateAgoraToken = onCall(
  {
    region: 'asia-southeast2',
    secrets: [agoraAppCertificate],
  },
  generateAgoraTokenHandler,
);
