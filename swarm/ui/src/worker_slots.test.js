import assert from "node:assert/strict";
import test from "node:test";
import { workerSlots } from "./worker_slots.js";

test("desktop workers leave one logical core free when memory allows", () => {
  assert.deepEqual(workerSlots({ hardwareConcurrency: 12, deviceMemory: 8 }), { count: 11, max: 12 });
  assert.deepEqual(workerSlots({ hardwareConcurrency: 12 }), { count: 11, max: 12 });
  assert.deepEqual(workerSlots({}), { count: 3, max: 8 });
  assert.deepEqual(workerSlots({ hardwareConcurrency: 1 }), { count: 1, max: 8 });
  assert.deepEqual(workerSlots({ hardwareConcurrency: 96 }), { count: 64, max: 64 });
});

test("low-memory devices and mobile browsers use fewer workers", () => {
  const desktop = { hardwareConcurrency: 12 };
  assert.equal(workerSlots({ ...desktop, deviceMemory: 2 }).count, 1);
  assert.equal(workerSlots({ ...desktop, deviceMemory: 4 }).count, 2);
  assert.equal(workerSlots({ ...desktop, deviceMemory: 8, userAgent: "Android 15" }).count, 2);
  assert.equal(workerSlots({ ...desktop, userAgent: "iPhone" }).count, 2);
  assert.equal(workerSlots({ ...desktop, userAgent: "Macintosh", maxTouchPoints: 5 }).count, 2);
  assert.equal(workerSlots({ hardwareConcurrency: 2, userAgent: "iPhone" }).count, 1);
  assert.equal(workerSlots({ ...desktop, deviceMemory: 2, userAgent: "iPhone" }).count, 1);
});

test("a valid workers query override sets the initial selection", () => {
  const desktop = { hardwareConcurrency: 12 };
  assert.deepEqual(workerSlots(desktop, "2"), { count: 2, max: 12 });
  assert.equal(workerSlots({ ...desktop, deviceMemory: 2 }, "12").count, 12);
  for (const invalid of [null, "", "0", "-2", "2.5", "2e0", "13", "two"]) {
    assert.equal(workerSlots(desktop, invalid).count, 11);
  }
});
