import { createArrayTacticalModel, readWeights } from "./tactical_trainer.mjs";
import { tacticalSchema } from "./tactical_schema.mjs";

const magic = 0x32575453; // STW2
const headerBytes = 28;

export function encodeBrowserModel(weights, optimizer, schema = tacticalSchema) {
  const bytes = new ArrayBuffer(headerBytes + weights.byteLength * 3);
  const header = new DataView(bytes);
  header.setUint32(0, magic, true);
  header.setUint32(4, 0, true);
  for (const [i, dimension] of dimensions(schema).entries()) header.setUint32(8 + 4 * i, dimension, true);
  header.setUint32(24, optimizer?.step ?? 0, true);
  const values = new Float32Array(bytes, headerBytes);
  values.set(weights);
  if (optimizer) {
    values.set(optimizer.first, weights.length);
    values.set(optimizer.second, 2 * weights.length);
  }
  return bytes;
}

function dimensions(schema) {
  return [schema.width, schema.heads, schema.layers, schema.vocab_size];
}

export function decodeBrowserModel(bytes, schema) {
  const buffer = bytes instanceof ArrayBuffer ? bytes : new Uint8Array(bytes).buffer;
  const header = new DataView(buffer);
  if (buffer.byteLength < headerBytes || header.getUint32(0, true) !== magic ||
      header.getUint32(4, true) !== 0 || (buffer.byteLength - headerBytes) % 12 !== 0 ||
      dimensions(schema).some((dimension, i) => header.getUint32(8 + 4 * i, true) !== dimension)) {
    throw new Error("Invalid browser Tactical model");
  }
  const length = (buffer.byteLength - headerBytes) / 3;
  const weights = readWeights(buffer.slice(headerBytes, headerBytes + length), schema);
  const first = new Float32Array(buffer.slice(headerBytes + length, headerBytes + length * 2));
  const second = new Float32Array(buffer.slice(headerBytes + length * 2));
  if (!first.every(Number.isFinite) || !second.every((value) => Number.isFinite(value) && value >= 0)) {
    throw new Error("Invalid browser Tactical Adam state");
  }
  return { weights, optimizer: { step: header.getUint32(24, true), first, second } };
}

export function createBrowserPredictor(bytes, schema = tacticalSchema) {
  const { weights } = decodeBrowserModel(bytes, schema);
  const model = createArrayTacticalModel(weights, schema);
  return (packed) => JSON.stringify(model.predict(packed, true));
}
