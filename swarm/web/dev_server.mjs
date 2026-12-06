import { join, resolve } from "node:path";
import { parseArgs } from "node:util";
import { attachRelay } from "../signaling/local.mjs";
import { localDurability } from "../signaling/storage_local.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";

const { values: options } = parseArgs({
  options: {
    "skip-build": { type: "boolean" },
    host: { type: "string", default: "127.0.0.1" },
    port: { type: "string", default: "0" },
  },
});

const files = await loadSwarmAssets(options["skip-build"]);
const store = resolve(process.env.SWARM_STORE_DIR ?? join(import.meta.dirname, "../.swarm-store"));
const { origin } = await serve(files, {
  host: options.host,
  port: Number(options.port),
  attach: attachRelay,
  handleRequest: localDurability(store),
});
console.log(`Swarm control available at ${origin}/control.html`);
