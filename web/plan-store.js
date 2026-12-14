(() => {
  const storeName = 'plan';
  const key = 'current';
  let connection;

  function openDatabase() {
    if (connection) return connection;

    const opening = new Promise((resolve, reject) => {
      const request = indexedDB.open('careeros-plan-v1', 1);
      let blocked = false;
      request.onupgradeneeded = () => request.result.createObjectStore(storeName);
      request.onerror = () => reject(request.error);
      request.onblocked = () => {
        blocked = true;
        reject(new Error('Plan storage is blocked'));
      };
      request.onsuccess = () => {
        const db = request.result;
        if (blocked) {
          db.close();
          return;
        }
        const forget = () => {
          if (connection === opening) connection = undefined;
        };
        db.onclose = forget;
        db.onversionchange = () => {
          db.close();
          forget();
        };
        resolve(db);
      };
    });

    connection = opening;
    opening.catch(() => {
      if (connection === opening) connection = undefined;
    });
    return opening;
  }

  async function transact(update) {
    const db = await openDatabase();
    return new Promise((resolve, reject) => {
      const transaction = db.transaction(storeName, 'readwrite');
      const store = transaction.objectStore(storeName);
      let result;
      let failure;
      transaction.oncomplete = () => resolve(result);
      transaction.onabort = () =>
        reject(failure ?? transaction.error ?? new Error('Plan transaction aborted'));
      const read = store.get(key);
      read.onsuccess = () => {
        try {
          result = update(read.result, store);
        } catch (error) {
          failure = error;
          transaction.abort();
        }
      };
    });
  }

  function assertPlan(raw) {
    let plan;
    try {
      if (typeof raw === 'string') plan = JSON.parse(raw);
    } catch {
      // Parser errors can include pieces of the user's plan.
    }
    if (!plan || ![1, 2].includes(plan.version) || typeof plan.english !== 'boolean' ||
        typeof plan.examUntil !== 'string' || !Array.isArray(plan.missions)) {
      throw new Error('Invalid plan data');
    }
    const reflections = plan.weeklyReflections;
    if ((plan.version === 1 && reflections !== undefined) ||
        (plan.version === 2 && (!reflections || typeof reflections !== 'object' ||
          Array.isArray(reflections) || Object.keys(reflections).length === 0))) {
      throw new Error('Invalid plan data');
    }
  }

  function assertRow(row) {
    if (!row || !Number.isSafeInteger(row.revision) || row.revision < 0 ||
        !(row.legacyFingerprint === null ||
          (typeof row.legacyFingerprint === 'string' &&
            /^[0-9a-f]{64}$/.test(row.legacyFingerprint)))) {
      throw new Error('Invalid saved plan record');
    }
    if (row.raw === null) {
      if (row.revision !== 0 || row.legacyFingerprint !== null) {
        throw new Error('Invalid empty plan record');
      }
    } else {
      assertPlan(row.raw);
    }
  }

  async function fingerprint(raw) {
    if (raw === null) return null;
    if (typeof raw !== 'string') throw new Error('Invalid legacy plan input');
    // Stringifying preserves the identity of even unpaired UTF-16 surrogates.
    const encoded = new TextEncoder().encode(JSON.stringify(raw));
    const digest = await crypto.subtle.digest('SHA-256', encoded);
    return Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, '0')).join('');
  }

  globalThis.careerosOpenPlan = async (legacyRaw, legacyValid, legacyReadable) => {
    let legacyFingerprint;
    if (legacyReadable === true) {
      try {
        legacyFingerprint = await fingerprint(legacyRaw);
      } catch {
        // An existing IndexedDB plan can still open if legacy cannot be checked.
      }
    }
    const opened = await transact((current, store) => {
      if (current !== undefined) {
        assertRow(current);
        return {
          raw: current.raw,
          revision: current.revision,
          legacyChanged: legacyFingerprint !== undefined &&
            legacyFingerprint !== current.legacyFingerprint,
        };
      }
      if (legacyFingerprint === undefined || legacyValid !== true) {
        throw new Error('The legacy plan could not be migrated');
      }
      if (legacyRaw !== null) assertPlan(legacyRaw);
      store.add({revision: 0, raw: legacyRaw, legacyFingerprint}, key);
      return {raw: legacyRaw, revision: 0, legacyChanged: false};
    });
    return JSON.stringify(opened);
  };

  globalThis.careerosSavePlan = async (expectedRevision, raw) => {
    if (!Number.isSafeInteger(expectedRevision) || expectedRevision < 0) {
      throw new Error('Invalid expected plan revision');
    }
    assertPlan(raw);
    return transact((current, store) => {
      assertRow(current);
      if (current.revision !== expectedRevision) return null;
      const revision = expectedRevision + 1;
      if (!Number.isSafeInteger(revision)) throw new Error('Plan revision limit reached');
      store.put({revision, raw, legacyFingerprint: current.legacyFingerprint}, key);
      return revision;
    });
  };
})();
