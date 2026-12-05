import { tacticalSchema } from "./tactical_schema.mjs";
import { createWorker } from "./worker_pool.mjs";

// WASM BEAM retains allocator carriers across successive campaign steps.
// Resume the exact local engine, search RNGs, and collectors on a fresh VM.
export async function runCampaign(seed, simulations, digest = "", signal) {
  let checkpoint = "";
  do {
    signal?.throwIfAborted();
    const { vm, diagnostics } = await createWorker();
    const terminate = () => vm.deinit();
    signal?.addEventListener("abort", terminate, { once: true });
    try {
      await vm.boot();
      await vm.call("spire_swarm_worker", ["tactical_configure", JSON.stringify(tacticalSchema)]);
      const segment = JSON.parse(await vm.call("spire_swarm_worker",
        ["campaign_segment", seed, simulations, checkpoint, digest], { timeoutMs: 180_000 }));
      checkpoint = segment.checkpoint;
      if (!checkpoint) return segment;
    } catch (error) {
      throw new Error(`Self-play seed ${seed}: ${error}${diagnostics()}`, { cause: error });
    } finally {
      signal?.removeEventListener("abort", terminate);
      vm.deinit();
    }
  } while (checkpoint);
}
