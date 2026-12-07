import { sha256 } from "./blobs.mjs";
import { campaignSchemaFor } from "./campaign_model.mjs";
import { defaultArchitecture } from "./tactical_schema.mjs";
import { createWorker } from "./worker_pool.mjs";

export function assembleCampaign(seed, slices) {
  const { summary, analytics, progress, progress_values, pending } = slices.at(-1);
  const decisions = slices.flatMap(({ strategic }) => strategic);
  const tactical = slices.map(({ tactical }) => tactical.slice(1, -1)).filter(Boolean);
  const dictionary = slices.map(({ dictionary }) => dictionary.slice(1, -1)).filter(Boolean);
  if (pending !== null) tactical.push(pending);

  // Keep the BEAM's JSON spelling for frames and floats so model audit hashes
  // the exact same episode bytes as uninterrupted self-play.
  const strategic = summary.truncated
    ? decisions.map(([, selected]) => selected)
    : decisions.map(([row, , before], index) => {
      const done = index === decisions.length - 1;
      const after = done ? progress : decisions[index + 1][2];
      const step = progress_values[Math.min(after - before, progress_values.length - 1)];
      const win = progress_values[done && summary.wins ? progress_values.length - 1 : 0];
      return `${row.slice(0, -1)},${step},${win},${done}]`;
    });
  const stats = JSON.stringify(Object.fromEntries(Object.entries(summary).sort(([a], [b]) => a < b ? -1 : 1)));
  return `[${seed},${stats},[${strategic.join(",")}],[${tactical.join(",")}],[${dictionary.join(",")}],${analytics}]`;
}

// Resume the exact engine and search RNGs on a fresh VM. Completed records
// and settled audit floors live in JS between slices.
export async function runCampaign(seed, simulations, {
  digest = "", signal, onFloor, schema = campaignSchemaFor(defaultArchitecture), ascension = 0, evaluation = false, character = "all",
} = {}) {
  const slices = [];
  const floors = [];
  let checkpoint = "";
  do {
    signal?.throwIfAborted();
    const { vm, diagnostics } = await createWorker();
    const terminate = () => vm.deinit();
    signal?.addEventListener("abort", terminate, { once: true });
    try {
      signal?.throwIfAborted();
      await vm.boot();
      await vm.call("spire_swarm_worker", ["tactical_configure", JSON.stringify(schema)]);
      const segment = JSON.parse(await vm.call("spire_swarm_worker",
        ["campaign_segment", seed, simulations, checkpoint, Boolean(digest), ascension, evaluation, character], { timeoutMs: 180_000 }));
      const { checkpoint: next, floors: settled = [], ...records } = segment;
      checkpoint = next;
      slices.push(records);
      if (digest) {
        for (const floor of records.trace?.floors ?? settled) {
          floors.push(floor);
          if (!signal?.aborted) onFloor?.(floor);
        }
      }
    } catch (error) {
      signal?.throwIfAborted();
      throw new Error(`Self-play seed ${seed}: ${error}${diagnostics()}`, { cause: error });
    } finally {
      signal?.removeEventListener("abort", terminate);
      vm.deinit();
    }
  } while (checkpoint);

  const raw = assembleCampaign(seed, slices);
  const { summary, trace } = slices.at(-1);
  if (digest) {
    const actual = await sha256(new TextEncoder().encode(raw));
    signal?.throwIfAborted();
    if (actual !== digest) return { trace: { error: "Replay did not match the recorded campaign experience." } };
    return { trace: { ...trace, floors } };
  }
  const gzip = new Blob([raw]).stream().pipeThrough(new CompressionStream("gzip"));
  const bytes = new Uint8Array(await new Response(gzip).arrayBuffer());
  signal?.throwIfAborted();
  return { episode: bytes.toBase64(), summary };
}
