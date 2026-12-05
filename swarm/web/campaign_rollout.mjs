import { strategicSchema } from "./strategic_schema.mjs";
import { tacticalSchema } from "./tactical_schema.mjs";
import { createWorker } from "./worker_pool.mjs";

export function watchCampaignFloors(vm, signal, onFloor) {
  return onFloor && vm.onEvent(({ replayFloor }) => {
    if (replayFloor !== undefined && !signal.aborted) onFloor(JSON.parse(replayFloor));
  });
}

// WASM BEAM retains allocator carriers across successive campaign steps.
// Resume the exact local engine, search RNGs, and collectors on a fresh VM.
export async function runCampaign(seed, simulations, digest = "", signal, onFloor) {
  let checkpoint = "";
  do {
    signal?.throwIfAborted();
    const { vm, diagnostics } = await createWorker();
    const terminate = () => vm.deinit();
    signal?.addEventListener("abort", terminate, { once: true });
    const unsubscribe = watchCampaignFloors(vm, signal, onFloor);
    try {
      signal?.throwIfAborted();
      await vm.boot();
      await vm.call("spire_swarm_worker", ["tactical_configure", JSON.stringify({ ...tacticalSchema, strategic: strategicSchema })]);
      const segment = JSON.parse(await vm.call("spire_swarm_worker",
        ["campaign_segment", seed, simulations, checkpoint, digest], { timeoutMs: 180_000 }));
      checkpoint = segment.checkpoint;
      if (!checkpoint) return segment;
    } catch (error) {
      signal?.throwIfAborted();
      throw new Error(`Self-play seed ${seed}: ${error}${diagnostics()}`, { cause: error });
    } finally {
      unsubscribe?.();
      signal?.removeEventListener("abort", terminate);
      vm.deinit();
    }
  } while (checkpoint);
}
