import { rollingThroughput } from "./rolling_throughput.js";

export function createCompute({
  count, peerId, runs, room, controlVm, localStore, expectedEngineVersion, acceptResult, onChange, onError,
}) {
  // Keep compute worker module outside the UI bundle so it loads its versioned WASM assets directly.
  const tacticalUrl = "/tactical_experience.mjs";
  let tactical;
  let engineVersion;
  let ready = false;
  let closed = false;
  let unsubscribe;
  const busySlots = new Map();
  const notifiedModels = new Set();
  let lastPeerKey = null;
  let chunkWarning;
  const { complete, rates } = rollingThroughput(count);

  function handleOtpEvent(payload) {
    if (closed || !payload || typeof payload !== "object") return;
    if (payload.event === "slot_start") {
      const { slot, manifest_id: manifestId, chunk_index: index } = payload;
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
      if (message.type === "claim") {
        const run = runs.get(message.manifest_id);
        if (run) {
          run.state.claim(message, Date.now());
          run.claimsIssued++;
        }
        room()?.broadcast(message);
        onChange();
      } else if (message.type === "result") {
        void acceptResult(message).then(() => {
          if (closed) return;
          room()?.broadcast(message);
          room()?.publishPresence();
          onChange();
        }).catch(onError);
      }
    }
  }

  async function boot() {
    if (!controlVm) throw new Error("Popcorn control VM is required for compute.");
    const [experience, metaResponse] = await Promise.all([
      import(/* @vite-ignore */ tacticalUrl),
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
    await controlVm.controlCall(["scheduler_start", peerId, engineVersion, count], { timeoutMs: 10_000 });
    if (closed) {
      unsubscribe?.();
      await controlVm.controlCall(["scheduler_stop"]).catch(() => {});
      return;
    }
    ready = true;
    schedule();
    return engineVersion;
  }

  function close() {
    closed = true;
    ready = false;
    unsubscribe?.();
    unsubscribe = undefined;
    busySlots.clear();
    if (controlVm) void controlVm.controlCall(["scheduler_stop"]).catch(() => {});
    tactical?.close();
  }

  function schedule() {
    if (closed || !ready || !room() || room().applyingSync) return;
    const remotePeers = room().computePeers().map(({ peerId: id }) => id).sort();
    const peerKey = remotePeers.join(",");
    let woke = false;
    if (peerKey !== lastPeerKey) {
      lastPeerKey = peerKey;
      void controlVm.controlCast(["scheduler_update_peers", remotePeers]);
      woke = true;
    }
    for (const [id, run] of runs) {
      const reissueRev = run.state.lifecycle.reissue_chunks?.length ? run.state.lifecycle.revision : 0;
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
    try {
      const { bytes, summary } = await tactical.run(slot, manifest, index, run.modelBytes);
      if (!current()) return;
      const digest = await localStore.putBlob(bytes);
      if (!current()) return;
      complete(slot, summary.count);
      run.executed.push(index);
      if (chunkWarning?.run === run && chunkWarning.index === index) chunkWarning = undefined;
      busySlots.delete(slot);
      void controlVm.controlCast(["scheduler_slot_complete", slot, id, index, digest, summary]);
      onChange();
    } catch (reason) {
      busySlots.delete(slot);
      if (current()) {
        chunkWarning = { run, index, message: `Chunk ${index + 1} of ${id} will retry: ${reason.message}` };
        console.warn(chunkWarning.message, reason);
        void controlVm.controlCast(["scheduler_slot_failed", slot, id, index, String(reason.message ?? reason)]);
        onChange();
      }
    }
  }

  return {
    boot, close, schedule, rates, count,
    renewLeases: (nowMs = Date.now()) => controlVm.controlCall(["scheduler_renew_leases", nowMs]),
    status: () => ({
      replacementBoots: tactical?.replacementBoots ?? 0,
      chunkWarning: chunkWarning && runs.get(chunkWarning.run.state.manifest.id) === chunkWarning.run &&
        !chunkWarning.run.state.results.has(chunkWarning.index) ? chunkWarning.message : undefined,
      slots: rates().map((rate, slot) => ({
        rate: rate / 1000,
        status: busySlots.has(slot) ? "Running" : ready ? "Ready" : "Booting",
        manifestId: busySlots.get(slot)?.run.state.manifest.id,
      })),
    }),
  };
}
