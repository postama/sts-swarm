import assert from "node:assert/strict";
import test from "node:test";
import { bootControlVm, controlTarget } from "./control_vm.mjs";

function fakeRuntime({ failBoot = false } = {}) {
  const calls = [];
  let createdOpts;
  class FakePopcorn {
    constructor(opts) {
      createdOpts = opts;
      this.handlers = [];
      if (opts.onEvent) this.handlers.push(opts.onEvent);
    }
    async boot() {
      calls.push("boot");
      this.emitStdout("booting beam");
      if (failBoot) {
        createdOpts.onError?.({ kind: "abort", data: "oom" });
        throw new Error("boot failed");
      }
    }
    emitStdout(chunk) {
      createdOpts.onStdout?.(chunk);
    }
    async call(target, request, opts) {
      calls.push(["call", target, request, opts]);
      return "ok";
    }
    async tryCall(target, request, opts) {
      calls.push(["tryCall", target, request, opts]);
      return { ok: true, value: "ok" };
    }
    async cast(target, request, opts) {
      calls.push(["cast", target, request, opts]);
    }
    async send(target, payload, opts) {
      calls.push(["send", target, payload, opts]);
    }
    onEvent(handler) {
      this.handlers.push(handler);
      return () => {};
    }
    deinit() {
      calls.push("deinit");
    }
  }
  const atom = (name) => ({ atom: name });
  const tuple = (...entries) => ({ tuple: entries });
  const schedulers = (opts) => ["schedulers", opts];
  return {
    calls,
    getCreatedOpts: () => createdOpts,
    loadRuntime: async () => ({ Popcorn: FakePopcorn, schedulers, atom, tuple }),
  };
}

test("bootControlVm configures compact memory/schedulers and proxies control calls", async () => {
  const { calls, getCreatedOpts, loadRuntime } = fakeRuntime();
  const vm = await bootControlVm({ loadRuntime });

  assert.deepEqual(getCreatedOpts().beam, {
    maxMemory: { mobile: "64M", desktop: "128M" },
    emulatorArgs: ["schedulers", { base: 1, dirtyCpu: 1, dirtyIo: 1 }],
  });

  assert.equal(await vm.controlCall(vm.atom("engine_version"), { timeoutMs: 5000 }), "ok");
  assert.deepEqual(await vm.controlTryCall(vm.atom("ping")), { ok: true, value: "ok" });
  await vm.controlCast(vm.tuple(vm.atom("noop"), 1));

  vm.deinit();
  vm.deinit(); // idempotent

  assert.deepEqual(calls, [
    "boot",
    ["call", controlTarget, { atom: "engine_version" }, { timeoutMs: 5000 }],
    ["tryCall", controlTarget, { atom: "ping" }, undefined],
    ["cast", controlTarget, { tuple: [{ atom: "noop" }, 1] }, undefined],
    "deinit",
  ]);
});

test("bootControlVm cleans up and includes diagnostics when boot fails", async () => {
  const { calls, loadRuntime } = fakeRuntime({ failBoot: true });
  const errors = [];
  await assert.rejects(
    bootControlVm({ loadRuntime, onError: (event) => errors.push(event) }),
    /Booting Popcorn control VM: Error: boot failed\nbooting beam\nabort: oom/,
  );
  assert.deepEqual(calls, ["boot", "deinit"]);
  assert.deepEqual(errors, [{ kind: "abort", data: "oom" }]);
});
