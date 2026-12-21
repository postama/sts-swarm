import assert from "node:assert/strict";
import test from "node:test";
import { LocalStore } from "./local_store.mjs";

test("blob pruning is scoped and a quota abort does not poison subsequent writes", async (t) => {
  const records = new Map();
  let full = false;
  const database = {
    transaction(name) {
      assert.equal(name, "experience");
      const transaction = {
        objectStore: () => ({
          put(entry) {
            if (full) transaction.error = new DOMException("Injected quota failure", "QuotaExceededError");
            else records.set(JSON.stringify(entry.key), entry);
          },
          delete(key) { records.delete(JSON.stringify(key)); },
          get(key) { return { result: records.get(JSON.stringify(key)) }; },
        }),
      };
      queueMicrotask(() => transaction.error ? transaction.onabort() : transaction.oncomplete());
      return transaction;
    },
  };
  globalThis.indexedDB = {
    open() {
      const request = { result: database };
      queueMicrotask(() => request.onsuccess());
      return request;
    },
  };
  t.after(() => { delete globalThis.indexedDB; });

  const local = new LocalStore({ room: "one", publicHex: "pin", engineVersion: "engine" });
  const other = new LocalStore({ room: "two", publicHex: "pin", engineVersion: "engine" });
  const bytes = new Uint8Array([1, 2, 3]);
  const hash = await local.putBlob(bytes);
  await other.putBlob(bytes);
  full = true;
  await assert.rejects(local.putBlob(new Uint8Array([4])), {
    name: "QuotaExceededError", message: /Browser storage quota reached/,
  });
  await local.deleteBlobs([hash]);
  assert.equal(await local.getBlob(hash), undefined);
  assert.deepEqual(await other.getBlob(hash), bytes);
  full = false;
  assert.equal(await local.putBlob(bytes), hash);
  assert.deepEqual(await local.getBlob(hash), bytes);
});

test("putFinalPanel atomically preserves an existing freeze against competing freezes and stale reservation edits", async (t) => {
  const stores = { final_panels: new Map() };
  let activeWrite = Promise.resolve();
  const database = {
    transaction(name, mode = "readonly") {
      assert.equal(name, "final_panels");
      const storeMap = stores[name];
      const requests = [];
      const transaction = {
        objectStore: () => ({
          get(key) {
            const req = { result: undefined, onsuccess: null };
            requests.push(() => {
              req.result = storeMap.get(JSON.stringify(key));
              req.onsuccess?.();
            });
            return req;
          },
          put(entry) {
            storeMap.set(JSON.stringify(entry.key), entry);
          },
          index: () => ({
            getAll(scope) {
              const req = { result: undefined };
              requests.push(() => {
                req.result = [...storeMap.values()].filter((entry) =>
                  JSON.stringify(entry.scope) === JSON.stringify(scope));
              });
              return req;
            },
          }),
        }),
      };
      // Serialize readwrite transactions to mirror IndexedDB's single-writer store lock.
      const run = () => {
        for (const step of requests) step();
        transaction.oncomplete?.();
      };
      if (mode === "readwrite") {
        activeWrite = activeWrite.then(() => new Promise((resolve) => {
          queueMicrotask(() => { run(); resolve(); });
        }));
      } else {
        queueMicrotask(run);
      }
      return transaction;
    },
  };
  globalThis.indexedDB = {
    open() {
      const request = { result: database };
      queueMicrotask(() => request.onsuccess());
      return request;
    },
  };
  t.after(() => { delete globalThis.indexedDB; });

  const tabA = new LocalStore({ room: "main", publicHex: "pin", engineVersion: "engine" });
  const tabB = new LocalStore({ room: "main", publicHex: "pin", engineVersion: "engine" });

  const reservation = {
    version: 1,
    series_id: "series-1",
    panel: { start_seed: 105, eval_runs: 4, simulations: 1, character: "all", ascension: 0 },
    reserved_at: 1000,
    comparison: null,
  };
  const reserved = await tabA.putFinalPanel(reservation);
  assert.equal(reserved.written, true);

  // Updating an unfrozen reservation is still allowed.
  const updatedReservation = { ...reservation, panel: { ...reservation.panel, start_seed: 205 } };
  assert.equal((await tabB.putFinalPanel(updatedReservation)).written, true);

  // Two tabs racing to freeze different checkpoint pairs: exactly one wins, the other gets the winner.
  const freezeA = {
    ...updatedReservation,
    comparison: {
      frozen_at: 2000,
      baseline: { model_revision: "a".repeat(64) },
      candidate: { model_revision: "b".repeat(64) },
    },
  };
  const freezeB = {
    ...updatedReservation,
    comparison: {
      frozen_at: 2001,
      baseline: { model_revision: "c".repeat(64) },
      candidate: { model_revision: "d".repeat(64) },
    },
  };
  const [resA, resB] = await Promise.all([tabA.putFinalPanel(freezeA), tabB.putFinalPanel(freezeB)]);
  assert.equal(Number(resA.written) + Number(resB.written), 1);
  const winner = resA.written ? freezeA : freezeB;
  const loserResult = resA.written ? resB : resA;
  assert.deepEqual(loserResult.record, winner);

  // A stale reservation edit cannot overwrite the committed freeze.
  const staleEdit = await tabB.putFinalPanel({ ...reservation, panel: { ...reservation.panel, start_seed: 999 } });
  assert.equal(staleEdit.written, false);
  assert.deepEqual(staleEdit.record, winner);

  const loaded = await tabA.loadFinalPanels();
  assert.equal(loaded.length, 1);
  assert.deepEqual(loaded[0], winner);
});
