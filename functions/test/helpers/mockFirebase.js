const { FieldValue, Timestamp } = require('firebase-admin/firestore');

const SERVER_TIMESTAMP_SENTINEL = FieldValue.serverTimestamp();

function cloneValue(val) {
  if (val === null || val === undefined || typeof val !== 'object') {
    return val;
  }
  if (val instanceof Timestamp || val instanceof Date) {
    return val;
  }
  if (typeof val.isEqual === 'function' && val.isEqual(SERVER_TIMESTAMP_SENTINEL)) {
    return val;
  }
  if (Array.isArray(val)) {
    return val.map(cloneValue);
  }
  const copy = {};
  for (const [k, v] of Object.entries(val)) {
    copy[k] = cloneValue(v);
  }
  return copy;
}

function cloneStore(store) {
  const cloned = {};
  for (const [colName, colDocs] of Object.entries(store)) {
    const colCopy = {};
    for (const [docId, docVal] of Object.entries(colDocs || {})) {
      colCopy[docId] = cloneValue(docVal);
    }
    cloned[colName] = colCopy;
  }
  return cloned;
}

function resolveSentinels(val, resolvedTs) {
  if (val === null || val === undefined || typeof val !== 'object') {
    return val;
  }
  if (typeof val.isEqual === 'function' && val.isEqual(SERVER_TIMESTAMP_SENTINEL)) {
    return resolvedTs;
  }
  if (val instanceof Timestamp || val instanceof Date) {
    return val;
  }
  if (Array.isArray(val)) {
    return val.map((item) => resolveSentinels(item, resolvedTs));
  }
  const out = {};
  for (const [k, v] of Object.entries(val)) {
    out[k] = resolveSentinels(v, resolvedTs);
  }
  return out;
}

function deepMerge(target, source) {
  const result = cloneValue(target && typeof target === 'object' ? target : {});
  for (const [k, v] of Object.entries(source || {})) {
    if (
      v !== null &&
      typeof v === 'object' &&
      !Array.isArray(v) &&
      !(v instanceof Timestamp) &&
      !(v instanceof Date) &&
      result[k] !== null &&
      typeof result[k] === 'object' &&
      !Array.isArray(result[k]) &&
      !(result[k] instanceof Timestamp) &&
      !(result[k] instanceof Date)
    ) {
      result[k] = deepMerge(result[k], v);
    } else {
      result[k] = cloneValue(v);
    }
  }
  return result;
}

/**
 * Firestore in-memory mock dengan:
 * - Point-in-time snapshot isolation pada awal setiap transaction attempt
 * - Deteksi version conflict, retry, dan pelacakan attemptCount
 * - Aturan ketat reads-before-writes
 * - Commit atomik & resolusi FieldValue.serverTimestamp()
 */
function createTransactionalFirebaseMocks({
  collections = {},
  authUsers = {},
  nowMs = () => Date.now(),
} = {}) {
  const store = {
    video_calls: { ...(collections.video_calls || {}) },
    chats: { ...(collections.chats || {}) },
    call_locks: { ...(collections.call_locks || {}) },
    users: { ...(collections.users || {}) },
    doctors: { ...(collections.doctors || {}) },
  };
  const versions = new Map();
  const stats = {
    totalTransactionAttempts: 0,
    totalTransactionRetries: 0,
    lastTransactionAttempts: 0,
  };

  let beforeCommitHook = null;

  function keyOf(col, id) {
    return `${col}/${id}`;
  }

  function getVersion(col, id) {
    return versions.get(keyOf(col, id)) || 0;
  }

  function bumpVersion(col, id) {
    const key = keyOf(col, id);
    versions.set(key, (versions.get(key) || 0) + 1);
  }

  function ensureCollection(targetStore, name) {
    if (!targetStore[name]) targetStore[name] = {};
    return targetStore[name];
  }

  function readDocSnapshotFrom(targetStore, col, id) {
    const colStore = ensureCollection(targetStore, col);
    const data = colStore[id];
    return {
      exists: data !== undefined,
      id,
      ref: makeDocRef(col, id),
      data: () => (data !== undefined ? cloneValue(data) : undefined),
    };
  }

  function makeDocRef(col, id) {
    return {
      id,
      path: `${col}/${id}`,
      collectionName: col,
      async get() {
        return readDocSnapshotFrom(store, col, id);
      },
      async set(data, options = {}) {
        const resolvedTs = Timestamp.fromMillis(nowMs());
        const resolved = resolveSentinels(data, resolvedTs);
        const colStore = ensureCollection(store, col);
        if (options && options.merge && colStore[id]) {
          colStore[id] = deepMerge(colStore[id], resolved);
        } else {
          colStore[id] = cloneValue(resolved);
        }
        bumpVersion(col, id);
      },
      async delete() {
        const colStore = ensureCollection(store, col);
        delete colStore[id];
        bumpVersion(col, id);
      },
    };
  }

  const db = {
    _store: store,
    _stats: stats,
    _bumpVersion(col, id) {
      bumpVersion(col, id);
    },
    _setBeforeCommitHook(fn) {
      beforeCommitHook = fn;
    },
    collection(name) {
      ensureCollection(store, name);
      return {
        doc(id) {
          return makeDocRef(name, id);
        },
      };
    },
    async runTransaction(updateFn, { maxAttempts = 5 } = {}) {
      let attempts = 0;

      for (let attempt = 1; attempt <= maxAttempts; attempt++) {
        attempts = attempt;
        stats.totalTransactionAttempts += 1;
        if (attempt > 1) {
          stats.totalTransactionRetries += 1;
        }
        stats.lastTransactionAttempts = attempt;

        // Bekukan snapshot konsisten pada awal attempt ini:
        // perubahan dari transaksi konkuren lain tidak boleh terlihat sebagian di attempt ini.
        const attemptSnapshot = cloneStore(store);
        const attemptStartVersions = new Map();
        for (const colName of Object.keys(attemptSnapshot)) {
          ensureCollection(store, colName);
          for (const docId of Object.keys(attemptSnapshot[colName])) {
            attemptStartVersions.set(
              keyOf(colName, docId),
              getVersion(colName, docId),
            );
          }
        }

        const readVersions = new Map();
        const pendingOps = [];
        let hasWritten = false;

        const tx = {
          attempt,
          async get(docRef) {
            if (hasWritten) {
              throw new Error(
                'Firestore transactions require all reads to be executed before all writes.',
              );
            }
            const col = docRef.collectionName;
            const id = docRef.id;
            const key = keyOf(col, id);
            if (!readVersions.has(key)) {
              const startVer = attemptStartVersions.has(key)
                ? attemptStartVersions.get(key)
                : getVersion(col, id);
              readVersions.set(key, startVer);
            }
            const snap = readDocSnapshotFrom(attemptSnapshot, col, id);
            await Promise.resolve();
            return snap;
          },
          set(docRef, data, options = {}) {
            hasWritten = true;
            pendingOps.push({
              type: 'set',
              col: docRef.collectionName,
              id: docRef.id,
              data: cloneValue(data),
              merge: Boolean(options && options.merge),
            });
            return tx;
          },
          delete(docRef) {
            hasWritten = true;
            pendingOps.push({
              type: 'delete',
              col: docRef.collectionName,
              id: docRef.id,
            });
            return tx;
          },
        };

        const result = await updateFn(tx);

        if (beforeCommitHook) {
          await beforeCommitHook({ attempt, readVersions, pendingOps, store, bumpVersion });
        }

        // Periksa konflik optimistic concurrency terhadap versi live saat commit.
        let conflict = false;
        for (const [key, expectedVersion] of readVersions.entries()) {
          if ((versions.get(key) || 0) !== expectedVersion) {
            conflict = true;
            break;
          }
        }

        if (conflict) {
          if (attempt >= maxAttempts) {
            const err = new Error('Transaction aborted due to contention.');
            err.code = 'aborted';
            throw err;
          }
          continue;
        }

        // Commit atomik seluruh mutasi.
        const resolvedTs = Timestamp.fromMillis(nowMs());
        for (const op of pendingOps) {
          const colStore = ensureCollection(store, op.col);
          if (op.type === 'delete') {
            delete colStore[op.id];
          } else if (op.type === 'set') {
            const resolved = resolveSentinels(op.data, resolvedTs);
            if (op.merge && colStore[op.id]) {
              colStore[op.id] = deepMerge(colStore[op.id], resolved);
            } else {
              colStore[op.id] = cloneValue(resolved);
            }
          }
          bumpVersion(op.col, op.id);
        }

        stats.lastTransactionAttempts = attempts;
        return result;
      }

      throw new Error('Transaction retry exhausted');
    },
  };

  const auth = {
    async getUser(uid) {
      const user = authUsers[uid];
      if (!user) {
        const err = new Error(`User ${uid} not found`);
        err.code = 'auth/user-not-found';
        throw err;
      }
      return { ...user };
    },
  };

  return { db, auth, store, stats };
}

function createCapturingLogger() {
  const entries = [];
  return {
    entries,
    info(msg, meta) {
      entries.push({ level: 'info', msg, meta });
    },
    warn(msg, meta) {
      entries.push({ level: 'warn', msg, meta });
    },
    error(msg, meta) {
      entries.push({ level: 'error', msg, meta });
    },
  };
}

module.exports = {
  createCapturingLogger,
  createTransactionalFirebaseMocks,
};
