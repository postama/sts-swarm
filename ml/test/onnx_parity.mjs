import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { readFile } from "node:fs/promises";
import { join, resolve } from "node:path";
import { gunzipSync } from "node:zlib";

const [bundle, kind] = process.argv.slice(2);
const runtimeRoot = process.env.SPIRE_ONNX_RUNTIME ?? new URL("../../swarm/web/", import.meta.url);
const require = createRequire(typeof runtimeRoot === "string" ? resolve(runtimeRoot, "package.json") : new URL("package.json", runtimeRoot));
const ort = require("onnxruntime-web");
ort.env.wasm.numThreads = 1;

const read = (name) => readFile(join(bundle, name));
const runtime = await ort.InferenceSession.create(new Uint8Array(await read("model.onnx")), {
  executionProviders: ["wasm"],
});

const strategic = kind === "strategic";
const references = strategic
  ? await read("parity.json.gz").then((bytes) => {
    const fixture = JSON.parse(gunzipSync(bytes));
    return [{ inputs: fixture.inputs, policy: fixture.before.map(({ policy }) => policy),
      value: fixture.before.map(({ value }) => value) }];
  })
  : await read("parity_fixtures.json").then((bytes) => {
    const { frames, batch } = JSON.parse(bytes);
    return [...frames, batch];
  });

function shape(values) {
  return Array.isArray(values) ? [values.length, ...shape(values[0])] : [];
}

try {
  const errors = { policy: 0, value: 0 };
  for (const fixture of references) {
    const inputs = Object.fromEntries(Object.entries(fixture.inputs).map(([name, array]) => {
      const index = ["tokens", "token_owners", "entity_owners", "action_owners", "actor_entity_idx"].includes(name);
      const data = (index ? Int32Array : Float32Array).from(array.flat(Infinity));
      return [name, new ort.Tensor(index ? "int32" : "float32", data, shape(array))];
    }));
    const output = await runtime.run(inputs);
    const logits = output.policy_logits;
    const value = output[strategic ? "run_value" : "combat_value"];
    for (const [i, policy] of fixture.policy.entries()) {
      const row = logits.data.subarray(i * logits.dims[1], i * logits.dims[1] + policy.length);
      const max = Math.max(...row);
      const weights = Array.from(row, (score) => Math.exp(score - max));
      const total = weights.reduce((a, b) => a + b);
      for (const [j, weight] of weights.entries()) {
        errors.policy = Math.max(errors.policy, Math.abs(weight / total - policy[j]));
      }
      for (let j = 0; j < 2; j++) {
        errors.value = Math.max(errors.value, Math.abs(value.data[i * 2 + j] - fixture.value[i][j]));
      }
    }
  }
  console.log(JSON.stringify(errors));
  assert(Math.max(...Object.values(errors)) < 1e-4, "ONNX policy/value parity");
} finally {
  await runtime.release();
}
