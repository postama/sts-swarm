import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { test } from "node:test";
import { tacticalSchema as schema } from "./tactical_schema.mjs";
import { createArrayTacticalModel, freshWeights, prepareInputs, readWeights, TacticalTrainer } from "./tactical_trainer.mjs";

const bundle = new URL("../test/fixtures/tactical_exla/", import.meta.url);
const [nativeSchema, fixture, bytes] = await Promise.all([
  readFile(new URL("schema.json", bundle), "utf8").then(JSON.parse),
  readFile(new URL("parity_fixtures.json", bundle), "utf8").then(JSON.parse),
  readFile(new URL("weights.bin", bundle)),
]);
const inputs = prepareInputs(fixture[fixture.adam.inputs_from].inputs, schema);
const labels = fixture.adam.labels;
const bundled = () => new TacticalTrainer(schema, readWeights(bytes, schema));

function compare(predictions, reference) {
  const errors = ["policy", "value"].map((key) => Math.max(...predictions.flatMap((row, i) => {
    assert.equal(row[key].length, reference[key][i].length);
    return row[key].map((value, j) => Math.abs(value - reference[key][i][j]));
  })));
  assert(errors.every((error) => error < 1e-4), errors.join(", "));
  return errors;
}

test("Float32 inference agrees with native EXLA for individual frames and the padded batch", async (t) => {
  assert.equal(nativeSchema.reference_compiler, "exla");
  for (const [key, value] of Object.entries(schema)) assert.deepEqual(value, nativeSchema[key], key);
  const runtime = createArrayTacticalModel(readWeights(bytes, schema), schema);
  const errors = [];
  for (const expected of [...fixture.frames, fixture.batch]) {
    const tensors = prepareInputs(expected.inputs, schema);
    const packed = Object.fromEntries(Object.entries(schema.inputs).map(([name]) => [name, {
      shape: name === "legal_mask" ? [tensors.batch, tensors.actions] : undefined,
      data: Buffer.from(tensors[name].buffer).toString("base64"),
    }]));
    errors.push(...compare((await runtime.predict(packed, true)).predictions, expected));
  }
  t.diagnostic(`maximum prediction error ${Math.max(...errors)}`);
});

test("central finite differences agree with the analytical gradient in every parameter tensor", (t) => {
  const trainer = bundled();
  trainer.forward(inputs, labels, true);
  const epsilon = 0.001;
  let worst = 0;
  for (const { name } of schema.weights) {
    const [layer, param] = name.split(".");
    const values = trainer.layers[layer][param];
    const gradients = trainer.layers[layer][param + "Grad"];
    const indices = Array.from(gradients.keys()).sort((a, b) => Math.abs(gradients[b]) - Math.abs(gradients[a]));
    for (const i of indices.slice(0, 3)) {
      const original = values[i];
      values[i] = original + epsilon;
      const upper = values[i];
      const plus = trainer.forward(inputs, labels).loss;
      values[i] = original - epsilon;
      const lower = values[i];
      const minus = trainer.forward(inputs, labels).loss;
      values[i] = original;
      const numerical = (plus - minus) / (upper - lower);
      const error = Math.abs(numerical - gradients[i]);
      worst = Math.max(worst, error);
      assert(error < 3e-4, `${name}[${i}]: ${numerical} vs ${gradients[i]}`);
    }
  }
  t.diagnostic(`maximum finite-difference error ${worst}`);
});

test("loss and predictions agree with the native EXLA Adam step", (t) => {
  const trainer = bundled();
  const before = trainer.forward(inputs, labels, true);
  assert(Math.abs(before.loss - fixture.adam.pre_loss) < 1e-4);
  trainer.step();
  const after = trainer.forward(inputs, labels);
  assert(Math.abs(after.loss - fixture.adam.post_loss) < 1e-4);
  const errors = compare(after.predictions, fixture.adam);
  assert.equal(trainer.optimizer.step, 1);
  assert(trainer.optimizer.second.some((value) => value > 0));
  t.diagnostic(`loss ${before.loss} → ${after.loss}; maximum updated prediction error ${Math.max(...errors)}`);
});

test("seeded fresh training is deterministic and strictly reduces loss across epochs", (t) => {
  function train(seed) {
    const trainer = new TacticalTrainer(schema, freshWeights(schema, seed));
    const examples = [{ inputs, labels }];
    const losses = [trainer.meanLoss(examples)];
    for (let epoch = 1; epoch <= 4; epoch++) losses.push(trainer.epoch(examples, seed + epoch));
    return { losses, weights: trainer.weights, optimizer: trainer.optimizer };
  }
  const first = train(1234);
  assert.deepEqual(first, train(1234));
  assert.notDeepEqual(first.weights, train(5678).weights);
  assert(first.losses.slice(1).every((loss, i) => loss < first.losses[i]));
  t.diagnostic(`losses ${first.losses.map((loss) => loss.toFixed(6)).join(" → ")}`);
});
