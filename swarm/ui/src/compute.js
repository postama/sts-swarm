import { learnedWorkload, maxLeaseMs, wireMessage } from "../../web/protocol.mjs";
import { rollingThroughput } from "./rolling_throughput.js";

const chunkBackoffMs = 20_000;

const seriesFor = (run) => run.state.manifest.series_id ?? run.state.manifest.id;

export function nextRunnableChunk(runs, busySlots, { engineVersion, rank, peers, now, elapsed, lastSeries }) {
  const busyBySeries = new Map();
  const busyByRun = new Map();
  for (const { run, index } of busySlots.values()) {
    const series = seriesFor(run);
    busyBySeries.set(series, (busyBySeries.get(series) ?? 0) + 1);
    if (!busyByRun.has(run)) busyByRun.set(run, new Set());
    busyByRun.get(run).add(index);
  }

  const ready = new Map();
  for (const run of runs.values()) {
    const { manifest, lifecycle } = run.state;
    if (manifest.engine_version !== engineVersion || run.end != null || lifecycle.status !== "active" ||
        (learnedWorkload(manifest.workload) && !run.modelBytes)) continue;
    const series = seriesFor(run);
    const incumbent = ready.get(series);
    const evaluation = manifest.phase === "eval";
    if (incumbent?.evaluation && !evaluation) continue;

    let job;
    for (let index = 0; index < manifest.chunk_count; index++) {
      if (busyByRun.get(run)?.has(index) || (run.chunkRetryAt?.get(index) ?? 0) > now ||
          !run.state.available(index, now)) continue;
      if (index % peers === rank) {
        job = { run, index, evaluation, preferred: true };
        break;
      }
      if (!manifest.round || elapsed - run.start > 3000) {
        job ??= { run, index, evaluation, preferred: false };
      }
    }
    if (job && (!incumbent || (evaluation && !incumbent.evaluation) ||
        (evaluation === incumbent.evaluation && job.preferred && !incumbent.preferred))) ready.set(series, job);
  }

  const ordered = [...ready.keys()].sort();
  const fewest = Math.min(...ordered.map((series) => busyBySeries.get(series) ?? 0));
  const tied = ordered.filter((series) => (busyBySeries.get(series) ?? 0) === fewest);
  return ready.get(tied.find((series) => lastSeries === undefined || series > lastSeries) ?? tied[0]);
}

export function createCompute({ count, peerId, runs, room, localStore, reference, acceptResult, onChange, onError }) {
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
  let lastSeries;
  let chunkWarning;
  const renewals = new Set();
  const { complete, rates } = rollingThroughput(count);

  async function boot() {
    const [worker, experience] = await Promise.all([
      import(/* @vite-ignore */ workerPoolUrl), import(/* @vite-ignore */ tacticalUrl),
    ]);
    if (closed) return;
    WorkerCallError = worker.WorkerCallError;
    pool = new worker.WorkerPool(count);
    tactical = new experience.TacticalExperience();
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
    return nextRunnableChunk(runs, busySlots, {
      engineVersion, rank: peers.indexOf(peerId), peers: peers.length, now: Date.now(),
      elapsed: performance.now(), lastSeries,
    });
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
        run.chunkRetryAt?.delete(index);
        lastSeries = seriesFor(run);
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
      manifest_id: run.state.manifest.id, chunk_index: index, peer_id: peerId, ttl_ms: maxLeaseMs,
    });
    if (!run.state.claim(claim, now)) return false;
    run.claimsIssued++;
    room().broadcast(claim);
    return true;
  }

  async function execute(slot, run, index) {
    const manifest = run.state.manifest;
    const { id, workload, start_seed, chunk_size } = manifest;
    const isLearning = learnedWorkload(workload);
    const current = () => !closed && runs.get(id) === run;
    const renewal = isLearning ? setInterval(() => {
      const lease = run.state.leases(Date.now()).find(({ chunk_index }) => chunk_index === index);
      if (current() && room() && lease?.peer_id === peerId) claimChunk(run, index);
    }, maxLeaseMs / 3) : undefined;
    renewals.add(renewal);
    try {
      const start = start_seed + index * chunk_size;
      let outcome;
      if (isLearning) {
        const { bytes, summary } = await tactical.run(slot, manifest, index, run.modelBytes);
        if (!current()) return;
        outcome = { digest: await localStore.putBlob(bytes), ...summary };
      } else {
        try {
          outcome = await pool.run(slot, workload, start, chunk_size, manifest.ascension);
        } catch (reason) {
          if (!(reason instanceof WorkerCallError)) throw reason;
          outcome = await pool.run(slot, workload, start, chunk_size, manifest.ascension);
        }
      }
      const { digest, ...summary } = outcome;
      if (!current()) return;
      complete(slot, summary.count);
      run.executed.push(index);
      const result = wireMessage("result", { manifest_id: id, chunk_index: index, peer_id: peerId, digest, summary });
      await acceptResult(result);
      if (!current()) return;
      if (chunkWarning?.run === run && chunkWarning.index === index) chunkWarning = undefined;
      // Matching retries are useful evidence of duplicate execution on other peers.
      room()?.broadcast(result);
      room()?.publishPresence();
      onChange();
    } catch (reason) {
      if (current()) {
        const retryAt = Date.now() + chunkBackoffMs;
        (run.chunkRetryAt ??= new Map()).set(index, retryAt);
        chunkWarning = { run, index, message: `Chunk ${index + 1} of ${id} will retry: ${reason.message}` };
        console.warn(chunkWarning.message, reason);
        onChange();
      }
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
      replacementBoots: (pool?.replacementBoots ?? 0) + (tactical?.replacementBoots ?? 0),
      chunkWarning: chunkWarning && runs.get(chunkWarning.run.state.manifest.id) === chunkWarning.run &&
        !chunkWarning.run.state.results.has(chunkWarning.index) ? chunkWarning.message : undefined,
      slots: rates().map((rate, slot) => ({
        rate: rate / 1000,
        status: busySlots.has(slot) ? "Running" : timer ? "Ready" : "Booting",
      })),
    }),
  };
}
