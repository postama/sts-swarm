import { decodeBrowserModel, encodeBrowserModel } from "./browser_model.mjs";
import { strategicSchemaFor } from "./strategic_schema.mjs";
import { defaultArchitecture, tacticalSchemaFor } from "./tactical_schema.mjs";
import { createArrayTacticalModel, freshWeights } from "./tactical_trainer.mjs";

const magic = 0x32435753; // SWC2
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

export function campaignSchemaFor(architecture) {
  return { ...tacticalSchemaFor(architecture), strategic: strategicSchemaFor(architecture) };
}

const defaultSchema = campaignSchemaFor(defaultArchitecture);

export function decodeCampaignModel(bytes, schema = defaultSchema) {
  const raw = bytes instanceof ArrayBuffer ? new Uint8Array(bytes) : bytes;
  if (raw.byteLength < headerBytes) throw new Error("Invalid campaign model");
  const header = new DataView(raw.buffer, raw.byteOffset, raw.byteLength);
  const split = headerBytes + header.getUint32(4, true);
  if (header.getUint32(0, true) !== magic || split >= raw.byteLength) throw new Error("Invalid campaign model");
  return {
    strategic: decodeBrowserModel(raw.subarray(headerBytes, split), schema.strategic),
    tactical: decodeBrowserModel(raw.subarray(split), schema),
  };
}

export function freshCampaignModel(seed, schema = defaultSchema) {
  return encodeCampaignModel(
    encodeBrowserModel(freshWeights(schema.strategic, seed), undefined, schema.strategic),
    encodeBrowserModel(freshWeights(schema, seed ^ 0x7e1268a5), undefined, schema),
  );
}

export function configureCampaignPredictor(bytes, schema = defaultSchema) {
  const raw = bytes instanceof ArrayBuffer ? new Uint8Array(bytes) : bytes;
  globalThis.spireCampaignModelBytes = raw;
  const { strategic, tactical } = decodeCampaignModel(raw, schema);
  const run = createArrayTacticalModel(strategic.weights, schema.strategic);
  const combat = createArrayTacticalModel(tactical.weights, schema);
  globalThis.spireStrategicPredict = (packed) => JSON.stringify(run.predict(packed, true));
  globalThis.spireTacticalPredict = (packed) => JSON.stringify(combat.predict(packed, true));
}
