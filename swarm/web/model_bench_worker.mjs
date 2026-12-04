import { Popcorn, schedulers } from "./out/index.mjs";
import { createTacticalModel } from "./model_runtime.mjs";

const timings = [0, 4, 8];
const threshold = 1e-4;
const repeats = 20;

self.onmessage = async ({ data }) => {
  try {
    self.postMessage({ result: await benchmark(data) });
  } catch (error) {
    self.postMessage({ error: error.stack ?? String(error) });
  }
};

async function read(path) {
  const response = await fetch(path);
  if (!response.ok) throw new Error(`${path}: HTTP ${response.status}`);
  return response;
}

async function benchmark({ limit, webgpu }) {
  const [bytes, schema, fixtures] = await Promise.all([
    read("/model.onnx").then((r) => r.arrayBuffer()),
    read("/schema.json").then((r) => r.json()),
    read("/parity_fixtures.json").then((r) => r.json()),
  ]);
  const wasm = await measure(bytes, schema, fixtures, "wasm", limit);
  const gpu = webgpu ? await measure(bytes, schema, fixtures, "webgpu", limit) : null;
  return { checkpoint: schema.checkpoint_sha256, wasm, webgpu: gpu };
}

async function measure(bytes, schema, fixtures, requested, limit) {
  const model = await createTacticalModel(bytes, schema, requested);
  globalThis.spireTacticalPredict = async (packed) => JSON.stringify(await model.predict(packed, true));

  try {
    const direct = errors();
    for (const fixture of [...fixtures.frames, fixtures.batch]) {
      compare((await model.predict(fixture.inputs)).predictions, fixture, direct);
    }
    verify(direct);

    if (model.provider !== requested) {
      return { provider: model.provider, fallback: model.fallback, direct };
    }

    const micro = await microbenchmark(model, fixtures);
    const bridge = errors();
    await withVm(schema, async (vm) => {
      for (const fixture of fixtures.frames) {
        compare(await predictFrames(vm, [fixture]), fixture, bridge);
      }
      compare(await predictFrames(vm, fixtures.frames), fixtures.batch, bridge);
    });
    verify(bridge);

    const scenarios = [];
    for (const simulations of timings) {
      for (const fixture of fixtures.frames) {
        const result = await withVm(schema, async (vm) => {
          const replay = JSON.stringify(replayCase(fixture));
          const started = performance.now();
          const json = await vm.call("spire_swarm_worker", ["tactical_run", replay, simulations, limit],
            { timeoutMs: 180_000 });
          const row = JSON.parse(json);
          row.outer_ms = performance.now() - started;
          return row;
        });
        scenarios.push({ character: fixture.character, encounter: fixture.encounter, simulations, ...result });
      }
    }

    const searchBatch = await withVm(schema, async (vm) => {
      const replays = JSON.stringify(fixtures.frames.map(replayCase));
      const json = await vm.call("spire_swarm_worker", ["tactical_run_batch", replays, 8, limit],
        { timeoutMs: 180_000 });
      return JSON.parse(json);
    });

    if (model.provider !== requested) {
      return { provider: model.provider, fallback: model.fallback, direct };
    }
    return { provider: model.provider, adapter: model.adapter, direct, bridge, micro, scenarios, searchBatch };
  } finally {
    delete globalThis.spireTacticalPredict;
    await model.close();
  }
}

function replayCase({ initial_combat, deck, search_seed }) {
  return { initial_combat, deck, search_seed };
}

async function withVm(schema, run) {
  let output = "";
  const record = (chunk) => { output = (output + chunk).slice(-4000); };
  const vm = new Popcorn({
    beam: { emulatorArgs: schedulers({ base: 1, dirtyCpu: 1, dirtyIo: 1 }) },
    timeoutsMs: { boot: 60_000, appStartup: 60_000 },
    onStdout: record,
    onStderr: record,
    onError: (event) => record(`\n${event.kind}: ${event.data}`),
  });

  try {
    await vm.boot();
    await vm.call("spire_swarm_worker", ["tactical_configure", JSON.stringify(schema)]);
    return await run(vm);
  } catch (error) {
    throw new Error(`${error}\n${output}`, { cause: error });
  } finally {
    vm.deinit();
  }
}

async function predictFrames(vm, frames) {
  const combats = JSON.stringify(frames.map((frame) => frame.combat));
  return JSON.parse(await vm.call("spire_swarm_worker", ["tactical_frames", combats], { timeoutMs: 60_000 }));
}

function errors() { return { policy: 0, value: 0 }; }

function compare(predictions, fixture, diff) {
  if (predictions.length !== fixture.policy.length) throw new Error("Unexpected prediction count");
  for (const key of Object.keys(diff)) {
    for (const [i, prediction] of predictions.entries()) {
      if (prediction[key].length !== fixture[key][i].length) throw new Error(`Unexpected ${key} width`);
      for (const [j, actual] of prediction[key].entries()) {
        if (!Number.isFinite(actual)) throw new Error(`Nonfinite ${key}`);
        diff[key] = Math.max(diff[key], Math.abs(actual - fixture[key][i][j]));
      }
    }
  }
}

function verify(diff) {
  if (Object.values(diff).some((value) => value >= threshold)) {
    throw new Error(`CPU EXLA parity failed: ${JSON.stringify(diff)}`);
  }
}

async function microbenchmark(model, fixtures) {
  const workloads = [
    ["single", [fixtures.frames[0].inputs]],
    ["serial-four", fixtures.frames.map((frame) => frame.inputs)],
    ["batch", [fixtures.batch.inputs]],
  ];
  const rows = [];

  for (const [mode, calls] of workloads) {
    const samples = [];
    for (let i = 0; i < repeats; i++) {
      let elapsed = 0;
      for (const inputs of calls) elapsed += (await model.predict(inputs)).inferenceMs;
      samples.push(elapsed);
    }
    const frames = calls.reduce((total, inputs) => total + inputs.legal_mask.length, 0);
    const medianMs = samples.sort((a, b) => a - b)[Math.floor(samples.length / 2)];
    rows.push({ mode, frames, median_ms: medianMs });
  }

  return rows;
}
