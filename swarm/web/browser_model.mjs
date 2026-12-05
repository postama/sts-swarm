import { createArrayTacticalModel, readWeights } from "./tactical_trainer.mjs";
import { tacticalSchema } from "./tactical_schema.mjs";

const magic = 0x31575453; // STW1
const headerBytes = 8;

export function encodeBrowserModel(weights, optimizer) {
  const bytes = new ArrayBuffer(headerBytes + weights.byteLength * 3);
  const header = new DataView(bytes);
  header.setUint32(0, magic, true);
  header.setUint32(4, optimizer?.step ?? 0, true);
  const values = new Float32Array(bytes, headerBytes);
  values.set(weights);
  if (optimizer) {
    values.set(optimizer.first, weights.length);
    values.set(optimizer.second, 2 * weights.length);
  }
  return bytes;
}

export function decodeBrowserModel(bytes, schema) {
  const buffer = bytes instanceof ArrayBuffer ? bytes : bytes.slice().buffer;
  const header = new DataView(buffer);
  if (header.getUint32(0, true) !== magic || (buffer.byteLength - headerBytes) % 12 !== 0) {
    throw new Error("Invalid browser Tactical model");
  }
  const length = (buffer.byteLength - headerBytes) / 3;
  const weights = readWeights(buffer.slice(headerBytes, headerBytes + length), schema);
  const first = new Float32Array(buffer.slice(headerBytes + length, headerBytes + length * 2));
  const second = new Float32Array(buffer.slice(headerBytes + length * 2));
  if (!first.every(Number.isFinite) || !second.every((value) => Number.isFinite(value) && value >= 0)) {
    throw new Error("Invalid browser Tactical Adam state");
  }
  return { weights, optimizer: { step: header.getUint32(4, true), first, second } };
}

export function createBrowserPredictor(bytes) {
  const { weights } = decodeBrowserModel(bytes, tacticalSchema);
  const model = createArrayTacticalModel(weights, tacticalSchema);
  return (packed) => JSON.stringify(model.predict(packed, true));
}
