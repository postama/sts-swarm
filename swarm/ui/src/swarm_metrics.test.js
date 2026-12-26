import test from "node:test";
import assert from "node:assert/strict";
import { rollingThroughput } from "./rolling_throughput.js";
import { runRateLabel, runsPerMinute, swarmCapacity, workStatus } from "./swarm_metrics.js";

const report = {
  peerId: "local", readyPeers: ["local", "remote", "remote", "observer", "warming"], workers: 1,
  leasesByPeer: { local: 1, warming: 2 },
  compute: [
    { peerId: "local", workers: 1, slotSimsPerSec: [0] },
    { peerId: "remote", workers: 2, slotSimsPerSec: [0.05, 0.1] },
    { peerId: "warming", workers: 2, slotSimsPerSec: [] },
    { peerId: "stale", workers: 32, slotSimsPerSec: [2] },
  ],
};

test("capacity counts unique ready sessions and distinguishes measured zero from missing rates", () => {
  const capacity = swarmCapacity(report);
  assert.deepEqual(swarmCapacity(report), capacity);
  assert.equal(capacity.connected, 3);
  assert.equal(capacity.contributors, 3);
  assert.deepEqual([capacity.total, capacity.local, capacity.remote], [5, 1, 4]);
  assert.equal(capacity.missingRates, 1);
  assert.equal(runRateLabel(capacity.aggregate), "9");
  const [local, remote, observer, warming] = capacity.devices;
  assert.deepEqual([local.rate, local.leases], [0, 1]);
  assert.equal(runRateLabel(remote.rate), "9");
  assert.deepEqual([observer.workers, observer.rate], [0, null]);
  assert.deepEqual([warming.workers, warming.rate, warming.leases], [2, null, 2]);
  assert.equal(report.compute.length, 4);
});

test("disconnects remove capacity and reconnects use the new presence", () => {
  const alone = swarmCapacity({ ...report, readyPeers: [], workers: 0 });
  assert.equal(alone.total, 0);
  assert.equal(alone.aggregate, null);
  const reconnected = swarmCapacity({ ...report, readyPeers: ["remote"] });
  assert.equal(reconnected.total, 3);
});

test("updating peers remain visible outside the ready mesh without contributing capacity", () => {
  const baseline = swarmCapacity(report);
  const capacity = swarmCapacity({ ...report, updatingPeers: { local: "v2", remote: "v2", stale: "v2" } });
  for (const key of ["connected", "contributors", "total", "aggregate"]) {
    assert.equal(capacity[key], baseline[key]);
  }
  assert.deepEqual(capacity.updatingPeers, [
    { peerId: "local", local: true, connected: false, targetVersion: "v2" },
    { peerId: "remote", local: false, connected: true, targetVersion: "v2" },
    { peerId: "stale", local: false, connected: false, targetVersion: "v2" },
  ]);
  assert.deepEqual(capacity.devices.filter(({ updating }) => updating).map(({ peerId, updatingTarget }) =>
    [peerId, updatingTarget]), [["local", "v2"], ["remote", "v2"]]);
});

test("presence reports recent completed runs, including zero while work is assigned", () => {
  let now = 0;
  const window = rollingThroughput(1, () => now);
  assert.deepEqual(window.rates(), [0]);
  window.complete(0, 3);
  assert.equal(runsPerMinute(window.rates()[0] / 1000), 3);
  now = 60_000;
  assert.deepEqual(window.rates(), [0]);
  assert.equal(runRateLabel(null), "—");
  assert.equal(runRateLabel(0.06), "<0.1");
});

test("work status distinguishes assignment, available capacity, training and paused work", () => {
  const entry = { manifest: { id: "x", chunk_count: 2 }, lifecycle: { status: "active" }, results: [] };
  assert.equal(workStatus(entry, 0), "Waiting for a contributing browser");
  assert.equal(workStatus(entry, 2), "Waiting for assignment");
  assert.equal(workStatus({ ...entry, leaseCount: 1 }, 2), "Waiting for assigned results");
  assert.equal(workStatus(entry, 2, "x"), "Updating the model");
  assert.equal(workStatus({ ...entry, lifecycle: { status: "paused" } }, 2), "Paused");
});
