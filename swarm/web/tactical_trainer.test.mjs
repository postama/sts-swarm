import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { test } from "node:test";
import { decodeBrowserModel, encodeBrowserModel } from "./browser_model.mjs";
import { tacticalSchema, tacticalSchemaFor } from "./tactical_schema.mjs";
import { createArrayTacticalModel, freshWeights, readWeights, TacticalTrainer } from "./tactical_trainer.mjs";
import { prepareTestInputs } from "./test/trainer_inputs.mjs";

const bundle = new URL("../test/fixtures/tactical_exla/", import.meta.url);
const [schema, fixture, bytes] = await Promise.all([
  readFile(new URL("schema.json", bundle), "utf8").then(JSON.parse),
  readFile(new URL("parity_fixtures.json", bundle), "utf8").then(JSON.parse),
  readFile(new URL("weights.bin", bundle)),
]);
const inputs = prepareTestInputs(fixture[fixture.adam.inputs_from].inputs, schema);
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
  assert.equal(schema.reference_compiler, "exla");
  assert(tacticalSchema.vocab_size > schema.vocab_size);
  for (const [key, index] of Object.entries(schema.vocabulary)) {
    assert.equal(tacticalSchema.vocabulary[key], index, key);
  }
  for (const key of ["version", "width", "heads", "layers", "scales", "search", "inputs", "outputs"]) {
    assert.deepEqual(tacticalSchema[key], schema[key], key);
  }
  assert.deepEqual(tacticalSchema.weights.slice(1), schema.weights.slice(1));
  const runtime = createArrayTacticalModel(readWeights(bytes, schema), schema);
  const errors = [];
  for (const expected of [...fixture.frames, fixture.batch]) {
    const tensors = prepareTestInputs(expected.inputs, schema);
    const order = [
      "tokens", "token_owners", "entity_owners", "entity_fields",
      "entity_mask", "actor_entity_idx", "actor_mask", "action_owners", "action_scalars",
      "actor_deltas", "actor_affected", "legal_mask", "joinIndices",
    ];
    const header = Uint32Array.of(0x32495453, tensors.batch, tensors.entities, tensors.actions,
      tensors.actors, tensors.token_owners.length, tensors.joinIndices.length / 4);
    const numbers = [];
    for (let offset = 0; offset < tensors.token_numbers.length; offset += 21) {
      const tail = Math.round(tensors.token_numbers[offset + 2] * 16);
      numbers.push(Buffer.from(tensors.token_numbers.subarray(offset, offset + 5 + tail).slice().buffer));
    }
    const packed = Buffer.concat([Buffer.from(header.buffer),
      ...order.map((name) => Buffer.from(tensors[name].buffer)), ...numbers]).toString("base64");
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
  const lossError = Math.abs(before.loss - fixture.adam.pre_loss);
  assert(lossError < 1e-4);
  const nativeGradient = readWeights(Buffer.from(fixture.adam.gradient, "base64"), schema);
  let gradError = 0;
  for (const [i, value] of trainer.gradient.entries()) {
    gradError = Math.max(gradError, Math.abs(value - nativeGradient[i]));
  }
  assert(gradError < 1e-4, String(gradError));
  trainer.step();
  const nativeUpdated = readWeights(Buffer.from(fixture.adam.post_weights, "base64"), schema);
  const optimizerOnly = bundled();
  optimizerOnly.gradient.set(nativeGradient);
  optimizerOnly.step();
  const adamError = Math.max(...optimizerOnly.weights.map((value, i) => Math.abs(value - nativeUpdated[i])));
  assert(adamError < 1e-4, String(adamError));
  const after = trainer.forward(inputs, labels);
  const updatedLossError = Math.abs(after.loss - fixture.adam.post_loss);
  assert(updatedLossError < 1e-4);
  const errors = compare(after.predictions, fixture.adam);
  assert.equal(trainer.optimizer.step, 1);
  assert(trainer.optimizer.second.some((value) => value > 0));
  t.diagnostic(`loss error ${lossError}, gradient ${gradError}, Adam weights ${adamError}, updated loss ${updatedLossError}, updated predictions ${Math.max(...errors)}`);
});

test("fresh policy is uniform over legal actions and its kernel learns on the first step", () => {
  const trainer = new TacticalTrainer(schema, freshWeights(schema, 41));
  const { predictions } = trainer.forward(inputs, labels, true);
  for (const [frame, { policy }] of predictions.entries()) {
    const count = inputs.legal_mask.slice(frame * inputs.actions, (frame + 1) * inputs.actions)
      .reduce((sum, legal) => sum + legal, 0);
    const legal = policy.filter((probability) => probability > 0);
    assert.equal(legal.length, count);
    assert(legal.every((probability) => probability === Math.fround(1 / count)));
  }
  assert(trainer.layers.policy_logits.kernelGrad.some((gradient) => gradient !== 0));
});

test("seeded fresh training is deterministic and reduces loss over four epochs", (t) => {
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
  assert(first.losses.at(-1) < first.losses[0]);
  t.diagnostic(`losses ${first.losses.map((loss) => loss.toFixed(6)).join(" → ")}`);
});


test("STW2 binds the schema dimensions and retains the optimizer", () => {
  const model = bundled();
  model.forward(inputs, labels, true);
  model.step();
  const bytes = encodeBrowserModel(model.weights, model.optimizer, schema);
  const header = new DataView(bytes);
  assert.deepEqual(Array.from({ length: 7 }, (_, i) => header.getUint32(4 * i, true)),
    [0x32575453, 0, schema.width, schema.heads, schema.layers, schema.vocab_size, 1]);
  assert.deepEqual(decodeBrowserModel(bytes, schema), { weights: model.weights, optimizer: model.optimizer });
  for (const key of ["width", "heads", "layers", "vocab_size"]) {
    assert.throws(() => decodeBrowserModel(bytes, { ...schema, [key]: schema[key] + 1 }));
  }
});


test("the same trainer and container accept width 32 and two board blocks", () => {
  const wide = tacticalSchemaFor({ width: 32, heads: 4, layers: 2 });
  const data = freshWeights(wide, 41);
  const decoded = decodeBrowserModel(encodeBrowserModel(data, undefined, wide), wide);
  assert.deepEqual(decoded.weights, data);
  const model = new TacticalTrainer(wide, decoded.weights, decoded.optimizer, 0.001);
  const { loss } = model.forward(inputs, labels, true);
  assert(Number.isFinite(loss));
  assert(model.layers.board_2_attention_norm.gammaGrad.some((value) => value !== 0));
  const index = model.gradient.findIndex((value) => Math.abs(value) > 0.001);
  const gradient = model.gradient[index];
  model.step();
  assert(Math.abs(model.weights[index] - (data[index] - 0.001 * gradient / (Math.abs(gradient) + 1e-8))) < 1e-7);
  const trained = decodeBrowserModel(encodeBrowserModel(model.weights, model.optimizer, wide), wide);
  assert.equal(trained.optimizer.step, 1);
  assert.deepEqual(trained.weights, model.weights);
});

test("Adam moments receive the globally clipped minibatch gradient", () => {
  const model = bundled();
  model.layers.mechanics_tags.kernelGrad[0] = 60;
  model.layers.policy_logits.kernelGrad[0] = 80;
  model.step(0.5);
  const { first, second } = model.optimizer;
  const norm = Math.sqrt(first.reduce((sum, moment) => sum + (moment / 0.1) ** 2, 0));
  assert(Math.abs(norm - 5) < 1e-6);
  const indices = Array.from(first.keys()).filter((i) => first[i] !== 0);
  assert.deepEqual(indices.map((i) => Math.round(second[i] * 1000)), [9, 16]);
});

test("non-finite input or output leaves the Adam step uncommitted", () => {
  for (const corrupt of [
    (model) => { model.gradient[model.gradient.length - 1] = NaN; },
    (model) => { model.weights[model.weights.length - 1] = Infinity; },
    (model) => { model.learningRate = Number.MAX_VALUE; },
  ]) {
    const model = bundled();
    model.gradient[0] = 1;
    corrupt(model);
    const before = structuredClone({ weights: model.weights, optimizer: model.optimizer });
    assert.throws(() => model.step(), /Non-finite/);
    assert.deepEqual({ weights: model.weights, optimizer: model.optimizer }, before);
  }
});
