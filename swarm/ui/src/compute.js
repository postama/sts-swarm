import { rollingThroughput } from "./rolling_throughput.js";
import { sha256 } from "../../web/blobs.mjs";

// Keep the worker outside the UI bundle so it loads its versioned WASM assets directly.
const tacticalUrl = "/tactical_experience.mjs";
const loadTacticalExperience = () => import(/* @vite-ignore */ tacticalUrl);
const resultKey = ({ manifest_id, chunk_index, digest }) => JSON.stringify([manifest_id, chunk_index, digest]);

export function createCompute({
  count, peerId, runs, room, controlVm, localStore, peerBlobs, expectedEngineVersion, flushResults, onChange, onError,
  loadExperience = loadTacticalExperience,
}) {
  let tactical;
  let engineVersion;
  let ready = false;
  let closed = false;
  let draining = false;
  let schedulerStart;
  let schedulerDrain;
  let unsubscribe;
  const busySlots = new Map();
  const pendingPublishes = new Set();
  const notifiedModels = new Set();
  let lastPeerKey = null;
  let chunkWarning;
  const { complete, rates } = rollingThroughput(count);

  function handleOtpEvent(payload) {
    if (closed || !payload || typeof payload !== "object") return;
    if (payload.event === "slot_start") {
      const { slot, manifest_id: manifestId, chunk_index: index, input_digest: inputDigest } = payload;
      if (inputDigest) {
        const scope = peerBlobs.openTransient(manifestId);
        busySlots.set(slot, { manifestId, scope });
        onChange();
        void executeGradient(slot, manifestId, inputDigest, scope);
        return;
      }
      const run = runs.get(manifestId);
      if (!run || !run.modelBytes) {
        void controlVm.controlCast(["scheduler_slot_failed", slot, manifestId, index, "model_unavailable"]);
        return;
      }
      busySlots.set(slot, { run, index });
      onChange();
      void execute(slot, run, index);
    } else if (payload.event === "scheduler_broadcast") {
      const message = payload.message;
      if (!message) return;
      if (message.type === "claim" || message.type === "gradient_result") {
        room()?.broadcast(message);
        onChange();
      } else if (message.type === "result") {
        void publishResult(message).catch(onError);
      }
    }
  }

  async function executeGradient(slot, id, inputDigest, scope) {
    const { signal } = scope;
    try {
      const input = await peerBlobs.get(inputDigest, { signal, kind: "gradient" });
      signal.throwIfAborted();
      const gradientBatch = input instanceof ArrayBuffer ? input : input.slice().buffer;
      const worker = new Worker(`/engine/${engineVersion}/train_worker.mjs`, { type: "module" });
      const reply = Promise.withResolvers();
      const abort = () => reply.reject(signal.reason);
      signal.addEventListener("abort", abort, { once: true });
      let bytes;
      try {
        worker.onerror = ({ message }) => reply.reject(new Error(message));
        worker.onmessageerror = () => reply.reject(new Error("Invalid gradient worker reply"));
        worker.onmessage = ({ data }) => data.error ? reply.reject(new Error(data.error)) : reply.resolve(data.bytes);
        worker.postMessage({ gradientBatch, expectedEngineVersion: engineVersion }, [gradientBatch]);
        bytes = await reply.promise;
      } finally {
        signal.removeEventListener("abort", abort);
        worker.terminate();
      }
      const digest = await sha256(bytes);
      signal.throwIfAborted();
      scope.offer(digest, bytes);
      busySlots.delete(slot);
      const ack = await controlVm.controlCall(["scheduler_slot_complete", slot, id, 0, digest, {}]);
      if (!ack?.broadcasted) scope.close();
    } catch (reason) {
      scope.close();
      if (busySlots.get(slot)?.scope === scope) {
        busySlots.delete(slot);
        if (!closed) {
          if (!signal.aborted) console.warn("Tactical gradient worker failed", reason);
          void controlVm.controlCast(["scheduler_slot_failed", slot, id, 0, String(reason)]);
        }
      }
    } finally {
      onChange();
    }
  }

  async function publishResult(message) {
    const key = resultKey(message);
    const pending = [...pendingPublishes].find((entry) => !entry.publishing && entry.key === key);
    if (pending) pending.publishing = true;
    try {
      await flushResults();
      if (closed) return;
      const mesh = room();
      mesh?.broadcast(message);
      mesh?.publishPresence();
      await mesh?.flush();
    } finally {
      pendingPublishes.delete(pending);
      onChange();
    }
  }

  async function boot() {
    if (!controlVm) throw new Error("Popcorn control VM is required for compute.");
    const [experience, metaResponse] = await Promise.all([
      loadExperience(),
      fetch("/engine-version.json", { cache: "no-store" }),
    ]);
    if (closed) return;
    if (!metaResponse.ok) throw new Error(`Engine version metadata returned HTTP ${metaResponse.status}`);
    const meta = await metaResponse.json();
    if (meta?.engine_version !== expectedEngineVersion || !/^[a-f0-9]{64}$/.test(meta?.rust_wasm_sha256 ?? "")) {
      throw new Error("Worker engine differs from the deployment");
    }
    tactical = new experience.TacticalExperience({
      engineVersion: expectedEngineVersion,
      expectedWasmSha256: meta.rust_wasm_sha256,
    });
    const attested = await tactical.attest();
    if (closed) return;
    if (attested?.engineVersion !== expectedEngineVersion || attested?.wasmSha256 !== meta.rust_wasm_sha256) {
      throw new Error("Worker engine differs from the deployment");
    }
    engineVersion = attested.engineVersion;
    unsubscribe = controlVm.onEvent(handleOtpEvent);
    schedulerStart = controlVm.controlCall(["scheduler_start", peerId, engineVersion, count], { timeoutMs: 10_000 });
    await schedulerStart;
    if (closed) {
      unsubscribe?.();
      await controlVm.controlCall(["scheduler_stop"]).catch(() => {});
      return;
    }
    if (draining) await drain();
    ready = true;
    schedule();
    return engineVersion;
  }

  async function drain() {
    draining = true;
    if (schedulerStart) {
      schedulerDrain ??= schedulerStart.then(() =>
        controlVm.controlCall(["scheduler_drain"], { timeoutMs: 5_000 }));
      await schedulerDrain;
    }
    onChange();
  }

  function close() {
    closed = true;
    ready = false;
    unsubscribe?.();
    unsubscribe = undefined;
    for (const job of busySlots.values()) job.scope?.close();
    busySlots.clear();
    if (controlVm) void controlVm.controlCall(["scheduler_stop"]).catch(() => {});
    tactical?.close();
  }

  function schedule() {
    if (closed || draining || !ready || !room() || room().applyingSync) return;
    const remotePeers = room().computePeers().map(({ peerId: id }) => id).sort();
    const peerKey = remotePeers.join(",");
    let woke = false;
    if (peerKey !== lastPeerKey) {
      lastPeerKey = peerKey;
      void controlVm.controlCast(["scheduler_update_peers", remotePeers]);
      woke = true;
    }
    for (const [id, run] of runs) {
      const reissueRev = run.state.reissueChunks?.length ? run.state.lifecycle.revision : 0;
      const modelKey = `${id}:${reissueRev}`;
      if (run.modelBytes && !notifiedModels.has(modelKey)) {
        notifiedModels.add(modelKey);
        void controlVm.controlCast(["scheduler_model_ready", id, Date.now()]);
        woke = true;
      }
    }
    if (!woke && busySlots.size < count) {
      void controlVm.controlCast(["scheduler_wake"]);
    }
  }

  async function execute(slot, run, index) {
    const manifest = run.state.manifest;
    const { id } = manifest;
    const current = () => !closed && runs.get(id) === run;
    let pending;
    try {
      const { bytes, summary } = await tactical.run(slot, manifest, index, run.modelBytes);
      if (!current()) return;
      const digest = await localStore.putBlob(bytes);
      if (!current()) return;
      complete(slot, summary.count);
      run.executed.push(index);
      if (chunkWarning?.run === run && chunkWarning.index === index) chunkWarning = undefined;
      pending = { key: resultKey({ manifest_id: id, chunk_index: index, digest }), publishing: false };
      pendingPublishes.add(pending);
      busySlots.delete(slot);
      const ack = await controlVm.controlCall(["scheduler_slot_complete", slot, id, index, digest, summary]);
      if (!ack?.broadcasted) {
        pendingPublishes.delete(pending);
        onChange();
      }
    } catch (reason) {
      if (!pending) busySlots.delete(slot);
      else if (!pending.publishing) pendingPublishes.delete(pending);
      if (current()) {
        const outcome = draining ? "failed" : "will retry";
        const message = `Chunk ${index + 1} of ${id} ${outcome}: ${reason.message}`;
        chunkWarning = { run, index, message };
        console.warn(chunkWarning.message, reason);
        if (!pending) {
          void controlVm.controlCast(["scheduler_slot_failed", slot, id, index, String(reason.message ?? reason)]);
        }
        onChange();
      }
    }
  }

  return {
    boot, close, drain, schedule, rates, count,
    isDrained: () => busySlots.size === 0 && pendingPublishes.size === 0,
    renewLeases: (nowMs = Date.now()) => controlVm.controlCall(["scheduler_renew_leases", nowMs]),
    status: () => ({
      draining,
      inFlightJobs: busySlots.size + pendingPublishes.size,
      replacementBoots: tactical?.replacementBoots ?? 0,
      chunkWarning: chunkWarning && runs.get(chunkWarning.run.state.manifest.id) === chunkWarning.run &&
        !chunkWarning.run.state.results.has(chunkWarning.index) ? chunkWarning.message : undefined,
      slots: rates().map((rate, slot) => ({
        rate: rate / 1000,
        status: busySlots.has(slot) ? "Running" : draining ? "Draining" : ready ? "Ready" : "Booting",
        manifestId: busySlots.get(slot)?.run?.state.manifest.id ?? busySlots.get(slot)?.manifestId,
      })),
    }),
  };
}
