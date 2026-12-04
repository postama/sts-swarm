import assert from "node:assert/strict";
import test from "node:test";
import { WorkerPool } from "./worker_pool.mjs";

test("rollout budget includes warmups and a crashed slot is rebooted", async () => {
  const calls = [];
  const retired = [];
  let created = 0;
  let crash = false;

  const pool = new WorkerPool(1, () => {
    const id = ++created;
    return {
      diagnostics: () => "",
      vm: {
        boot: async () => {},
        deinit: () => retired.push(id),
        call: async (_target, args) => {
          calls.push([id, ...args]);
          if (crash) {
            crash = false;
            throw new Error("PopcornError: eheap_alloc");
          }
          return "{}";
        },
      },
    };
  });

  try {
    await pool.boot();
    await pool.warm("run");
    await pool.run(0, "run", 3, 30);
    await pool.run(0, "combat", 33, 128);
    await pool.run(0, "combat", 161, 128);
    crash = true;
    await assert.rejects(pool.run(0, "run", 289, 16), /eheap_alloc/);
    assert.equal(pool.replacementBoots, 3);
    await pool.run(0, "run", 289, 16);
    await pool.run(0, "run", 305, 48);

    assert.deepEqual(calls.map(([id]) => id), [1, 1, 2, 2, 3, 4, 5, 6, 6]);
    assert.deepEqual(calls.slice(-3).map(([, command]) => command),
      ["rollout_outcomes", "rollout_outcomes", "rollout_summary"]);
    assert.deepEqual(retired, [1, 2, 3, 4, 5]);
  } finally {
    pool.close();
  }
});
