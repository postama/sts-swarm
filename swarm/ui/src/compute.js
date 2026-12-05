import { maxLeaseMs, wireMessage } from "../../web/protocol.mjs";
import { bundledModel } from "../../web/blobs.mjs";

export function createCompute({ count, provider, peerId, runs, room, store, remoteStorage, localStore, reference, acceptResult, onChange, onError }) {
  // These modules stay outside the UI bundle so Popcorn can load its cooked assets
  // by their original URLs. Import them only after the user opts in.
  const workerPoolUrl = "/worker_pool.mjs";
  const tacticalUrl = "/tactical_experience.mjs";
  let pool;
  let tactical;
  let engineVersion;
  let WorkerCallError;
  let closed = false;
  let timer;
  const busySlots = new Map();
  const renewals = new Set();
  const slotRates = Array.from({ length: count }, () => ({ rate: 0, at: 0 }));
  const rates = () => slotRates.map(({ rate, at }) => Date.now() - at < 10_000 ? rate : 0);

  async function boot() {
    const [worker, experience] = await Promise.all([
      import(/* @vite-ignore */ workerPoolUrl), import(/* @vite-ignore */ tacticalUrl),
    ]);
    if (closed) return;
    WorkerCallError = worker.WorkerCallError;
    pool = new worker.WorkerPool(count);
    tactical = new experience.TacticalExperience(provider);
    await pool.boot();
    if (closed) return;
    engineVersion = await pool.engineVersion();
    if (reference.manifest.engine_version !== engineVersion) throw new Error("Native reference engine differs");
    await pool.warm(reference.manifest.workload);
    if (!closed) timer = setInterval(schedule, 250);
    return engineVersion;
  }

  function close() {
    closed = true;
    clearInterval(timer);
    for (const renewal of renewals) clearInterval(renewal);
    renewals.clear();
    pool?.close();
    tactical?.close();
  }

  function nextChunk() {
    const peers = [peerId, ...room().computePeers().map(({ peerId }) => peerId)].sort();
    const rank = peers.indexOf(peerId);
    let fallback;
    for (const run of runs.values()) {
      if (run.state.manifest.engine_version !== engineVersion || run.end != null || run.state.lifecycle.status !== "active") continue;
      const { workload, model_revision, round } = run.state.manifest;
      if (round && !run.modelBytes) continue;
      if (!round && workload === "tactical_self_play" && model_revision !== bundledModel && !remoteStorage()) continue;
      const now = Date.now();
      for (let index = 0; index < run.state.manifest.chunk_count; index++) {
        if (!run.state.available(index, now) || [...busySlots.values()].some((job) =>
          job.run === run && job.index === index)) continue;
        if (index % peers.length === rank) return { run, index };
        if (!round || performance.now() - run.start > 3000) fallback ??= { run, index };
      }
    }
    return fallback;
  }

  function schedule() {
    if (closed || !room() || room().applyingSync) return;
    try {
      for (let slot = 0; slot < count; slot++) {
        if (busySlots.has(slot)) continue;
        const job = nextChunk();
        if (!job) break;
        const { run, index } = job;
        if (!claimChunk(run, index)) continue;
        busySlots.set(slot, job);
        void execute(slot, run, index);
      }
    } catch (reason) {
      if (!closed) onError(reason);
    }
  }

  function claimChunk(run, index) {
    const now = Date.now();
    const claim = wireMessage("claim", {
      manifest_id: run.state.manifest.id, chunk_index: index, peer_id: peerId, expires_at: now + maxLeaseMs,
    });
    if (!run.state.claim(claim, now)) return false;
    run.claimsIssued++;
    room().broadcast(claim);
    return true;
  }

  async function execute(slot, run, index) {
    const manifest = run.state.manifest;
    const { id, workload, start_seed, chunk_size } = manifest;
    const isTactical = workload === "tactical_self_play";
    const renewal = isTactical ? setInterval(() => {
      const lease = run.state.leases(Date.now()).find(({ chunk_index }) => chunk_index === index);
      if (!closed && lease?.peer_id === peerId) claimChunk(run, index);
    }, maxLeaseMs / 3) : undefined;
    renewals.add(renewal);
    try {
      const started = performance.now();
      const start = start_seed + index * chunk_size;
      let outcome;
      if (isTactical) {
        const storage = !manifest.round && remoteStorage() ? store : localStore;
        outcome = await tactical.run(slot, store.base, storage, manifest, index, run.modelBytes);
      } else {
        try {
          outcome = await pool.run(slot, workload, start, chunk_size);
        } catch (reason) {
          if (!(reason instanceof WorkerCallError)) throw reason;
          outcome = await pool.run(slot, workload, start, chunk_size);
        }
      }
      const { digest, ...summary } = outcome;
      if (closed) return;
      slotRates[slot] = { rate: Math.round(summary.count * 1_000_000 / Math.max(1, performance.now() - started)), at: Date.now() };
      run.executed.push(index);
      const result = wireMessage("result", { manifest_id: id, chunk_index: index, peer_id: peerId, digest, summary });
      await acceptResult(result);
      if (closed) return;
      // Matching retries are useful evidence of duplicate execution on other peers.
      room().broadcast(result);
      room().publishPresence();
      onChange();
    } catch (reason) {
      if (!closed) onError(reason);
    } finally {
      clearInterval(renewal);
      renewals.delete(renewal);
      busySlots.delete(slot);
      schedule();
    }
  }

  return {
    boot, close, schedule, rates, count,
    status: () => ({
      replacementBoots: pool?.replacementBoots ?? 0,
      slots: rates().map((rate, slot) => ({
        rate: rate / 1000,
        status: busySlots.has(slot) ? "Running" : timer ? "Ready" : "Booting",
      })),
    }),
  };
}
