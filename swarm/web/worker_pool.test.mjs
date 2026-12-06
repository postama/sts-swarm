import assert from "node:assert/strict";
import test from "node:test";
import { engineVersion, WorkerPool } from "./worker_pool.mjs";

test("an engine probe closes its VM and only used rollout slots boot", async () => {
  const events = [];
  let id = 0;
  let fail = false;
  const factory = () => {
    const worker = ++id;
    return {
      diagnostics: () => "",
      vm: {
        boot: async () => events.push([worker, "boot"]),
        deinit: () => events.push([worker, "deinit"]),
        call: async (_target, [command]) => {
          events.push([worker, command]);
          if (fail) throw new Error("call failed");
          return command === "engine_version" ? "version" : "{}";
        },
      },
    };
  };
  const pool = new WorkerPool(3, factory);
  try {
    assert.deepEqual(events, []);
    assert.equal(await engineVersion(factory), "version");
    assert.deepEqual(events.splice(0), [[1, "boot"], [1, "engine_version"], [1, "deinit"]]);
    await pool.run(2, "combat", 0, 1);
    await pool.run(2, "run", 0, 1);
    assert.deepEqual(events.splice(0), [[2, "boot"], [2, "combat"], [2, "run"]]);
    assert.equal(pool.replacementBoots, 0);
    fail = true;
    await assert.rejects(engineVersion(factory), /call failed/);
    assert.deepEqual(events.splice(0), [[3, "boot"], [3, "engine_version"], [3, "deinit"]]);
  } finally {
    pool.close();
  }
  assert.deepEqual(events, [[2, "deinit"]]);
});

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
