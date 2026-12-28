import { otpControlVm, otpEvalId, otpRoundId, otpWireMessage } from "./otp_bridge.mjs";
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { chmod, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline";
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
    headless: { type: "boolean" },
    "skip-build": { type: "boolean" },
    chrome: { type: "string" },
  },
});
if (!options.headless) throw new Error("Run with --headless");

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
    child.stdout.on("data", (d) => { stdout += d.toString("utf8"); });
    child.stderr.on("data", (d) => { stderr += d.toString("utf8"); });
    child.once("error", reject);
    child.once("close", (code) => {
      let json = null;
      try { json = JSON.parse(stdout.trim()); } catch {}
      resolve({ code, stdout, stderr, json });
    });
  });
}

class StdioMcpClient {
  constructor(args) {
    this.child = spawn(process.execPath, [SPIRE_BIN, "mcp", "serve", ...args], {
      stdio: ["pipe", "pipe", "pipe"],
    });
    this.stderr = "";
    this.child.stderr.on("data", (d) => { this.stderr += d.toString("utf8"); });
    this.pending = new Map();
    this.nextId = 1;
    this.rl = createInterface({ input: this.child.stdout, crlfDelay: Infinity });
    this.rl.on("line", (line) => {
      if (!line.trim()) return;
      const msg = JSON.parse(line);
      const waiter = this.pending.get(msg.id);
      if (waiter) {
        this.pending.delete(msg.id);
        waiter.resolve(msg);
      }
    });
  }

  request(method, params) {
    const id = this.nextId++;
    return new Promise((resolve, reject) => {
      this.pending.set(id, { resolve, reject });
      this.child.stdin.write(`${JSON.stringify({ jsonrpc: "2.0", id, method, ...(params !== undefined ? { params } : {}) })}\n`);
    });
  }

  async init() {
    const res = await this.request("initialize", {
      protocolVersion: "2025-03-26",
      capabilities: {},
      clientInfo: { name: "parity-test", version: "1.0.0" },
    });
    assert.equal(res.result.serverInfo.name, "spire-swarm");
    this.child.stdin.write(`${JSON.stringify({ jsonrpc: "2.0", method: "notifications/initialized" })}\n`);
  }

  async callTool(name, args = {}) {
    const res = await this.request("tools/call", { name, arguments: args });
    assert.ok(res.result, `Expected tool result for ${name}, got: ${JSON.stringify(res)}`);
    return res.result;
  }

  async close() {
    this.child.stdin.end();
    await new Promise((resolve) => this.child.once("exit", resolve));
    this.rl.close();
  }
}

async function startFixtureServer(assets, pin) {
  return await serve(assets, {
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
}

async function stopFixtureServer(service) {
  if (!service) return;
  for (const socket of service.relay.clients) socket.terminate();
  service.relay.close();
  service.server.closeAllConnections();
  await new Promise((resolve) => service.server.close(() => resolve()));
}

async function generateRealEpisode(seed, modelBytes, { evaluation = true } = {}) {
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

async function buildParityFixture(room, engineVersion) {
  const wasmBytes = await readFile(WASM_PATH);
  await initWasm({ module_or_path: wasmBytes });
  warmup_catalog();

  const keys = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const pin = toHex(await crypto.subtle.exportKey("raw", keys.publicKey));
  const pkcs8 = toHex(await crypto.subtle.exportKey("pkcs8", keys.privateKey));
  const backup = { room, publicKey: pin, privateKey: pkcs8 };

  const schema = campaignSchemaFor({ width: 16, layers: 1, heads: 2 });
  const model1Bytes = new Uint8Array(freshCampaignModel(17, schema));
  const model2Bytes = new Uint8Array(freshCampaignModel(31, schema));
  const model1Digest = await sha256(model1Bytes);
  const model2Digest = await sha256(model2Bytes);

  const rollup1 = { version: 1, by_character: Object.create(null) };
  addCampaignAnalytics(rollup1, {
    summary: { count: 1, wins: 0, losses: 1, truncated: 0, total_floors: 4 },
    analytics: { character: "ironclad", cards: { BGStrike: [1, 1, 0, 0] }, relics: ["BurningBlood"], campfire: [1, 0], elites: [1, 0], shops: [0, 0], killed_by: "JawWorm" },
  });
  const rollup1Bytes = new Uint8Array(encodeCampaignRollup(rollup1));
  const rollup1Digest = await sha256(rollup1Bytes);

  const rollup2 = { version: 1, by_character: Object.create(null) };
  addCampaignAnalytics(rollup2, {
    summary: { count: 1, wins: 0, losses: 1, truncated: 0, total_floors: 6 },
    analytics: { character: "ironclad", cards: { BGDefend: [1, 1, 0, 0] }, relics: ["BurningBlood"], campfire: [0, 1], elites: [1, 1], shops: [1, 0], killed_by: "GremlinNob" },
  });
  const rollup2Bytes = new Uint8Array(encodeCampaignRollup(rollup2));
  const rollup2Digest = await sha256(rollup2Bytes);

  const blobs = [
    { digest: rollup1Digest, base64: rollup1Bytes.toBase64() },
    { digest: rollup2Digest, base64: rollup2Bytes.toBase64() },
  ];

  const seriesId = "series-mcp-parity";
  const evalSeeds = [3000, 3001, 3002, 3003]; // 3000=available, 3001=missing blob, 3002=capped, 3003=uncapped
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

  const train1Ep = await generateRealEpisode(100, model1Bytes, { evaluation: false });
  const eval1Eps = [];
  const eval2Eps = [];
  for (const seed of evalSeeds) {
    eval1Eps.push({ seed, ...(await generateRealEpisode(seed, model1Bytes, { evaluation: true })) });
    eval2Eps.push({ seed, ...(await generateRealEpisode(seed, model2Bytes, { evaluation: true })) });
  }
  eval1Eps[2].summary = { ...eval1Eps[2].summary, wins: 0, losses: 0, truncated: 1 };
  eval2Eps[2].summary = { ...eval2Eps[2].summary, wins: 0, losses: 1, truncated: 0 };

  const train1Manifest = await signAdmin(otpControlVm, "manifest", {
    ...common, series_id: seriesId, label: "parity-fixture", id: await otpRoundId(seriesId, 1),
    round: 1, rounds: 2, phase: "train", start_seed: 100, chunk_count: 1,
    model_revision: model1Digest, created_at: 1_700_000_001_000,
  }, room, keys.privateKey);
  const train1Blob = await packEpisodeBlob(train1Manifest, 0, train1Ep.episodeBase64);
  blobs.push(train1Blob);
  const train1Result = await otpWireMessage("result", {
    manifest_id: train1Manifest.id, chunk_index: 0, peer_id: "fixture-pub",
    digest: train1Blob.digest, summary: train1Ep.summary,
  });
  const train1Report = await signAdmin(otpControlVm, "training", {
    manifest_id: train1Manifest.id, model_revision: model2Digest,
    initial_loss: 1.2, epochs: [[1.1, 0.2], [1.0, 0.18], [0.95, 0.16]], examples: 20, optimizer_steps: 4,
    completed_at: 1_700_000_001_500, strategic_initial_loss: 0.4, strategic_epochs: [[0.3, 0.1], [0.28, 0.09], [0.25, 0.08]],
    strategic_examples: 10, strategic_optimizer_steps: 2, analytics_revision: rollup1Digest,
  }, room, keys.privateKey);

  const eval1Manifest = await signAdmin(otpControlVm, "manifest", {
    ...common, series_id: seriesId, label: "parity-fixture", id: await otpEvalId(seriesId, 1),
    round: 1, rounds: 2, phase: "eval", start_seed: 3000, chunk_count: evalSeeds.length,
    model_revision: model1Digest, created_at: 1_700_000_002_000,
  }, room, keys.privateKey);
  const eval1Results = [];
  for (let i = 0; i < eval1Eps.length; i += 1) {
    const blob = await packEpisodeBlob(eval1Manifest, i, eval1Eps[i].episodeBase64);
    if (eval1Eps[i].seed !== 3001) blobs.push(blob);
    eval1Results.push(await otpWireMessage("result", {
      manifest_id: eval1Manifest.id, chunk_index: i, peer_id: "fixture-pub",
      digest: blob.digest, summary: eval1Eps[i].summary,
    }));
  }

  const train2Manifest = await signAdmin(otpControlVm, "manifest", {
    ...common, series_id: seriesId, label: "parity-fixture", id: await otpRoundId(seriesId, 2),
    round: 2, rounds: 2, phase: "train", start_seed: 101, chunk_count: 1,
    model_revision: model2Digest, created_at: 1_700_000_003_000,
  }, room, keys.privateKey);
  const train2Result = await otpWireMessage("result", {
    manifest_id: train2Manifest.id, chunk_index: 0, peer_id: "fixture-pub",
    digest: train1Blob.digest, summary: train1Ep.summary,
  });
  const train2Report = await signAdmin(otpControlVm, "training", {
    manifest_id: train2Manifest.id, model_revision: model2Digest,
    initial_loss: 1.0, epochs: [[0.9, 0.18], [0.85, 0.16], [0.8, 0.15]], examples: 20, optimizer_steps: 4,
    completed_at: 1_700_000_003_500, strategic_initial_loss: 0.3, strategic_epochs: [[0.25, 0.07], [0.22, 0.06], [0.19, 0.05]],
    strategic_examples: 10, strategic_optimizer_steps: 2, analytics_revision: rollup2Digest,
  }, room, keys.privateKey);

  const eval2Manifest = await signAdmin(otpControlVm, "manifest", {
    ...common, series_id: seriesId, label: "parity-fixture", id: await otpEvalId(seriesId, 2),
    round: 2, rounds: 2, phase: "eval", start_seed: 3000, chunk_count: evalSeeds.length,
    model_revision: model2Digest, created_at: 1_700_000_004_000,
  }, room, keys.privateKey);
  const eval2Results = [];
  for (let i = 0; i < eval2Eps.length; i += 1) {
    const blob = await packEpisodeBlob(eval2Manifest, i, eval2Eps[i].episodeBase64);
    if (eval2Eps[i].seed !== 3001) blobs.push(blob);
    eval2Results.push(await otpWireMessage("result", {
      manifest_id: eval2Manifest.id, chunk_index: i, peer_id: "fixture-pub",
      digest: blob.digest, summary: eval2Eps[i].summary,
    }));
  }

  return {
    room,
    keys,
    pin,
    backup,
    seriesId,
    manifestCount: 4,
    messages: [
      train1Manifest, train1Result, train1Report,
      eval1Manifest, ...eval1Results,
      train2Manifest, train2Result, train2Report,
      eval2Manifest, ...eval2Results,
    ],
    blobs,
  };
}

async function writeJson(path, obj, mode = 0o600) {
  await writeFile(path, `${JSON.stringify(obj, null, 2)}\n`, { mode });
  await chmod(path, mode);
}

const assets = await loadSwarmAssets(options["skip-build"]);
assets.set("/test-local-store.mjs", {
  raw: await readFile(new URL("./local_store.mjs", import.meta.url)),
  type: "text/javascript",
});
const { engine_version: engineVersion } = JSON.parse(assets.get("/engine-version.json").raw.toString("utf8"));
const chromeArgs = options.chrome ? ["--chrome", options.chrome] : [];

const workDir = await mkdtemp(join(tmpdir(), "sp-mcp-par-"));
const room = "mcp-parity";
const fixture = await buildParityFixture(room, engineVersion);
const validInvite = await signInvite({ room, exp: Date.now() + inviteLifetimeMs }, fixture.keys.privateKey);
const service = await startFixtureServer(assets, fixture.pin);

const obsStateDir = join(workDir, "obs");
const ctrlStateDir = join(workDir, "ctrl");
const archiveDir = join(workDir, "archive");
const inviteFile = join(workDir, "invite.token");
const keyFile = join(workDir, "admin-key.json");
const obsConfigPath = join(workDir, "observer.json");
const ctrlConfigPath = join(workDir, "controller.json");
const previewConfigPath = join(workDir, "preview.json");
const overBudgetConfigPath = join(workDir, "overbudget.json");

try {
  await writeFile(inviteFile, `${validInvite}\n`, { mode: 0o600 });
  await chmod(inviteFile, 0o600);
  await writeJson(keyFile, fixture.backup, 0o600);

  await writeJson(obsConfigPath, {
    origin: service.origin,
    room,
    admin: fixture.pin,
    engineVersion,
    inviteFile,
  });
  await writeJson(ctrlConfigPath, {
    mode: "controller",
    origin: service.origin,
    room,
    admin: fixture.pin,
    engineVersion,
    limits: {
      maxRounds: 2,
      maxRunsPerRound: 4,
      maxTotalRuns: 8,
      maxSimulations: 2,
      maxConcurrentSeries: 1,
    },
  });

  const previewConfig = {
    launchMode: "fresh",
    initSeed: 42,
    label: "parity-preview",
    character: "ironclad",
    ascension: 0,
    rounds: 1,
    runsPerRound: 2,
    startSeed: 500,
    simulations: 2,
    learningRate: 0.003,
    width: 16,
    layers: 1,
    heads: 2,
    evalRuns: 2,
    evalStartSeed: 5000,
    strategicReplayRounds: 1,
    tacticalReplayRounds: 3,
  };
  await writeJson(previewConfigPath, previewConfig);

  const overBudgetConfig = {
    ...previewConfig,
    label: "parity-overbudget",
    rounds: 5, // exceeds maxRounds=2
  };
  await writeJson(overBudgetConfigPath, overBudgetConfig);

  const prov = await runSpire([
    "swarm", "provision-controller", "--config", ctrlConfigPath, "--key-file", keyFile,
    "--state-dir", ctrlStateDir, ...chromeArgs, "--json",
  ]);
  assert.equal(prov.code, 0, prov.stderr || prov.stdout);

  await withChrome(options.chrome, async (devtools) => {
    const { browserContextId } = await devtools.call("Target.createBrowserContext");
    const pubUrl = new URL("/control.html", service.origin);
    pubUrl.searchParams.set("room", room);
    pubUrl.searchParams.set("admin", fixture.pin);
    pubUrl.searchParams.set("invite", validInvite);

    const publisher = await devtools.open(
      pubUrl.href,
      `(async () => {
        const { LocalStore } = await import("/test-local-store.mjs");
        const store = new LocalStore(${JSON.stringify({ room, publicHex: fixture.pin, engineVersion })});
        await store.persist(${JSON.stringify(fixture.messages)});
        for (const b of ${JSON.stringify(fixture.blobs)}) {
          await store.putBlob(Uint8Array.fromBase64(b.base64));
        }
      })()`,
      { browserContextId },
    );

    await waitFor(
      () => devtools.evaluate(publisher.sessionId, `swarmStatus().joined && swarmStatus().experiments.length === ${fixture.manifestCount}`),
      "fixture publisher joins relay",
    );

    const obsStart = await runSpire(["swarm", "start", "--config", obsConfigPath, "--state-dir", obsStateDir, ...chromeArgs, "--json"]);
    assert.equal(obsStart.code, 0, obsStart.stderr || obsStart.stdout);
    const ctrlStart = await runSpire(["swarm", "start", "--config", ctrlConfigPath, "--state-dir", ctrlStateDir, ...chromeArgs, "--json"]);
    assert.equal(ctrlStart.code, 0, ctrlStart.stderr || ctrlStart.stdout);

    for (const [label, dir] of [["observer", obsStateDir], ["controller", ctrlStateDir]]) {
      await waitFor(async () => {
        const st = await runSpire(["swarm", "status", "--state-dir", dir, "--json"]);
        return st.code === 0 && st.json?.coverage?.trackedManifests === fixture.manifestCount && st.json?.connection?.readyPeerCount >= 1;
      }, `${label} daemon syncs fixture`, 30_000);
    }

    // Create investigation and capture paired comparison into archiveDir
    const invCreate = await runSpire([
      "research", "create", "--id", "inv-parity", "--title", "Parity archive",
      "--archive-dir", archiveDir, "--json",
    ]);
    assert.equal(invCreate.code, 0);
    const invCap = await runSpire([
      "research", "capture", "inv-parity", "compare", fixture.seriesId, "1", "2",
      "--state-dir", obsStateDir, "--archive-dir", archiveDir, "--json",
    ]);
    assert.equal(invCap.code, 0, invCap.stderr || invCap.stdout);

    // Start stdio MCP clients against the SAME observer & controller sockets
    const obsMcp = new StdioMcpClient(["--state-dir", obsStateDir, "--archive-dir", archiveDir]);
    const obsMcpCtrlFlag = new StdioMcpClient(["--state-dir", obsStateDir, "--archive-dir", archiveDir, "--enable-controller"]);
    const ctrlMcp = new StdioMcpClient(["--state-dir", ctrlStateDir, "--archive-dir", archiveDir, "--enable-controller"]);

    try {
      await obsMcp.init();
      await obsMcpCtrlFlag.init();
      await ctrlMcp.init();

      // 1. Compare status
      const cliStatus = await runSpire(["swarm", "status", "--state-dir", obsStateDir, "--json"]);
      const mcpStatus = await obsMcp.callTool("swarm_status");
      assert.equal(cliStatus.code, 0);
      assert.equal(mcpStatus.isError, false);
      assert.deepEqual(mcpStatus.structuredContent.scope, cliStatus.json.scope);
      assert.equal(mcpStatus.structuredContent.mode, cliStatus.json.mode);
      assert.deepEqual(mcpStatus.structuredContent.coverage, cliStatus.json.coverage);

      // 2. Compare experiments list & show
      const cliList = await runSpire(["experiments", "list", "--limit", "5", "--state-dir", obsStateDir, "--json"]);
      const mcpList = await obsMcp.callTool("experiments_list", { limit: 5 });
      assert.deepEqual(mcpList.structuredContent.series, cliList.json.series);

      const cliShow = await runSpire(["experiments", "show", fixture.seriesId, "--state-dir", obsStateDir, "--json"]);
      const mcpShow = await obsMcp.callTool("experiments_show", { seriesId: fixture.seriesId });
      assert.deepEqual(mcpShow.structuredContent.rounds, cliShow.json.rounds);

      // 3. Compare behavior report & preview
      const cliBeh = await runSpire(["experiments", "behavior", fixture.seriesId, "--from-round", "1", "--to-round", "2", "--state-dir", obsStateDir, "--json"]);
      const mcpBeh = await obsMcp.callTool("experiments_behavior", { seriesId: fixture.seriesId, fromRound: 1, toRound: 2 });
      assert.deepEqual(mcpBeh.structuredContent.mix, cliBeh.json.mix);
      const stripElapsed = (cov) => ({ ...cov, rollupFetch: { ...cov.rollupFetch, elapsedMs: 0 } });
      assert.deepEqual(stripElapsed(mcpBeh.structuredContent.behaviorCoverage), stripElapsed(cliBeh.json.behaviorCoverage));

      const cliPrev = await runSpire(["experiments", "preview", "--config", previewConfigPath, "--state-dir", obsStateDir, "--json"]);
      const mcpPrev = await obsMcp.callTool("experiments_preview", { config: previewConfig });
      assert.deepEqual(mcpPrev.structuredContent.preview, cliPrev.json.preview);

      // 4. Compare paired comparison, replay (available & missing), and analyze (including replayCoverage)
      const cliCmp = await runSpire(["rounds", "compare", fixture.seriesId, "1", "2", "--state-dir", obsStateDir, "--json"]);
      const mcpCmp = await obsMcp.callTool("rounds_compare", { seriesId: fixture.seriesId, baselineRound: 1, comparisonRound: 2 });
      assert.deepEqual(mcpCmp.structuredContent.overall, cliCmp.json.overall);
      assert.deepEqual(mcpCmp.structuredContent.metrics, cliCmp.json.metrics);

      const cliRepAvail = await runSpire(["rounds", "replay", fixture.seriesId, "2", "--seed", "3000", "--window-size", "10", "--state-dir", obsStateDir, "--json"]);
      const mcpRepAvail = await obsMcp.callTool("rounds_replay", { seriesId: fixture.seriesId, round: 2, seed: 3000, windowSize: 10 });
      assert.equal(cliRepAvail.json.evidenceStatus, "available");
      assert.equal(mcpRepAvail.structuredContent.evidenceStatus, "available");
      assert.deepEqual(mcpRepAvail.structuredContent.window, cliRepAvail.json.window);

      const cliRepMiss = await runSpire(["rounds", "replay", fixture.seriesId, "2", "--seed", "3001", "--state-dir", obsStateDir, "--json"]);
      const mcpRepMiss = await obsMcp.callTool("rounds_replay", { seriesId: fixture.seriesId, round: 2, seed: 3001 });
      assert.equal(mcpRepMiss.structuredContent.evidenceStatus, cliRepMiss.json.evidenceStatus);
      assert.notEqual(mcpRepMiss.structuredContent.evidenceStatus, "available");

      const cliAn = await runSpire(["rounds", "analyze", fixture.seriesId, "1", "2", "--limit", "4", "--state-dir", obsStateDir, "--json"]);
      const mcpAn = await obsMcp.callTool("rounds_analyze", { seriesId: fixture.seriesId, baselineRound: 1, comparisonRound: 2, limit: 4 });
      const stripReplayElapsed = (cov) => ({ ...cov, elapsedMs: 0 });
      assert.deepEqual(stripReplayElapsed(mcpAn.structuredContent.replayCoverage), stripReplayElapsed(cliAn.json.replayCoverage));
      assert.equal(mcpAn.structuredContent.replayCoverage.requestedPairs, 4);
      assert.equal(mcpAn.structuredContent.replayCoverage.analyzedPairs, 2);
      assert.deepEqual(mcpAn.structuredContent.replayCoverage.unavailable.seeds, [3001]);
      assert.deepEqual(mcpAn.structuredContent.overall, cliAn.json.overall);

      // 5. Same invalid input & replay bounds rejected through both CLI and MCP
      const cliBadSpan = await runSpire(["experiments", "behavior", fixture.seriesId, "--from-round", "1", "--to-round", "80", "--state-dir", obsStateDir, "--json"]);
      const mcpBadSpan = await obsMcp.callTool("experiments_behavior", { seriesId: fixture.seriesId, fromRound: 1, toRound: 80 });
      assert.equal(cliBadSpan.code, 1);
      assert.equal(mcpBadSpan.isError, true);
      assert.equal(cliBadSpan.json.error.code, "RANGE_TOO_LARGE");
      assert.equal(mcpBadSpan.structuredContent.error.code, "RANGE_TOO_LARGE");

      const cliBadReplay = await runSpire(["rounds", "replay", fixture.seriesId, "2", "--seed", "3000", "--window-size", "999", "--state-dir", obsStateDir, "--json"]);
      const mcpBadReplay = await obsMcp.callTool("rounds_replay", { seriesId: fixture.seriesId, round: 2, seed: 3000, windowSize: 999 });
      assert.equal(cliBadReplay.code, 1);
      assert.equal(mcpBadReplay.isError, true);

      // 6. Observer-mode rejection through both CLI and MCP (even with --enable-controller pointing at observer socket!)
      const cliObsRej = await runSpire(["experiments", "launch", "--config", previewConfigPath, "--request-id", "obs-cli-1", "--state-dir", obsStateDir, "--json"]);
      const mcpObsRej = await obsMcpCtrlFlag.callTool("experiments_launch", { requestId: "obs-mcp-1", config: previewConfig });
      assert.equal(cliObsRej.code, 1);
      assert.equal(cliObsRej.json.error.code, "OBSERVER_MODE");
      assert.equal(mcpObsRej.isError, true);
      assert.equal(mcpObsRej.structuredContent.error.code, "OBSERVER_MODE");

      // 7. Controller budget rejection through both CLI and MCP
      const cliBudRej = await runSpire(["experiments", "launch", "--config", overBudgetConfigPath, "--request-id", "bud-cli-1", "--state-dir", ctrlStateDir, "--json"]);
      const mcpBudRej = await ctrlMcp.callTool("experiments_launch", { requestId: "bud-mcp-1", config: overBudgetConfig });
      assert.equal(cliBudRej.code, 1);
      assert.equal(cliBudRej.json.error.code, "BUDGET_EXCEEDED");
      assert.equal(mcpBudRej.isError, true);
      assert.equal(mcpBudRej.structuredContent.error.code, "BUDGET_EXCEEDED");

      // Stop both daemons and verify offline archive reproduction matches between CLI and MCP!
      await runSpire(["swarm", "stop", "--state-dir", obsStateDir, "--json"]);
      await runSpire(["swarm", "stop", "--state-dir", ctrlStateDir, "--json"]);

      const cliRepro = await runSpire(["research", "reproduce", "inv-parity", "--archive-dir", archiveDir, "--json"]);
      const mcpRepro = await obsMcp.callTool("research_reproduce", { id: "inv-parity" });
      assert.equal(cliRepro.code, 0);
      assert.equal(mcpRepro.isError, false);
      assert.equal(mcpRepro.structuredContent.offline, true);
      assert.equal(mcpRepro.structuredContent.verified, true);
      assert.deepEqual(mcpRepro.structuredContent.overall, cliRepro.json.overall);
      assert.equal(obsMcp.stderr, "");
      assert.equal(ctrlMcp.stderr, "");
    } finally {
      await obsMcp.close().catch(() => {});
      await obsMcpCtrlFlag.close().catch(() => {});
      await ctrlMcp.close().catch(() => {});
    }
  });

  console.log("PASS: mcp_cli_parity_test");
} finally {
  await runSpire(["swarm", "stop", "--state-dir", obsStateDir, "--json"]).catch(() => {});
  await runSpire(["swarm", "stop", "--state-dir", ctrlStateDir, "--json"]).catch(() => {});
  await stopFixtureServer(service).catch(() => {});
  await rm(workDir, { recursive: true, force: true }).catch(() => {});
}
