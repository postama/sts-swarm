import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { test } from "node:test";
import { gunzipSync } from "node:zlib";
import { createSharedDictionary, materializeFrame, packFrame } from "./experience_inputs.mjs";
import { strategicSchema } from "./strategic_schema.mjs";
import { computeGAE, StrategicTrainer } from "./strategic_trainer.mjs";
import { readWeights } from "./tactical_trainer.mjs";
import { prepareTestInputs } from "./test/trainer_inputs.mjs";

const fixture = JSON.parse(gunzipSync(await readFile(new URL(
  "../test/fixtures/strategic_exla/parity.json.gz", import.meta.url))));
const { vocabulary, vocab_size, weights } = fixture;
const schema = { ...strategicSchema, vocabulary, vocab_size, weights };
const inputs = prepareTestInputs(fixture.inputs, schema);
const trainer = () => new StrategicTrainer(schema, readWeights(Buffer.from(fixture.weight_data, "base64"), schema));

const threshold = 1e-4;

function compactInputs(compact) {
  const shared = createSharedDictionary(schema);
  const packed = packFrame(compact, shared.forInlineTokens());
  return materializeFrame(packed, shared.seal());
}

function predictionError(actual, expected) {
  return Math.max(...actual.flatMap((row, i) => ["policy", "value"].flatMap((key) => {
    assert.equal(row[key].length, expected[i][key].length);
    return row[key].map((v, j) => Math.abs(v - expected[i][key][j]));
  })));
}

test("Strategic PPO inference, loss, gradients and Adam agree with CPU EXLA", (t) => {
  assert.equal(fixture.reference_compiler, "exla");
  assert(strategicSchema.vocab_size > vocab_size);
  for (const [key, index] of Object.entries(vocabulary)) {
    assert.equal(strategicSchema.vocabulary[key], index, key);
  }
  assert.deepEqual(strategicSchema.weights.slice(1), weights.slice(1));
  for (const name of ["width", "heads", "layers", "version"]) {
    assert.equal(strategicSchema[name], fixture[name], name);
  }
  assert.deepEqual(new Set(fixture.frames.map(({ act }) => act)), new Set(["exordium", "city", "beyond"]));
  const learner = trainer();
  const before = learner.forward(inputs, fixture.labels, true);
  const forwardError = predictionError(before.predictions, fixture.before);
  const lossError = Math.abs(before.loss - fixture.pre_loss);
  const nativeGradient = readWeights(Buffer.from(fixture.gradient, "base64"), schema);
  const gradientError = Math.max(...learner.gradient.map((v, i) => Math.abs(v - nativeGradient[i])));

  learner.step();
  const updated = learner.forward(inputs, fixture.labels);
  const nativeUpdated = readWeights(Buffer.from(fixture.post_weights, "base64"), schema);
  const optimizerOnly = trainer();
  optimizerOnly.gradient.set(nativeGradient);
  optimizerOnly.step();
  const adamError = Math.max(...optimizerOnly.weights.map((value, i) => Math.abs(value - nativeUpdated[i])));
  const updatedPredictionError = predictionError(updated.predictions, fixture.after);
  const updatedLossError = Math.abs(updated.loss - fixture.post_loss);
  for (const error of [forwardError, lossError, gradientError, adamError, updatedLossError, updatedPredictionError]) {
    assert(error < threshold, String(error));
  }
  t.diagnostic(`forward ${forwardError}, loss ${lossError}, gradient ${gradientError}, Adam weights ${adamError}, updated loss ${updatedLossError}, updated predictions ${updatedPredictionError}`);
});

test("the compact worker frames preserve all six native predictions", (t) => {
  const learner = trainer();
  const predictions = fixture.frames.map(({ compact }) =>
    learner.forward(compactInputs(compact)).predictions[0]);
  const error = Math.max(predictionError(predictions, fixture.before),
    predictionError(predictions, fixture.frames.map(({ before }) => before)));
  assert(error < threshold, String(error));
  t.diagnostic(`compact forward ${error}`);
});

test("Strategic PPO gradients match central finite differences across every parameter tensor", (t) => {
  const learner = trainer();
  learner.forward(inputs, fixture.labels, true);
  const epsilon = 0.0005;
  let largest = 0;
  for (const { name } of schema.weights) {
    const [layer, parameter] = name.split(".");
    const values = learner.layers[layer][parameter];
    const gradients = learner.layers[layer][parameter + "Grad"];
    const indices = Array.from(gradients.keys()).sort((a, b) => Math.abs(gradients[b]) - Math.abs(gradients[a]));
    for (const i of indices.slice(0, 2)) {
      const original = values[i];
      values[i] = original + epsilon;
      const upper = values[i];
      const plus = learner.forward(inputs, fixture.labels).loss;
      values[i] = original - epsilon;
      const lower = values[i];
      const minus = learner.forward(inputs, fixture.labels).loss;
      values[i] = original;
      const error = Math.abs((plus - minus) / (upper - lower) - gradients[i]);
      largest = Math.max(largest, error);
      assert(error < 3e-4, `${name}[${i}]: ${error}`);
    }
  }
  t.diagnostic(`finite differences ${largest}`);
});

test("GAE matches native undiscounted targets across terminal boundaries", () => {
  const { rows, values, targets } = fixture.gae;
  for (const [i, actual] of computeGAE(rows, values).entries()) {
    const expected = targets[i];
    assert.equal(actual.done, expected.done);
    assert(Math.abs(actual.advantage - expected.advantage) < 1e-12);
    assert(actual.value.every((value, j) => Math.abs(value - expected.value[j]) < 1e-12));
  }
  const menu = { step_progress: 0, step_win: 0, done: false };
  const clear = { ...menu, step_progress: 0.5, done: true };
  const [first] = computeGAE([menu, menu, clear], Array.from({ length: 3 }, () => [0, 0]));
  assert(Math.abs(first.value[0] - 0.5 * 0.95 ** 2) < 1e-12);
});

test("Strategic epochs merge a singleton tail into the preceding minibatch", () => {
  const learner = trainer();
  const examples = fixture.frames.slice(0, 5).map(({ compact }, i) => {
    const inputs = compactInputs(compact);
    return { inputs, selected: 0, behavior: 1 / inputs.actions, value: [0.5, 0], advantage: i };
  });
  const scales = [];
  const step = learner.step.bind(learner);
  learner.step = (scale) => {
    scales.push(scale);
    step(scale);
  };

  assert(Number.isFinite(learner.epoch(examples, 101, 2)));
  assert.deepEqual(scales, [1 / 2, 1 / 3]);
  assert.equal(learner.optimizer.step, 2);
});

test("PPO caps the negative-advantage surrogate at tiny behavior probability", () => {
  const learner = trainer();
  const labels = fixture.labels.map((label, i) => {
    const row = label.slice();
    row[inputs.actions] = i === 0 ? 1e-8 : 0.5;
    row[inputs.actions + 3] = i === 0 ? -1 : 1;
    return row;
  });
  const { loss } = learner.forward(inputs, labels, true);
  assert(Number.isFinite(loss) && loss > 0 && loss < 10, loss);
  assert(learner.gradient.every((value) => Number.isFinite(value) && Math.abs(value) < 10));

  const kernel = learner.layers.policy_logits.kernel;
  const original = kernel[0];
  kernel[0] = original + 0.001;
  const upper = kernel[0], plus = learner.forward(inputs, labels).loss;
  kernel[0] = original - 0.001;
  const lower = kernel[0], minus = learner.forward(inputs, labels).loss;
  const numerical = (plus - minus) / (upper - lower);
  assert(Math.abs(numerical - learner.layers.policy_logits.kernelGrad[0]) < 1e-4);
});
