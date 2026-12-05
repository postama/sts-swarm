import { modelBundle } from "./blobs.mjs";
import { createTacticalModel } from "./model_runtime.mjs";
import { createWorker } from "./worker_pool.mjs";

let loaded;

async function load(base, revision, provider) {
  if (loaded?.revision === revision) return loaded;
  if (loaded) {
    const old = loaded;
    loaded = undefined;
    await old.model.close();
  }

  const { bytes, schema } = await modelBundle(base, revision, location.origin);
  const model = await createTacticalModel(bytes, schema, provider);
  globalThis.spireTacticalPredict = async (packed) => JSON.stringify(await model.predict(packed, true));
  loaded = { revision, schema, model };
  return loaded;
}

async function episode(seed, simulations, schema) {
  const { vm, diagnostics } = await createWorker();

  try {
    await vm.boot();
    await vm.call("spire_swarm_worker", ["tactical_configure", JSON.stringify(schema)]);
    return await vm.call("spire_swarm_worker", ["tactical_experience", seed, simulations], { timeoutMs: 180_000 });
  } catch (error) {
    throw new Error(`Tactical seed ${seed}: ${error}${diagnostics()}`, { cause: error });
  } finally {
    vm.deinit();
  }
}

function summarize(episodes) {
  const summary = {
    count: episodes.length, wins: 0, losses: 0, truncated: 0,
    hp: 0, decisions: 0, act_ii: 0, act_iii: 0,
  };

  for (const json of episodes) {
    const [, hp, decisions, outcome] = JSON.parse(json);
    summary[outcome === null ? "truncated" : outcome[0] === 1 ? "wins" : "losses"]++;
    summary.hp += hp;
    summary.decisions += decisions;
  }
  return summary;
}

self.onmessage = async ({ data: { base, manifest, index, provider } }) => {
  try {
    const { id, model_revision: revision, start_seed: seed, chunk_size: count, simulations } = manifest;
    const { schema } = await load(base, revision, provider);
    const episodes = [];
    for (let offset = 0; offset < count; offset++) {
      episodes.push(await episode(seed + index * count + offset, simulations, schema));
    }

    // Preserve the canonical numeric encodings emitted by BEAM.
    const prefix = JSON.stringify([1, id, revision, index]).slice(0, -1);
    const bytes = new TextEncoder().encode(`${prefix},[${episodes.join(",")}]]`);
    self.postMessage({ bytes, summary: summarize(episodes) }, [bytes.buffer]);
  } catch (error) {
    self.postMessage({ error: error.stack ?? String(error) });
  }
};
