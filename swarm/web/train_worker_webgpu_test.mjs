import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { parseArgs } from "node:util";
import { campaignSchemaFor, decodeCampaignModel, freshCampaignModel } from "./campaign_model.mjs";
import { waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";

const { values: options } = parseArgs({
  options: {
    headless: { type: "boolean" },
    "skip-build": { type: "boolean" },
    chrome: { type: "string" },
  },
});
if (!options.headless) throw new Error("Run with --headless");

const files = await loadSwarmAssets(options["skip-build"]);
const { makeRoundChunks } = await import("./train_worker_fixture.mjs");
const { engine_version: engineVersion, trainer_sha256: trainerSha } = JSON.parse(files.get("/engine-version.json").raw);
const prefix = `/engine/${engineVersion}`;
const trainerPath = `${prefix}/train_worker.mjs`;
const gpuFiles = ["tactical_gpu.mjs", "tactical_gpu_program.mjs", "tactical_gpu.wgsl"];
for (const name of gpuFiles) {
  const root = files.get(`/${name}`);
  assert.deepEqual(files.get(`${prefix}/${name}`).raw, root.raw);
  assert.deepEqual(root.raw, await readFile(new URL(name, import.meta.url)));
}
files.set("/gpu-test.html", {
  type: "text/html",
  raw: Buffer.from(`<script>
    window.swarmStatus = () => ({});
    window.runFit = async (path, model, manifest, bytes, result, pin) => {
      const worker = new Worker(path, { type: "module" });
      const progress = [];
      let timeout;
      try {
        return await new Promise((resolve, reject) => {
          timeout = setTimeout(() => reject(new Error("Training worker timed out for " + path)), 60_000);
          worker.onerror = (event) => reject(new Error(event.message));
          worker.onmessage = ({ data }) => {
            if (data.epoch) progress.push(data);
            else resolve({ ...data, progress, bytes: data.bytes && new Uint8Array(data.bytes).toBase64(),
              analyticsBytes: data.analyticsBytes && new Uint8Array(data.analyticsBytes).toBase64() });
          };
          worker.postMessage({ model: Uint8Array.fromBase64(model).buffer, seed: manifest.start_seed,
            manifest, chunks: [{ manifest, bytes: Uint8Array.fromBase64(bytes), result }], expectedEngineVersion: pin });
        });
      } finally {
        clearTimeout(timeout);
        worker.terminate();
      }
    };
  </script>`),
});
files.set("/gpu-test-worker.mjs", {
  type: "text/javascript",
  raw: Buffer.from(`
    const mode = new URL(location.href).searchParams.get("mode");
    if (mode === "fallback") {
      GPU.prototype.requestAdapter = async () => ({
        info: { isFallbackAdapter: true },
        requestDevice() { throw new Error("Fallback adapter was used"); },
      });
    } else {
      let device;
      const telemetry = { dispatches: 0, created: 0, destroyed: 0, deviceDestroyed: false };
      function observe(target, key, before) {
        const original = target[key];
        target[key] = function (...args) {
          before(this, ...args);
          return original.apply(this, args);
        };
      }
      observe(GPUDevice.prototype, "createBuffer", (current) => { device = current; telemetry.created++; });
      observe(GPUDevice.prototype, "destroy", () => { telemetry.deviceDestroyed = true; });
      observe(GPUBuffer.prototype, "destroy", () => { telemetry.destroyed++; });
      if (mode === "hardware") {
        Object.defineProperty(GPUSupportedLimits.prototype, "maxComputeWorkgroupsPerDimension", { get: () => 16 });
      }
      observe(GPUComputePassEncoder.prototype, "dispatchWorkgroups", (_, x, y) => {
        telemetry.dispatches++;
        if (y > 1) telemetry.tiledDispatch = true;
      });
      if (mode === "lost") {
        observe(GPUQueue.prototype, "submit", () => { if (!telemetry.deviceDestroyed) device.destroy(); });
      } else if (mode === "uncaptured") {
        observe(GPUQueue.prototype, "submit", () => {
          device.dispatchEvent(new GPUUncapturedErrorEvent("uncapturederror", {
            error: new GPUValidationError("injected uncaptured error"),
            cancelable: true,
          }));
        });
      }
      const post = self.postMessage.bind(self);
      self.postMessage = (data, transfer) => post(data.epoch ? data : { ...data, telemetry }, transfer);
    }
    import ${JSON.stringify(trainerPath)};
  `),
});

const requests = [];
let offline = false;
const { server, origin } = await serve(files, {
  handleRequest(request, response) {
    if (!request.url.startsWith(prefix)) return false;
    requests.push(request.url);
    if (!offline) return false;
    response.destroy();
    return true;
  },
});

try {
  await withChrome(options.chrome, async (devtools) => {
    const { sessionId } = await devtools.open(`${origin}/gpu-test.html`);
    const evaluate = (code) => devtools.evaluate(sessionId, code);
    const adapter = await evaluate(`(async () => {
      const adapter = await navigator.gpu?.requestAdapter({ powerPreference: "high-performance" });
      return adapter && { fallback: adapter.info.isFallbackAdapter, vendor: adapter.info.vendor,
        architecture: adapter.info.architecture };
    })()`);
    assert.equal(adapter?.fallback, false, "Chrome must expose a hardware WebGPU adapter");
    console.log(JSON.stringify(adapter));
    await evaluate(`navigator.serviceWorker.register("/control-sw.js").then(() => true)`);
    await waitFor(() => evaluate("Boolean(navigator.serviceWorker.controller)"), "Service Worker claims the test page");
    assert.deepEqual(requests, [], "observer shell installation leaves compute assets on demand");

    async function workload(architecture, learningRate, model, round = 1) {
      const schema = campaignSchemaFor(architecture);
      const { manifest, chunks: [{ bytes, result }] } = await makeRoundChunks({
        seriesId: "live-webgpu", round, rounds: 2, startSeed: 101, count: 1, character: "ironclad",
        modelBytes: model, architecture, learningRate,
      });
      const fit = (path, pin) => evaluate(`runFit(...${JSON.stringify([
        path, new Uint8Array(model).toBase64(), manifest, bytes.toBase64(), result, pin,
      ])})`);
      return { fit, schema, manifest, bytes, result };
    }

    async function firstBatchParity(architecture, learningRate, model, manifest, bytes, result) {
      return evaluate(`(async () => {
        const prefix = ${JSON.stringify(prefix)};
        const [{ assembleCampaignExamples }, { campaignSchemaFor, decodeCampaignModel },
          { StrategicTrainer }, { TacticalTrainer, tacticalBatches }, { openTacticalGpu, TacticalGpuTrainer }] = await Promise.all([
          import(prefix + "/train_worker.mjs"), import(prefix + "/campaign_model.mjs"),
          import(prefix + "/strategic_trainer.mjs"), import(prefix + "/tactical_trainer.mjs"),
          import(prefix + "/tactical_gpu.mjs")
        ]);
        const architecture = ${JSON.stringify(architecture)};
        const learningRate = ${learningRate};
        const schema = campaignSchemaFor(architecture);
        const model = Uint8Array.fromBase64(${JSON.stringify(new Uint8Array(model).toBase64())});
        const manifest = ${JSON.stringify(manifest)};
        const chunk = { bytes: Uint8Array.fromBase64(${JSON.stringify(bytes.toBase64())}),
          manifest, result: ${JSON.stringify(result)} };
        const decoded = decodeCampaignModel(model, schema);
        const strategic = new StrategicTrainer(schema.strategic, decoded.strategic.weights, decoded.strategic.optimizer, learningRate);
        const examples = (await assembleCampaignExamples([chunk], manifest, schema, strategic)).tactical;
        const indices = tacticalBatches(examples.length, manifest.start_seed + 1, 16).next().value;
        const frames = Array.from(indices, (index) => {
          const { inputs, labels } = examples.get(index);
          return { inputs, label: labels[0] };
        });
        const cpu = new TacticalTrainer(schema, decoded.tactical.weights.slice(), structuredClone(decoded.tactical.optimizer), learningRate);
        cpu.accumulate(examples, indices);
        const cpuGradient = Array.from(cpu.gradient);
        const cpuLoss = frames.reduce((sum, frame) => sum + cpu.forward(frame.inputs, [frame.label]).loss, 0);
        const gpu = await openTacticalGpu();
        const trainer = new TacticalGpuTrainer(gpu, schema, decoded.tactical, learningRate);
        try {
          trainer.resetLoss();
          trainer.submit(frames, { training: true, step: false, loss: true });
          await trainer.sync();
          const gpuLoss = (await trainer.read("values", trainer.persistentWords - 1, 1))[0];
          const gpuGradient = Array.from(await trainer.read("grads", 0, cpuGradient.length));
          cpu.step(1 / indices.length);
          trainer.submit(frames, { training: true });
          await trainer.sync();
          const gpuState = await trainer.checkpoint();

          const saturated = new TacticalTrainer(schema, decoded.tactical.weights.slice(), structuredClone(decoded.tactical.optimizer), learningRate);
          saturated.layers.action_features.bias.set([48, -48]);
          saturated.layers.policy_logits.kernel.set([0.125, -0.125]);
          const { inputs: saturatedInputs, labels: saturatedLabels } = examples.get(0);
          const saturatedFrame = { inputs: saturatedInputs, label: saturatedLabels[0] };
          const expectedSaturated = saturated.forward(saturatedInputs, saturatedLabels).loss;
          const saturatedGpu = new TacticalGpuTrainer(gpu, schema, saturated, learningRate);
          try {
            saturatedGpu.resetLoss();
            saturatedGpu.submit([saturatedFrame], { training: false });
            await saturatedGpu.sync();
            const actualSaturated = (await saturatedGpu.read("values", saturatedGpu.persistentWords - 1, 1))[0];
            return { examples: examples.length, batch: indices.length, cpuLoss, gpuLoss, cpuGradient,
              gpuGradient, cpuWeights: Array.from(cpu.weights), gpuWeights: Array.from(gpuState.weights),
              cpuFirst: Array.from(cpu.optimizer.first), gpuFirst: Array.from(gpuState.optimizer.first),
              cpuSecond: Array.from(cpu.optimizer.second), gpuSecond: Array.from(gpuState.optimizer.second),
              cpuStep: cpu.optimizer.step, gpuStep: gpuState.optimizer.step,
              expectedSaturated, actualSaturated };
          } finally { saturatedGpu.destroy(); }
        } finally { trainer.destroy(); gpu.device.destroy(); }
      })().catch((error) => ({ error: error.stack }))`);
    }

    function closeEnough(actual, expected, label, maxAbs, relativeL2) {
      let max = 0, worst = 0, squaredError = 0, squaredReference = 0;
      for (const [i, value] of actual.entries()) {
        const error = value - expected[i];
        if (Math.abs(error) > max) {
          max = Math.abs(error);
          worst = i;
        }
        squaredError += error ** 2;
        squaredReference += expected[i] ** 2;
      }
      const relative = Math.sqrt(squaredError / Math.max(squaredReference, 1e-30));
      console.log(`${label} max abs ${max} at ${worst}, relative L2 ${relative}`);
      assert.ok(max <= maxAbs && relative <= relativeL2, label);
    }

    async function compare({ fit, schema }, gpuPath, pin, initialStep) {
      const cpu = await fit("/gpu-test-worker.mjs?mode=fallback");
      const gpu = await fit(gpuPath, pin);
      assert.equal(cpu.error, undefined);
      assert.equal(gpu.error, undefined);
      if (pin) assert.deepEqual([gpu.__pinned.trainerUrl, gpu.__pinned.engineVersion, gpu.__pinned.trainerSha256],
        [trainerPath, engineVersion, trainerSha]);
      assert.equal(gpu.optimizer_steps, initialStep + 3 * Math.ceil(cpu.examples / 16));
      assert.equal(gpu.optimizer_steps, cpu.optimizer_steps);
      assert.equal(gpu.examples, cpu.examples);
      assert.equal(gpu.analyticsBytes, cpu.analyticsBytes);
      assert.ok(gpu.strategic_examples > 0);
      assert.equal(gpu.strategic_optimizer_steps, cpu.strategic_optimizer_steps);
      assert.deepEqual(gpu.progress.map(({ brain, epoch }) => [brain, epoch]),
        cpu.progress.map(({ brain, epoch }) => [brain, epoch]));
      closeEnough([gpu.initial_loss, ...gpu.epochs.map(([loss]) => loss)],
        [cpu.initial_loss, ...cpu.epochs.map(([loss]) => loss)], "Tactical loss", 1e-4, 1e-4);

      const cpuModel = decodeCampaignModel(Uint8Array.fromBase64(cpu.bytes), schema);
      const gpuModel = decodeCampaignModel(Uint8Array.fromBase64(gpu.bytes), schema);
      assert.deepEqual(gpuModel.strategic, cpuModel.strategic);
      const a = gpuModel.tactical;
      const b = cpuModel.tactical;
      assert.equal(a.optimizer.step, b.optimizer.step);
      assert.notEqual(gpu.bytes, cpu.bytes, "hardware kernels produced the Tactical update");
      closeEnough(a.optimizer.first, b.optimizer.first, "Tactical Adam first moment", 1e-5, 1e-4);
      closeEnough(a.optimizer.second, b.optimizer.second, "Tactical Adam second moment", 3e-7, 1e-4);
      // Adam amplifies rounding noise on biases whose gradients nearly cancel.
      closeEnough(a.weights, b.weights, "Tactical weights", 0.05, 0.01);
      let offset = 0;
      for (const { name, shape } of schema.weights) {
        const end = offset + shape.reduce((size, dimension) => size * dimension, 1);
        if (!/^(mechanics_scores|board_\d+_key|policy_logits)\.bias$/.test(name)) {
          for (let i = offset; i < end; i++) {
            assert.ok(Math.abs(a.weights[i] - b.weights[i]) <= 0.001, `${name} weight ${i - offset}`);
          }
        }
        offset = end;
      }
      return { cpu, gpu };
    }

    const narrow = { width: 8, heads: 2, layers: 2 };
    const initial = await workload(narrow, 0.012, freshCampaignModel(101, campaignSchemaFor(narrow)));
    // A smaller rate keeps Adam's nearly-canceling coordinates from dominating the full-vector weight norm.
    const parity = await firstBatchParity(narrow, 0.001, freshCampaignModel(101, campaignSchemaFor(narrow)),
      initial.manifest, initial.bytes, initial.result);
    assert.equal(parity.error, undefined, parity.error);
    assert.equal(parity.cpuStep, parity.gpuStep);
    closeEnough([parity.gpuLoss], [parity.cpuLoss], "first-minibatch loss", 3e-5, 2e-4);
    closeEnough(parity.gpuGradient, parity.cpuGradient, "first-minibatch full gradient", 3e-5 * parity.batch, 2e-4);
    closeEnough(parity.gpuWeights, parity.cpuWeights, "single-step Adam weights", 0.05, 5e-4);
    closeEnough(parity.gpuFirst, parity.cpuFirst, "single-step Adam first moment", 3e-6, 1e-4);
    closeEnough(parity.gpuSecond, parity.cpuSecond, "single-step Adam second moment", 3e-7, 1e-4);
    closeEnough([parity.actualSaturated], [parity.expectedSaturated], "saturated activation loss", 3e-5, 2e-4);
    const { cpu, gpu } = await compare(initial, "/gpu-test-worker.mjs?mode=hardware", undefined, 0);
    assert.ok(gpu.telemetry.dispatches > 0);
    assert.equal(gpu.telemetry.tiledDispatch, true);
    assert.ok(gpu.telemetry.created > 0);
    assert.equal(gpu.telemetry.created, gpu.telemetry.destroyed);
    assert.equal(gpu.telemetry.deviceDestroyed, true);

    const cpuBytes = Uint8Array.fromBase64(cpu.bytes);
    const roundTrip = await evaluate(`(async () => {
      const { openTacticalGpu, TacticalGpuTrainer } = await import("${prefix}/tactical_gpu.mjs");
      const { encodeBrowserModel } = await import("${prefix}/browser_model.mjs");
      const { campaignSchemaFor, decodeCampaignModel, encodeCampaignModel } = await import("${prefix}/campaign_model.mjs");
      const schema = campaignSchemaFor(${JSON.stringify(narrow)});
      const { tactical, strategic } = decodeCampaignModel(Uint8Array.fromBase64("${cpu.bytes}"), schema);
      const gpu = await openTacticalGpu();
      const trainer = new TacticalGpuTrainer(gpu, schema, tactical, 0.012);
      try {
        const { weights, optimizer } = await trainer.checkpoint();
        return new Uint8Array(encodeCampaignModel(
          encodeBrowserModel(strategic.weights, strategic.optimizer, schema.strategic),
          encodeBrowserModel(weights, optimizer, schema),
        )).toBase64();
      } finally {
        trainer.destroy();
        gpu.device.destroy();
      }
    })()`);
    assert.equal(roundTrip, cpu.bytes, "CPU SWC2 and Adam state survive GPU upload/readback byte-for-byte");

    const resumed = await workload(narrow, 0.012, cpuBytes, 2);
    const online = await compare(resumed, trainerPath, engineVersion, cpu.optimizer_steps);
    for (const name of [...gpuFiles, "engine-version.json", "train_worker.mjs"]) {
      assert.ok(requests.includes(`${prefix}/${name}`), `loaded pinned ${name}`);
    }
    offline = true;
    try {
      const cached = await resumed.fit(trainerPath, engineVersion);
      assert.equal(cached.error, undefined);
      assert.equal(cached.bytes, online.gpu.bytes);
    } finally {
      offline = false;
    }

    for (const mode of ["lost", "uncaptured"]) {
      const failure = await initial.fit(`/gpu-test-worker.mjs?mode=${mode}`);
      assert.match(failure.error, mode === "lost"
        ? /Tactical WebGPU training failed.*(?:lost|destroyed)/i
        : /Tactical WebGPU training failed.*injected uncaptured error/);
      assert.equal(failure.bytes, undefined);
      assert.equal(failure.telemetry.deviceDestroyed, true);
      assert.equal(failure.telemetry.created, failure.telemetry.destroyed);
    }

    const wide = { width: 128, heads: 8, layers: 4 };
    await compare(await workload(wide, 0.00001, freshCampaignModel(101, campaignSchemaFor(wide))), trainerPath, engineVersion, 0);
  }, { timeoutMs: 230_000 });
} finally {
  server.close();
}
