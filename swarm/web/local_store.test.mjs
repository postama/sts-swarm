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
