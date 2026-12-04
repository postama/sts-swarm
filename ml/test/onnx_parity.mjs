import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { join } from "node:path";
import { createTacticalModel } from "../../swarm/web/model_runtime.mjs";

const bundle = process.argv[2];
const read = (name) => readFile(join(bundle, name));
const [bytes, schema, fixtures] = await Promise.all([
  read("model.onnx"),
  read("schema.json").then(JSON.parse),
  read("parity_fixtures.json").then(JSON.parse),
]);
const runtime = await createTacticalModel(new Uint8Array(bytes), schema, "wasm");

try {
  const error = { policy: 0, value: 0 };
  for (const fixture of [...fixtures.frames, fixtures.batch]) {
    const { predictions } = await runtime.predict(fixture.inputs);
    assert.equal(predictions.length, fixture.policy.length);
    for (const [i, prediction] of predictions.entries()) {
      for (const key of Object.keys(error)) {
        assert.equal(prediction[key].length, fixture[key][i].length);
        for (const [j, actual] of prediction[key].entries()) {
          assert(Number.isFinite(actual));
          error[key] = Math.max(error[key], Math.abs(actual - fixture[key][i][j]));
        }
      }
    }
  }
  console.log(JSON.stringify(error));
  assert(Math.max(...Object.values(error)) < 1e-4, "ONNX policy/value parity");
} finally {
  await runtime.close();
}
