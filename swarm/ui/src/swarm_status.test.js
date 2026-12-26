import assert from "node:assert/strict";
import test from "node:test";
import { deviceAndSlotCounts, swarmStatus } from "./swarm_status.js";

const connected = { joined: true, connected: 0, activeWorkers: 0, canSign: true, experiments: [] };
const status = (overrides, browser = {}) => swarmStatus({ ...connected, ...overrides }, { online: true, ...browser }).label;

test("swarm status distinguishes relay, access, and compute activity", () => {
  assert.equal(status({ joined: false, connecting: true }), "Connecting");
  assert.equal(status({ joined: false, connecting: true }, { online: false }), "Offline");
  assert.equal(status({ experiments: [{}] }, { online: false }), "Offline · cached");
  assert.equal(status({ joined: false, connecting: true, experiments: [{}] }), "Offline · cached");
  assert.equal(status({ joined: false, connecting: true, connected: 1, activeWorkers: 2 }), "Compute ready");
  assert.equal(status({}), "Connected · no compute");
  assert.equal(status({ activeWorkers: 1, simsPerSec: 2 }), "Compute ready");
  assert.equal(status({ activeWorkers: 1, slots: [{ status: "Running" }] }), "Computing");
  assert.equal(status({ activeWorkers: 2, activeLeases: true }), "Work assigned");
  assert.equal(status({ initializing: true }), "Starting compute");
  assert.equal(status({ trainingActive: true }), "Computing");
  assert.equal(status({ canSign: false }), "Read-only");
  assert.equal(status({ canSign: false, activeWorkers: 1 }, { contributor: true }), "Compute ready");
  assert.equal(status({ locked: true, error: "Forbidden" }), "Swarm locked");
  assert.equal(status({ engineMismatch: true }), "Engine mismatch");
  assert.equal(status({ error: "Could not start engine" }), "Swarm error");
  assert.equal(deviceAndSlotCounts({ connected: 1, activeWorkers: 2 }), "1 other peer · 2 slots");
});

test("verified engine updates take precedence over a peer mismatch", () => {
  for (const [phase, label] of [
    ["draining", "Updating · draining"], ["reloading", "Updating · reloading"],
    ["reload_blocked", "Update available"], ["update_available", "Update available"],
  ]) {
    const report = { ...connected, engineMismatch: true, engineUpdate: { status: phase } };
    assert.deepEqual(swarmStatus(report, { online: true }), { label, tone: "warning" });
  }
});
