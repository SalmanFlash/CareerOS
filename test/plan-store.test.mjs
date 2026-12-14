import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {webcrypto} from 'node:crypto';
import {runInNewContext} from 'node:vm';

const source = await readFile(new URL('../web/plan-store.js', import.meta.url), 'utf8');
const legacy = ' { "version": 1, "english": true, "examUntil": "", "missions": [] } ';
const updated = JSON.stringify({...JSON.parse(legacy), english: false});

function fixture() {
  let row;
  let queue = Promise.resolve();
  let beforeCommit = () => {};
  const db = {
    close() {},
    transaction(storeName, mode) {
      assert.equal(storeName, 'plan');
      assert.equal(mode, 'readwrite');
      const read = {};
      let staged;
      let aborted = false;
      const store = {
        get(key) {
          assert.equal(key, 'current');
          return read;
        },
        add(next, key) {
          assert.equal(key, 'current');
          assert.equal(row, undefined);
          staged = next;
        },
        put(next, key) {
          assert.equal(key, 'current');
          assert.notEqual(row, undefined);
          staged = next;
        },
      };
      const transaction = {
        objectStore: () => store,
        abort: () => { aborted = true; },
      };
      queue = queue.then(async () => {
        read.result = row;
        read.onsuccess();
        if (!aborted && staged !== undefined) {
          try {
            await beforeCommit();
            row = staged;
          } catch (error) {
            transaction.error = error;
            aborted = true;
          }
        }
        if (aborted) transaction.onabort();
        else transaction.oncomplete();
      });
      return transaction;
    },
  };
  const indexedDB = {
    open(name, version) {
      assert.equal(name, 'careeros-plan-v1');
      assert.equal(version, 1);
      const request = {result: db};
      queueMicrotask(() => request.onsuccess());
      return request;
    },
  };
  const app = {indexedDB, crypto: webcrypto, TextEncoder};
  runInNewContext(source, app);
  return {
    open: async (...args) => JSON.parse(await app.careerosOpenPlan(...args)),
    save: app.careerosSavePlan,
    beforeCommit: hook => { beforeCommit = hook; },
    row: () => row,
  };
}

test('plan migration keeps exact legacy bytes and tracks later legacy divergence', async () => {
  const store = fixture();
  assert.deepEqual(await store.open(legacy, true, true), {
    raw: legacy, revision: 0, legacyChanged: false,
  });
  assert.equal(await store.save(0, updated), 1);
  assert.deepEqual(await store.open(legacy, true, true), {
    raw: updated, revision: 1, legacyChanged: false,
  });
  assert.deepEqual(await store.open(null, false, false), {
    raw: updated, revision: 1, legacyChanged: false,
  });
  assert.deepEqual(await store.open(legacy.trim(), true, true), {
    raw: updated, revision: 1, legacyChanged: true,
  });
  assert.deepEqual(await store.open(null, true, true), {
    raw: updated, revision: 1, legacyChanged: true,
  });
});

test('invalid or unreadable legacy input leaves a missing plan available for recovery', async () => {
  const store = fixture();
  await assert.rejects(store.open('not valid', false, true), /could not be migrated/);
  await assert.rejects(store.open(null, false, false), /could not be migrated/);
  await assert.rejects(store.open('{}', true, true), /Invalid plan data/);
  assert.equal(store.row(), undefined);
  assert.deepEqual(await store.open(null, true, true), {
    raw: null, revision: 0, legacyChanged: false,
  });
});

test('plan writes only acknowledge commit and reject stale saves', async () => {
  const store = fixture();
  await store.open(legacy, true, true);
  let release;
  let notify;
  const committing = new Promise(resolve => { notify = resolve; });
  const hold = new Promise(resolve => { release = resolve; });
  store.beforeCommit(() => {
    notify();
    return hold;
  });
  let acknowledged = false;
  const first = store.save(0, updated).then(revision => {
    acknowledged = true;
    return revision;
  });
  const stale = store.save(0, legacy);
  try {
    await committing;
    assert.equal(acknowledged, false);
    assert.equal(store.row().raw, legacy);
  } finally {
    release();
  }
  assert.equal(await first, 1);
  assert.equal(await stale, null);
  assert.equal(store.row().raw, updated);
});

test('an aborted save preserves the stored revision and allows retry', async () => {
  const store = fixture();
  await store.open(legacy, true, true);
  store.beforeCommit(() => { throw new Error('Fixture quota failure'); });
  await assert.rejects(store.save(0, updated), /Fixture quota failure/);
  assert.deepEqual(await store.open(legacy, true, true), {
    raw: legacy, revision: 0, legacyChanged: false,
  });
  store.beforeCommit(() => {});
  assert.equal(await store.save(0, updated), 1);
});

test('weekly plan format participates in the same revision transactions', async () => {
  const store = fixture();
  const reflectionPlan = { ...JSON.parse(legacy), version: 2 };
  const reflections = { '2026-12-14': 'Exact weekly note\n' };
  const reflectionRaw = JSON.stringify({ ...reflectionPlan, weeklyReflections: reflections });
  assert.equal((await store.open(legacy, true, true)).revision, 0);
  for (const invalid of [
    reflectionPlan,
    { ...reflectionPlan, weeklyReflections: [] },
    { ...reflectionPlan, weeklyReflections: {} },
    { ...reflectionPlan, weeklyReflections: 'wrong type' },
    { ...reflectionPlan, version: 1, weeklyReflections: reflections },
    { ...reflectionPlan, version: 3, weeklyReflections: reflections },
  ]) {
    await assert.rejects(store.save(0, JSON.stringify(invalid)), /Invalid plan data/);
  }
  assert.equal(store.row().raw, legacy);
  assert.equal(await store.save(0, reflectionRaw), 1);
  assert.equal(await store.save(0, updated), null);
  assert.deepEqual(await store.open(legacy, true, true), {
    raw: reflectionRaw, revision: 1, legacyChanged: false,
  });
  assert.equal(await store.save(1, updated), 2);

  const migrated = fixture();
  assert.deepEqual(await migrated.open(reflectionRaw, true, true), {
    raw: reflectionRaw, revision: 0, legacyChanged: false,
  });
});
