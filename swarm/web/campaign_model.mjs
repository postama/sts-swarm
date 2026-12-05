import { decodeBrowserModel, encodeBrowserModel } from "./browser_model.mjs";
import { strategicSchema } from "./strategic_schema.mjs";
import { tacticalSchema } from "./tactical_schema.mjs";
import { createArrayTacticalModel, freshWeights, TacticalTrainer } from "./tactical_trainer.mjs";
import { frameInputs } from "./experience_inputs.mjs";

const magic = 0x31435753; // SWC1
const headerBytes = 8;

export function encodeCampaignModel(strategic, tactical) {
  const bytes = new ArrayBuffer(headerBytes + strategic.byteLength + tactical.byteLength);
  const header = new DataView(bytes);
  header.setUint32(0, magic, true);
  header.setUint32(4, strategic.byteLength, true);
  new Uint8Array(bytes, headerBytes, strategic.byteLength).set(new Uint8Array(strategic));
  new Uint8Array(bytes, headerBytes + strategic.byteLength).set(new Uint8Array(tactical));
  return bytes;
}

export function decodeCampaignModel(bytes) {
  const raw = bytes instanceof ArrayBuffer ? new Uint8Array(bytes) : bytes;
  if (raw.byteLength < headerBytes) throw new Error("Invalid campaign model");
  const header = new DataView(raw.buffer, raw.byteOffset, raw.byteLength);
  const split = headerBytes + header.getUint32(4, true);
  if (header.getUint32(0, true) !== magic || split >= raw.byteLength) throw new Error("Invalid campaign model");
  return {
    strategic: decodeBrowserModel(raw.subarray(headerBytes, split), strategicSchema),
    tactical: decodeBrowserModel(raw.subarray(split), tacticalSchema),
  };
}

export function freshCampaignModel(seed) {
  return encodeCampaignModel(
    encodeBrowserModel(freshWeights(strategicSchema, seed)),
    encodeBrowserModel(freshWeights(tacticalSchema, seed ^ 0x7e1268a5)),
  );
}

export function configureCampaignPredictor(bytes) {
  const { strategic, tactical } = decodeCampaignModel(bytes);
  const run = new TacticalTrainer(strategicSchema, strategic.weights);
  const combat = createArrayTacticalModel(tactical.weights, tacticalSchema);
  globalThis.spireStrategicPredict = (frame) => {
    const start = performance.now();
    const inputs = frameInputs(JSON.parse(frame), strategicSchema);
    const ready = performance.now();
    const { predictions } = run.forward(inputs);
    return JSON.stringify({ predictions, inferenceMs: performance.now() - ready, encodingMs: ready - start });
  };
  globalThis.spireTacticalPredict = (packed) => JSON.stringify(combat.predict(packed, true));
}
