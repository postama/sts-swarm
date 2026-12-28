import { otpControlVm, otpEvalId, otpRoundId, otpWireMessage } from "./otp_bridge.mjs";
import { spawn } from "node:child_process";
import { chmod, mkdir, readFile, rm, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { parseArgs } from "node:util";
import { gzipSync } from "node:zlib";
import { inviteLifetimeMs, roomAdmission, signInvite } from "../signaling/invite.mjs";
import { attachRelay } from "../signaling/local.mjs";
import { roomName } from "../signaling/room.mjs";
import { sha256 } from "./blobs.mjs";
import { addCampaignAnalytics, encodeCampaignExperience, encodeCampaignRollup } from "./campaign_experience.mjs";
import { campaignSchemaFor, freshCampaignModel } from "./campaign_model.mjs";
import { waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";
import { signAdmin, toHex } from "./protocol.mjs";
import initWasm, { run_campaign, warmup_catalog } from "./rust_wasm/spire_wasm.js";

const { values: options } = parseArgs({
  options: {
    "skip-build": { type: "boolean", default: true },
    dir: { type: "string", default: "/tmp/spire-research-review" },
    chrome: { type: "string" },
    room: { type: "string", default: "research-review" },
  },
});

const SPIRE_BIN = join(import.meta.dirname, "../bin/spire");
const WASM_PATH = join(import.meta.dirname, "rust_wasm/spire_wasm_bg.wasm");

function runSpire(args) {
  return new Promise((resolve, reject) => {
    const child = spawn(process.execPath, [SPIRE_BIN, ...args], {
      env: process.env,
      stdio: ["ignore", "pipe", "pipe"],
    });
    let stdout = "";
    let stderr = "";
    child.stdout.on("data", (chunk) => { stdout += chunk.toString("utf8"); });
    child.stderr.on("data", (chunk) => { stderr += chunk.toString("utf8"); });
    child.on("error", reject);
    child.on("close", (code) => {
      let json = null;
      try { json = JSON.parse(stdout.trim()); } catch {}
      resolve({ code, stdout, stderr, json });
    });
  });
}

function assertOk(res, label) {
  if (res.code !== 0 || !res.json?.ok) {
    throw new Error(`${label} failed (code=${res.code}): ${res.stderr || res.stdout}`);
  }
  return res.json;
}

const workDir = options.dir;
await rm(workDir, { recursive: true, force: true });
await mkdir(workDir, { recursive: true, mode: 0o700 });

const stateDir = join(workDir, "live-state");
const archiveDir = join(workDir, "archive");
const inviteFile = join(workDir, "invite.tok");
const configFile = join(workDir, "observer.json");
const inputFile = join(workDir, "investigation-input.json");

const assets = await loadSwarmAssets(Boolean(options["skip-build"]));
assets.set("/test-local-store.mjs", {
  raw: await readFile(new URL("./local_store.mjs", import.meta.url)),
  type: "text/javascript",
});
const { engine_version: engineVersion } = JSON.parse(assets.get("/engine-version.json").raw.toString("utf8"));

const wasmBytes = await readFile(WASM_PATH);
await initWasm({ module_or_path: wasmBytes });
warmup_catalog();

const keys = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
const pin = toHex(await crypto.subtle.exportKey("raw", keys.publicKey));
const schema = campaignSchemaFor({ width: 16, layers: 1, heads: 2 });
const model1Bytes = new Uint8Array(freshCampaignModel(17, schema));
const model2Bytes = new Uint8Array(freshCampaignModel(31, schema));
const model1Digest = await sha256(model1Bytes);
const model2Digest = await sha256(model2Bytes);

const rollup1 = { version: 1, by_character: Object.create(null) };
addCampaignAnalytics(rollup1, {
  summary: { count: 1, wins: 0, losses: 1, truncated: 0, total_floors: 4 },
  analytics: {
    character: "ironclad",
    cards: { BGStrike: [1, 1, 0, 0] },
    relics: ["BurningBlood"],
    campfire: [1, 0],
    elites: [1, 0],
    shops: [0, 0],
    killed_by: "JawWorm",
  },
});
const rollup1Bytes = new Uint8Array(encodeCampaignRollup(rollup1));
const rollup1Digest = await sha256(rollup1Bytes);

const rollup2 = { version: 1, by_character: Object.create(null) };
addCampaignAnalytics(rollup2, {
  summary: { count: 1, wins: 0, losses: 1, truncated: 0, total_floors: 6 },
  analytics: {
    character: "ironclad",
    cards: { BGDefend: [1, 1, 0, 0] },
    relics: ["BurningBlood"],
    campfire: [0, 1],
    elites: [1, 1],
    shops: [1, 0],
    killed_by: "GremlinNob",
  },
});
const rollup2Bytes = new Uint8Array(encodeCampaignRollup(rollup2));
const rollup2Digest = await sha256(rollup2Bytes);

const blobs = [
  { digest: rollup1Digest, base64: rollup1Bytes.toBase64() },
  { digest: rollup2Digest, base64: rollup2Bytes.toBase64() },
];

async function generateRealEpisode(seed, modelBytes, evaluation) {
  const result = JSON.parse(run_campaign(JSON.stringify({
    seed,
    simulations: 2,
    ascension: 0,
    evaluation,
    character: "all",
    width: 16,
    layers: 1,
    heads: 2,
  }), modelBytes));
  const gzipped = new Uint8Array(gzipSync(Buffer.from(result.raw, "utf8")));
  return { episodeBase64: gzipped.toBase64(), summary: result.summary };
}

async function packEpisodeBlob(manifest, chunkIndex, episodeBase64) {
  const bytes = encodeCampaignExperience(manifest, chunkIndex, episodeBase64);
  const digest = await sha256(bytes);
  return { digest, base64: bytes.toBase64() };
}

const seriesId = "series-act1-review";
const evalSeeds = [3000, 3001, 3002, 3003];
const common = {
  workload: "campaign_self_play",
  character: "all",
  ascension: 0,
  simulations: 2,
  width: 16,
  heads: 2,
  layers: 1,
  learning_rate: 0.003,
  chunk_size: 1,
  eval_runs: evalSeeds.length,
  eval_start_seed: 3000,
  strategic_replay_rounds: 1,
  tactical_replay_rounds: 3,
  engine_version: engineVersion,
};

const train1Ep = await generateRealEpisode(100, model1Bytes, false);
const eval1Eps = [];
const eval2Eps = [];
for (const seed of evalSeeds) {
  eval1Eps.push({ seed, ...(await generateRealEpisode(seed, model1Bytes, true)) });
  eval2Eps.push({ seed, ...(await generateRealEpisode(seed, model2Bytes, true)) });
}
eval1Eps[2].summary = { ...eval1Eps[2].summary, wins: 0, losses: 0, truncated: 1 };
eval2Eps[2].summary = { ...eval2Eps[2].summary, wins: 0, losses: 1, truncated: 0 };

const train1Manifest = await signAdmin(otpControlVm, "manifest", {
  ...common,
  series_id: seriesId,
  label: "act1-review",
  id: await otpRoundId(seriesId, 1),
  round: 1,
  rounds: 2,
  phase: "train",
  start_seed: 100,
  chunk_count: 1,
  model_revision: model1Digest,
  created_at: 1_700_000_001_000,
}, options.room, keys.privateKey);
const train1Blob = await packEpisodeBlob(train1Manifest, 0, train1Ep.episodeBase64);
blobs.push(train1Blob);
const train1Result = await otpWireMessage("result", {
  manifest_id: train1Manifest.id,
  chunk_index: 0,
  peer_id: "fixture-pub",
  digest: train1Blob.digest,
  summary: train1Ep.summary,
});
const train1Report = await signAdmin(otpControlVm, "training", {
  manifest_id: train1Manifest.id,
  model_revision: model2Digest,
  initial_loss: 1.3,
  epochs: [[1.2, 0.3], [1.1, 0.25], [1.0, 0.2]],
  examples: 20,
  optimizer_steps: 4,
  completed_at: 1_700_000_001_500,
  strategic_initial_loss: 0.4,
  strategic_epochs: [[0.3, 0.1], [0.28, 0.09], [0.25, 0.08]],
  strategic_examples: 10,
  strategic_optimizer_steps: 2,
  analytics_revision: rollup1Digest,
}, options.room, keys.privateKey);

const eval1Manifest = await signAdmin(otpControlVm, "manifest", {
  ...common,
  series_id: seriesId,
  label: "act1-review",
  id: await otpEvalId(seriesId, 1),
  round: 1,
  rounds: 2,
  phase: "eval",
  start_seed: 3000,
  chunk_count: evalSeeds.length,
  model_revision: model1Digest,
  created_at: 1_700_000_002_000,
}, options.room, keys.privateKey);
const eval1Results = [];
for (let i = 0; i < eval1Eps.length; i += 1) {
  const blob = await packEpisodeBlob(eval1Manifest, i, eval1Eps[i].episodeBase64);
  if (eval1Eps[i].seed !== 3001) blobs.push(blob);
  eval1Results.push(await otpWireMessage("result", {
    manifest_id: eval1Manifest.id,
    chunk_index: i,
    peer_id: "fixture-pub",
    digest: blob.digest,
    summary: eval1Eps[i].summary,
  }));
}

const train2Manifest = await signAdmin(otpControlVm, "manifest", {
  ...common,
  series_id: seriesId,
  label: "act1-review",
  id: await otpRoundId(seriesId, 2),
  round: 2,
  rounds: 2,
  phase: "train",
  start_seed: 101,
  chunk_count: 1,
  model_revision: model2Digest,
  created_at: 1_700_000_003_000,
}, options.room, keys.privateKey);
const train2Result = await otpWireMessage("result", {
  manifest_id: train2Manifest.id,
  chunk_index: 0,
  peer_id: "fixture-pub",
  digest: train1Blob.digest,
  summary: train1Ep.summary,
});
const train2Report = await signAdmin(otpControlVm, "training", {
  manifest_id: train2Manifest.id,
  model_revision: model2Digest,
  initial_loss: 1.0,
  epochs: [[0.95, 0.22], [0.9, 0.2], [0.85, 0.18]],
  examples: 20,
  optimizer_steps: 4,
  completed_at: 1_700_000_003_500,
  strategic_initial_loss: 0.3,
  strategic_epochs: [[0.25, 0.07], [0.22, 0.06], [0.19, 0.05]],
  strategic_examples: 10,
  strategic_optimizer_steps: 2,
  analytics_revision: rollup2Digest,
}, options.room, keys.privateKey);

const eval2Manifest = await signAdmin(otpControlVm, "manifest", {
  ...common,
  series_id: seriesId,
  label: "act1-review",
  id: await otpEvalId(seriesId, 2),
  round: 2,
  rounds: 2,
  phase: "eval",
  start_seed: 3000,
  chunk_count: evalSeeds.length,
  model_revision: model2Digest,
  created_at: 1_700_000_004_000,
}, options.room, keys.privateKey);
const eval2Results = [];
for (let i = 0; i < eval2Eps.length; i += 1) {
  const blob = await packEpisodeBlob(eval2Manifest, i, eval2Eps[i].episodeBase64);
  if (eval2Eps[i].seed !== 3001) blobs.push(blob);
  eval2Results.push(await otpWireMessage("result", {
    manifest_id: eval2Manifest.id,
    chunk_index: i,
    peer_id: "fixture-pub",
    digest: blob.digest,
    summary: eval2Eps[i].summary,
  }));
}

const messages = [
  train1Manifest,
  train1Result,
  train1Report,
  eval1Manifest,
  ...eval1Results,
  train2Manifest,
  train2Result,
  train2Report,
  eval2Manifest,
  ...eval2Results,
];

const validInvite = await signInvite({ room: options.room, exp: Date.now() + inviteLifetimeMs }, keys.privateKey);
const service = await serve(assets, {
  port: 0,
  attach: (server) => attachRelay(server, { adminKey: pin }),
  handleRequest: async (request, response) => {
    const url = new URL(request.url, "http://127.0.0.1");
    const room = roomName(url.pathname);
    if (!room) return false;
    const denied = await roomAdmission(url, room, pin, request.headers.upgrade);
    if (!denied) return false;
    response.writeHead(denied.status, Object.fromEntries(denied.headers.entries()));
    response.end(await denied.text());
    return true;
  },
});

await writeFile(inviteFile, `${validInvite}\n`, { mode: 0o600 });
await chmod(inviteFile, 0o600);
await writeFile(configFile, JSON.stringify({
  origin: service.origin,
  room: options.room,
  admin: pin,
  engineVersion,
  inviteFile,
  ...(options.chrome ? { chrome: options.chrome } : {}),
}, null, 2), { mode: 0o600 });

try {
  await withChrome(options.chrome, async (devtools) => {
    const { browserContextId } = await devtools.call("Target.createBrowserContext");
    const pubUrl = new URL("/control.html", service.origin);
    pubUrl.searchParams.set("room", options.room);
    pubUrl.searchParams.set("admin", pin);
    pubUrl.searchParams.set("invite", validInvite);

    const publisher = await devtools.open(pubUrl.href, `(async () => {
      const { LocalStore } = await import("/test-local-store.mjs");
      const store = new LocalStore(${JSON.stringify({ room: options.room, publicHex: pin, engineVersion })});
      await store.persist(${JSON.stringify(messages)});
      for (const b of ${JSON.stringify(blobs)}) {
        await store.putBlob(Uint8Array.fromBase64(b.base64));
      }
    })()`, { browserContextId });

    await waitFor(
      () => devtools.evaluate(publisher.sessionId, "swarmStatus().joined && swarmStatus().experiments.length === 4"),
      "fixture publisher joins relay",
    );

    assertOk(await runSpire(["swarm", "start", "--config", configFile, "--state-dir", stateDir, "--json"]), "swarm start");
    await waitFor(async () => {
      const st = await runSpire(["swarm", "status", "--state-dir", stateDir, "--json"]);
      return st.code === 0 && st.json?.coverage?.trackedManifests === 4 && st.json?.connection?.readyPeerCount >= 1;
    }, "observer daemon sync", 30_000);

    await writeFile(inputFile, JSON.stringify({
      id: "inv-act1-review",
      title: "Act 1 Round 1 -> Round 2 paired evaluation review",
      hypothesis: "Round 2 training changes Act 1 combat floor progression compared to Round 1 baseline under identical held-out seeds.",
      controls: "Matched held-out seeds 3000..3003, Ascension 0, simulations=2, 16x1x2 architecture.",
      primaryMetric: "Paired held-out mean floor delta (comparison - baseline) with 95% Student-t CI",
      workloadBudget: { maxRounds: 2, maxRunsPerRound: 5, maxTotalRuns: 10 },
      configuration: { learningRate: 0.003, simulations: 2, width: 16, layers: 1, heads: 2 },
      expectedScope: { room: options.room, admin: pin, engineVersion },
    }, null, 2), "utf8");

    assertOk(await runSpire(["research", "create", "--input", inputFile, "--archive-dir", archiveDir, "--json"]), "research create");
    const cmp = assertOk(await runSpire([
      "research", "capture", "inv-act1-review", "compare", seriesId, "1", "2",
      "--label", "r1-vs-r2-heldout", "--state-dir", stateDir, "--archive-dir", archiveDir, "--json",
    ]), "capture compare");
    const beh = assertOk(await runSpire([
      "research", "capture", "inv-act1-review", "behavior", seriesId,
      "--from-round", "1", "--to-round", "2", "--label", "r1-r2-training-behavior",
      "--state-dir", stateDir, "--archive-dir", archiveDir, "--json",
    ]), "capture behavior");
    const repAvail = assertOk(await runSpire([
      "research", "capture", "inv-act1-review", "replay", seriesId, "2",
      "--seed", "3000", "--phase", "eval", "--window-size", "10",
      "--label", "seed-3000-window", "--state-dir", stateDir, "--archive-dir", archiveDir, "--json",
    ]), "capture replay available");
    const repMiss = assertOk(await runSpire([
      "research", "capture", "inv-act1-review", "replay", seriesId, "2",
      "--seed", "3001", "--phase", "eval", "--timeout-ms", "4000",
      "--label", "seed-3001-missing", "--state-dir", stateDir, "--archive-dir", archiveDir, "--json",
    ]), "capture replay missing");
    assertOk(await runSpire([
      "research", "update", "inv-act1-review",
      "--status", "completed",
      "--observation", "Archived R1->R2 paired comparison (4 matched seeds, 1 baseline capped), training rollups, seed 3000 opening decision window, and unavailable seed 3001 recording.",
      "--conclusion", "Paired comparison is reproducible offline from archived manifests and chunk summaries; seed 3000 window is preserved while seed 3001 is unavailable and cannot support trajectory claims.",
      "--next-question", "Does scaling held-out eval_runs to 32 narrow the 95% CI around the mean floor delta?",
      "--archive-dir", archiveDir, "--json",
    ]), "research update");

    assertOk(await runSpire(["swarm", "stop", "--state-dir", stateDir, "--json"]), "swarm stop");
    await devtools.close(publisher).catch(() => {});
    await devtools.call("Target.disposeBrowserContext", { browserContextId }).catch(() => {});

    // Remove disposable live daemon state/profile and credentials so ONLY the offline archive remains!
    await rm(stateDir, { recursive: true, force: true });
    await rm(inviteFile, { force: true });
    await rm(configFile, { force: true });

    console.log(JSON.stringify({
      ready: true,
      liveCacheRemoved: true,
      archiveDir,
      investigationId: "inv-act1-review",
      seriesId,
      engineVersion,
      evidenceIds: {
        compare: cmp.reference.evidenceId,
        behavior: beh.reference.evidenceId,
        replayAvailable: repAvail.reference.evidenceId,
        replayMissing: repMiss.reference.evidenceId,
      },
      commands: {
        list: `./swarm/bin/spire research list --archive-dir ${archiveDir} --json`,
        show: `./swarm/bin/spire research show inv-act1-review --archive-dir ${archiveDir} --json`,
        reproduce: `./swarm/bin/spire research reproduce inv-act1-review --archive-dir ${archiveDir} --json`,
        showReplayAvailable: `./swarm/bin/spire research show inv-act1-review --evidence-id ${repAvail.reference.evidenceId} --archive-dir ${archiveDir} --json`,
        showReplayMissing: `./swarm/bin/spire research show inv-act1-review --evidence-id ${repMiss.reference.evidenceId} --archive-dir ${archiveDir} --json`,
      },
    }, null, 2));
  });
} finally {
  await runSpire(["swarm", "stop", "--state-dir", stateDir, "--json"]).catch(() => {});
  for (const socket of service.relay.clients) socket.terminate();
  service.relay.close();
  service.server.closeAllConnections();
  await new Promise((resolve) => service.server.close(() => resolve()));
}
