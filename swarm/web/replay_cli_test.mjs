import { otpControlVm, otpEvalId, otpRoundId, otpWireMessage } from "./otp_bridge.mjs";
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { chmod, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { parseArgs } from "node:util";
import { gzipSync } from "node:zlib";
import { inviteLifetimeMs, roomAdmission, signInvite } from "../signaling/invite.mjs";
import { attachRelay } from "../signaling/local.mjs";
import { roomName } from "../signaling/room.mjs";
import { behaviorPatterns, pairObservations } from "../ui/src/behavior_patterns.js";
import { pairEvaluations, pairedEvaluationReport } from "../ui/src/evaluation_pairs.js";
import { sha256 } from "./blobs.mjs";
import { addCampaignAnalytics, encodeCampaignExperience, encodeCampaignRollup } from "./campaign_experience.mjs";
import { campaignSchemaFor, freshCampaignModel } from "./campaign_model.mjs";
import { waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";
import { signAdmin, toHex } from "./protocol.mjs";
import initWasm, { playback_campaign, run_campaign, warmup_catalog } from "./rust_wasm/spire_wasm.js";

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

async function startFixtureServer(assets, pin, port = 0, onRequest = null) {
  return await serve(assets, {
    port,
    attach: (server) => attachRelay(server, { adminKey: pin }),
    handleRequest: async (request, response) => {
      const url = new URL(request.url, "http://127.0.0.1");
      onRequest?.(url.pathname);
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

async function generateRealEpisode(seed, modelBytes, { evaluation = true, simulations = 2, character = "all", ascension = 0 } = {}) {
  const result = JSON.parse(run_campaign(JSON.stringify({
    seed,
    simulations,
    ascension,
    evaluation,
    character,
    width: 16,
    layers: 1,
    heads: 2,
  }), modelBytes));
  const raw = result.raw;
  const gzipped = new Uint8Array(gzipSync(Buffer.from(raw, "utf8")));
  const episodeBase64 = gzipped.toBase64();
  const [, recordedSummary, strategic, tactical, , , recordedDiagnostics] = JSON.parse(raw);
  const strategicActions = recordedSummary.truncated ? strategic : strategic.map((row) => row[1]);
  const combatActions = tactical.map((combat) => combat.selected ?? combat.frames.map((row) => row[2]));
  const trace = JSON.parse(playback_campaign(
    BigInt(seed),
    character,
    ascension,
    JSON.stringify([strategicActions, combatActions, recordedSummary, recordedDiagnostics]),
  ));
  return { episodeBase64, summary: result.summary, trace };
}

async function packEpisodeBlob(manifest, chunkIndex, episodeBase64) {
  const bytes = encodeCampaignExperience(manifest, chunkIndex, episodeBase64);
  const digest = await sha256(bytes);
  return { digest, base64: bytes.toBase64() };
}

async function buildRealReplayFixture(room, engineVersion) {
  const wasmBytes = await readFile(WASM_PATH);
  await initWasm({ module_or_path: wasmBytes });
  warmup_catalog();

  const keys = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const pin = toHex(await crypto.subtle.exportKey("raw", keys.publicKey));
  const backup = {
    room,
    publicKey: pin,
    privateKey: toHex(await crypto.subtle.exportKey("pkcs8", keys.privateKey)),
  };

  const schema = campaignSchemaFor({ width: 16, layers: 1, heads: 2 });
  const model1Bytes = new Uint8Array(freshCampaignModel(11, schema));
  const model2Bytes = new Uint8Array(freshCampaignModel(29, schema));
  const model1Digest = await sha256(model1Bytes);
  const model2Digest = await sha256(model2Bytes);

  const rollup = { version: 1, by_character: Object.create(null) };
  addCampaignAnalytics(rollup, {
    summary: { count: 1, wins: 0, losses: 1, truncated: 0, total_floors: 3 },
    analytics: { character: "ironclad", cards: {}, relics: [], campfire: [0, 0], elites: [0, 0], shops: [0, 0], killed_by: null },
  });
  const rollupBytes = new Uint8Array(encodeCampaignRollup(rollup));
  const rollupDigest = await sha256(rollupBytes);

  const messages = [];
  const blobs = [
    { digest: rollupDigest, base64: rollupBytes.toBase64() },
    // Intentionally omit model blobs from publisher or track them: observer must never fetch model bytes!
  ];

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
    eval_runs: 4,
    eval_start_seed: 1000,
    strategic_replay_rounds: 1,
    tactical_replay_rounds: 3,
    engine_version: engineVersion,
  };

  const seriesId = "series-replay-real";
  const evalSeeds = [1000, 1001, 1002, 1003]; // ironclad, silent, defect, watcher

  // Generate genuine Rust WASM recordings for Round 1 (model1) and Round 2 (model2).
  const eval1Episodes = [];
  const eval2Episodes = [];
  for (const seed of evalSeeds) {
    eval1Episodes.push({ seed, ...(await generateRealEpisode(seed, model1Bytes, { evaluation: true })) });
    eval2Episodes.push({ seed, ...(await generateRealEpisode(seed, model2Bytes, { evaluation: true })) });
  }
  // One train recording in Round 1 to also test --phase train
  const train1Ep = await generateRealEpisode(100, model1Bytes, { evaluation: false });

  // Build Round 1 train + training report + eval
  const train1Manifest = await signAdmin(otpControlVm, "manifest", {
    ...common,
    series_id: seriesId,
    label: "replay-real",
    id: await otpRoundId(seriesId, 1),
    round: 1,
    rounds: 2,
    phase: "train",
    start_seed: 100,
    chunk_count: 1,
    model_revision: model1Digest,
    created_at: 1_700_000_001_000,
  }, room, keys.privateKey);
  const train1Blob = await packEpisodeBlob(train1Manifest, 0, train1Ep.episodeBase64);
  const train1Result = await otpWireMessage("result", {
    manifest_id: train1Manifest.id,
    chunk_index: 0,
    peer_id: "fixture-pub",
    digest: train1Blob.digest,
    summary: train1Ep.summary,
  });
  blobs.push(train1Blob);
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
    analytics_revision: rollupDigest,
  }, room, keys.privateKey);

  const eval1Manifest = await signAdmin(otpControlVm, "manifest", {
    ...common,
    series_id: seriesId,
    label: "replay-real",
    id: await otpEvalId(seriesId, 1),
    round: 1,
    rounds: 2,
    phase: "eval",
    start_seed: 1000,
    chunk_count: evalSeeds.length,
    model_revision: model1Digest,
    created_at: 1_700_000_002_000,
  }, room, keys.privateKey);
  const eval1Results = [];
  for (let chunk_index = 0; chunk_index < eval1Episodes.length; chunk_index++) {
    const ep = eval1Episodes[chunk_index];
    const blob = await packEpisodeBlob(eval1Manifest, chunk_index, ep.episodeBase64);
    ep.digest = blob.digest;
    blobs.push(blob);
    eval1Results.push(await otpWireMessage("result", {
      manifest_id: eval1Manifest.id,
      chunk_index,
      peer_id: "fixture-pub",
      digest: blob.digest,
      summary: ep.summary,
    }));
  }

  // Round 2 train + training report + eval
  const train2Manifest = await signAdmin(otpControlVm, "manifest", {
    ...common,
    series_id: seriesId,
    label: "replay-real",
    id: await otpRoundId(seriesId, 2),
    round: 2,
    rounds: 2,
    phase: "train",
    start_seed: 101,
    chunk_count: 1,
    model_revision: model2Digest,
    created_at: 1_700_000_003_000,
  }, room, keys.privateKey);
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
    initial_loss: 1.1,
    epochs: [[1.0, 0.25], [0.95, 0.22], [0.9, 0.2]],
    examples: 20,
    optimizer_steps: 8,
    completed_at: 1_700_000_003_500,
    strategic_initial_loss: 0.35,
    strategic_epochs: [[0.25, 0.08], [0.22, 0.07], [0.2, 0.06]],
    strategic_examples: 10,
    strategic_optimizer_steps: 4,
    analytics_revision: rollupDigest,
  }, room, keys.privateKey);

  const eval2Manifest = await signAdmin(otpControlVm, "manifest", {
    ...common,
    series_id: seriesId,
    label: "replay-real",
    id: await otpEvalId(seriesId, 2),
    round: 2,
    rounds: 2,
    phase: "eval",
    start_seed: 1000,
    chunk_count: evalSeeds.length,
    model_revision: model2Digest,
    created_at: 1_700_000_004_000,
  }, room, keys.privateKey);
  const eval2Results = [];
  for (let chunk_index = 0; chunk_index < eval2Episodes.length; chunk_index++) {
    const ep = eval2Episodes[chunk_index];
    const blob = await packEpisodeBlob(eval2Manifest, chunk_index, ep.episodeBase64);
    ep.digest = blob.digest;
    blobs.push(blob);
    eval2Results.push(await otpWireMessage("result", {
      manifest_id: eval2Manifest.id,
      chunk_index,
      peer_id: "fixture-pub",
      digest: blob.digest,
      summary: ep.summary,
    }));
  }

  messages.push(
    train1Manifest, train1Result, train1Report,
    eval1Manifest, ...eval1Results,
    train2Manifest, train2Result, train2Report,
    eval2Manifest, ...eval2Results,
  );

  // Series 2: invalid-record + aged-out scope fixture.
  // strategic_replay_rounds: 1, tactical_replay_rounds: 3 across 5 trained rounds -> Round 1 train recording ages out!
  const edgeSeriesId = "series-replay-edge";
  const corruptBytes = new Uint8Array(Buffer.from("not-valid-gzip-or-json-payload", "utf8"));
  const corruptDigest = await sha256(corruptBytes);
  blobs.push({ digest: corruptDigest, base64: corruptBytes.toBase64() });

  const edgeCommon = {
    ...common,
    series_id: edgeSeriesId,
    label: "replay-edge",
    eval_runs: 2,
    eval_start_seed: 2000,
    strategic_replay_rounds: 1,
    tactical_replay_rounds: 3,
    rounds: 5,
  };
  for (let r = 1; r <= 5; r++) {
    const tm = await signAdmin(otpControlVm, "manifest", {
      ...edgeCommon,
      id: await otpRoundId(edgeSeriesId, r),
      round: r,
      phase: "train",
      start_seed: 200 + r - 1,
      chunk_count: 1,
      model_revision: r === 1 ? model1Digest : model2Digest,
      created_at: 1_700_000_010_000 + r * 1000,
    }, room, keys.privateKey);
    const trDigest = r === 1
      ? "f".repeat(64) // R1 train recording will be pruned outside retention window
      : train1Blob.digest;
    const tr = await otpWireMessage("result", {
      manifest_id: tm.id,
      chunk_index: 0,
      peer_id: "fixture-pub",
      digest: trDigest,
      summary: train1Ep.summary,
    });
    const trep = await signAdmin(otpControlVm, "training", {
      manifest_id: tm.id,
      model_revision: model2Digest,
      initial_loss: 1.2,
      epochs: [[1.1, 0.2], [1.05, 0.18], [1.0, 0.16]],
      examples: 10,
      optimizer_steps: r * 2,
      completed_at: 1_700_000_010_500 + r * 1000,
      strategic_initial_loss: 0.3,
      strategic_epochs: [[0.2, 0.1], [0.18, 0.09], [0.16, 0.08]],
      strategic_examples: 5,
      strategic_optimizer_steps: r,
      analytics_revision: rollupDigest,
    }, room, keys.privateKey);
    messages.push(tm, tr, trep);
  }
  // Edge eval rounds 4 and 5: seed 2000 uses valid recordings; seed 2001 in round 5 has corrupt payload!
  const edgeEp2000R4 = await generateRealEpisode(2000, model1Bytes, { evaluation: true });
  const edgeEp2001R4 = await generateRealEpisode(2001, model1Bytes, { evaluation: true });
  const edgeEp2000R5 = await generateRealEpisode(2000, model2Bytes, { evaluation: true });
  const edgeEp2001R5 = await generateRealEpisode(2001, model2Bytes, { evaluation: true });

  const edgeEval2Manifest = await signAdmin(otpControlVm, "manifest", {
    ...edgeCommon,
    id: await otpEvalId(edgeSeriesId, 4),
    round: 4,
    phase: "eval",
    start_seed: 2000,
    chunk_count: 2,
    model_revision: model1Digest,
    created_at: 1_700_000_020_000,
  }, room, keys.privateKey);
  const edge2Blob0 = await packEpisodeBlob(edgeEval2Manifest, 0, edgeEp2000R4.episodeBase64);
  const edge2Blob1 = await packEpisodeBlob(edgeEval2Manifest, 1, edgeEp2001R4.episodeBase64);
  blobs.push(edge2Blob0, edge2Blob1);
  const edgeEval2Results = [
    await otpWireMessage("result", { manifest_id: edgeEval2Manifest.id, chunk_index: 0, peer_id: "fixture-pub", digest: edge2Blob0.digest, summary: edgeEp2000R4.summary }),
    await otpWireMessage("result", { manifest_id: edgeEval2Manifest.id, chunk_index: 1, peer_id: "fixture-pub", digest: edge2Blob1.digest, summary: edgeEp2001R4.summary }),
  ];
  const edgeEval3Manifest = await signAdmin(otpControlVm, "manifest", {
    ...edgeCommon,
    id: await otpEvalId(edgeSeriesId, 5),
    round: 5,
    phase: "eval",
    start_seed: 2000,
    chunk_count: 2,
    model_revision: model2Digest,
    created_at: 1_700_000_021_000,
  }, room, keys.privateKey);
  const edge3Blob0 = await packEpisodeBlob(edgeEval3Manifest, 0, edgeEp2000R5.episodeBase64);
  blobs.push(edge3Blob0);
  const edgeEval3Results = [
    await otpWireMessage("result", { manifest_id: edgeEval3Manifest.id, chunk_index: 0, peer_id: "fixture-pub", digest: edge3Blob0.digest, summary: edgeEp2000R5.summary }),
    await otpWireMessage("result", { manifest_id: edgeEval3Manifest.id, chunk_index: 1, peer_id: "fixture-pub", digest: corruptDigest, summary: edgeEp2001R5.summary }),
  ];
  messages.push(edgeEval2Manifest, ...edgeEval2Results, edgeEval3Manifest, ...edgeEval3Results);

  // Compute expected dashboard patterns directly from the genuine traces!
  const eval1Entry = { manifest: eval1Manifest, lifecycle: { status: "active", revision: 0 }, results: eval1Results, training: null };
  const eval2Entry = { manifest: eval2Manifest, lifecycle: { status: "active", revision: 0 }, results: eval2Results, training: null };
  const pairs = pairEvaluations(eval1Entry, eval2Entry);
  const traceByDigest = new Map([
    ...eval1Episodes.map((ep) => [ep.digest, ep.trace]),
    ...eval2Episodes.map((ep) => [ep.digest, ep.trace]),
  ]);
  const expectedCollector = behaviorPatterns();
  for (const pair of pairs) {
    expectedCollector.add(pairObservations(pair, [
      traceByDigest.get(pair.baseline.result.digest),
      traceByDigest.get(pair.comparison.result.digest),
    ]));
  }
  const expectedFindings = expectedCollector.findings();
  const expectedCompare = pairedEvaluationReport(eval1Entry, eval2Entry);

  return {
    keys,
    pin,
    backup,
    messages,
    blobs,
    seriesId,
    edgeSeriesId,
    evalSeeds,
    eval1Episodes,
    eval2Episodes,
    expectedFindings,
    expectedCompare,
    corruptDigest,
  };
}

async function seedPublisherPeer(devtools, origin, room, engineVersion, validInvite, fixture) {
  const { browserContextId } = await devtools.call("Target.createBrowserContext");
  const pubUrl = new URL("/control.html", origin);
  pubUrl.searchParams.set("room", room);
  pubUrl.searchParams.set("admin", fixture.pin);
  pubUrl.searchParams.set("invite", validInvite);
  const manifestCount = new Set(fixture.messages.filter((m) => m.type === "manifest").map((m) => m.id)).size;
  const tab = await devtools.open(pubUrl.href, `(async () => {
    const { LocalStore } = await import("/test-local-store.mjs");
    const store = new LocalStore(${JSON.stringify({ room, publicHex: fixture.pin, engineVersion })});
    await store.persist(${JSON.stringify(fixture.messages)});
    for (const item of ${JSON.stringify(fixture.blobs)}) {
      const bytes = Uint8Array.fromBase64(item.base64);
      await store.putBlob(bytes);
    }
  })()`, { browserContextId });
  await waitFor(
    () => devtools.evaluate(tab.sessionId, `swarmStatus().joined && swarmStatus().experiments.length === ${manifestCount}`),
    "publisher joins private relay with signed replay fixture",
    30_000,
  );
  return {
    tab,
    manifestCount,
    deleteBlob: async (digest) => {
      await devtools.evaluate(tab.sessionId, `(async () => {
        const { LocalStore } = await import("/test-local-store.mjs");
        const store = new LocalStore(${JSON.stringify({ room, publicHex: fixture.pin, engineVersion })});
        await store.deleteBlobs([${JSON.stringify(digest)}]);
      })()`);
    },
    close: async () => {
      await devtools.close(tab).catch(() => {});
      await devtools.call("Target.disposeBrowserContext", { browserContextId }).catch(() => {});
    },
  };
}

const room = "replay-cli-room";
const assets = await loadSwarmAssets(options["skip-build"]);
assets.set("/test-local-store.mjs", {
  raw: await readFile(new URL("./local_store.mjs", import.meta.url)),
  type: "text/javascript",
});
const engineVersion = JSON.parse(assets.get("/engine-version.json").raw.toString("utf8")).engine_version;
const fixture = await buildRealReplayFixture(room, engineVersion);
const fetchedPaths = [];
let service = await startFixtureServer(assets, fixture.pin, 0, (pathname) => fetchedPaths.push(pathname));
const workDir = await mkdtemp(join(tmpdir(), "spire-rpl-"));

const obsStateDir = join(workDir, "obs");
const obs2StateDir = join(workDir, "obs2");
const ctrlStateDir = join(workDir, "ctrl");

try {
  const invite = await signInvite({ room, exp: Date.now() + inviteLifetimeMs }, fixture.keys.privateKey);
  const invitePath = join(workDir, "invite.token");
  await writeFile(invitePath, `${invite}\n`, { mode: 0o600 });
  await chmod(invitePath, 0o600);

  const keyPath = join(workDir, "admin-key.json");
  await writeFile(keyPath, JSON.stringify(fixture.backup), { mode: 0o600 });
  await chmod(keyPath, 0o600);

  const obsCfgPath = join(workDir, "observer.json");
  await writeFile(obsCfgPath, JSON.stringify({
    origin: service.origin,
    room,
    admin: fixture.pin,
    engineVersion,
    inviteFile: invitePath,
    ...(options.chrome ? { chrome: options.chrome } : {}),
  }));

  const ctrlCfgPath = join(workDir, "controller.json");
  await writeFile(ctrlCfgPath, JSON.stringify({
    mode: "controller",
    origin: service.origin,
    room,
    admin: fixture.pin,
    engineVersion,
    limits: {
      maxRounds: 4,
      maxRunsPerRound: 8,
      maxTotalRuns: 32,
      maxSimulations: 4,
      maxConcurrentSeries: 2,
    },
    ...(options.chrome ? { chrome: options.chrome } : {}),
  }));

  await withChrome(options.chrome, async (devtools) => {
    const publisher = await seedPublisherPeer(devtools, service.origin, room, engineVersion, invite, fixture);

    // 1. Start observer daemon and sync over local relay
    const startRes = await runSpire(["swarm", "start", "--config", obsCfgPath, "--state-dir", obsStateDir, "--json"]);
    assert.equal(startRes.code, 0, `observer start failed: ${startRes.stdout} ${startRes.stderr}`);

    await waitFor(async () => {
      const st = await runSpire(["swarm", "status", "--state-dir", obsStateDir, "--json"]);
      return st.json?.ok && st.json.connection?.readyPeerCount >= 1 && st.json.coverage?.trackedManifests >= 10;
    }, "observer synced all fixture manifests", 30_000);

    // Verify observer has zero compute workers, cannot sign, and lazy replay worker has NOT booted yet.
    const preStatus = await runSpire(["swarm", "status", "--state-dir", obsStateDir, "--json"]);
    assert.equal(preStatus.json.ok, true);
    assert.equal(preStatus.json.browser.workers, 0);
    assert.equal(preStatus.json.browser.canSign, false);
    assert.equal(fetchedPaths.some((p) => p.includes("replay_worker") || p.includes("spire_wasm")), false, "replay worker/WASM must be lazy");
    assert.equal(fetchedPaths.some((p) => p.includes("train_worker") || p.includes("tactical_experience_worker")), false, "no rollout/train workers");

    // 2. Acceptance 1: Compare & analyze real recorded paired evaluations via observer CLI
    const cmpBefore = await runSpire([
      "rounds", "compare", fixture.seriesId, "1", "2", "--state-dir", obsStateDir, "--json",
    ]);
    assert.equal(cmpBefore.code, 0, cmpBefore.stdout);
    assert.equal(cmpBefore.json.ok, true);
    assert.deepEqual(cmpBefore.json.overall, fixture.expectedCompare.overall);

    const analyzeAll = await runSpire([
      "rounds", "analyze", fixture.seriesId, "1", "2", "--limit", "4", "--example-limit", "2",
      "--state-dir", obsStateDir, "--json",
    ]);
    assert.equal(analyzeAll.code, 0, analyzeAll.stdout);
    assert.equal(analyzeAll.json.ok, true);
    assert.equal(analyzeAll.json.replayCoverage.requestedPairs, 4);
    assert.equal(analyzeAll.json.replayCoverage.inWindowEligiblePairs, 4);
    assert.equal(
      analyzeAll.json.replayCoverage.verifiedRecordings,
      8,
      `selectedPairDetails=${JSON.stringify(analyzeAll.json.selectedPairDetails)}`,
    );
    assert.equal(analyzeAll.json.replayCoverage.analyzedPairs, 4);
    assert.equal(fetchedPaths.includes(`/engine/${encodeURIComponent(engineVersion)}/replay.mjs`), true, "lazy replay client is loaded from the pinned engine version");
    assert.equal(fetchedPaths.some((p) => p.includes("replay_worker")), true, "replay worker booted lazily on demand");
    assert.equal(fetchedPaths.some((p) => p.includes("train_worker") || p.includes("tactical_experience_worker")), false, "still no rollout/train workers");
    assert.deepEqual(analyzeAll.json.overall, cmpBefore.json.overall);
    assert.deepEqual(analyzeAll.json.byCharacter, cmpBefore.json.byCharacter);
    assert.equal(analyzeAll.json.direction, "comparison_minus_baseline");

    // Default findingLimit bounds findings and reports exact total & pagination metadata
    assert.equal(analyzeAll.json.findingsPagination.total, fixture.expectedFindings.length);
    assert.equal(analyzeAll.json.findingsPagination.returned, analyzeAll.json.findings.length);
    assert.equal(analyzeAll.json.findings.length, Math.min(20, fixture.expectedFindings.length));
    assert.equal(analyzeAll.json.findingsPagination.hasMore, fixture.expectedFindings.length > 20);

    // Fetch all findings with --finding-limit 50 and verify exact dashboard behaviorPatterns() counts & order!
    const analyzeAllFindings = await runSpire([
      "rounds", "analyze", fixture.seriesId, "1", "2", "--limit", "4", "--example-limit", "2", "--finding-limit", "50",
      "--state-dir", obsStateDir, "--json",
    ]);
    assert.equal(analyzeAllFindings.code, 0, analyzeAllFindings.stdout);
    assert.equal(analyzeAllFindings.json.findings.length, fixture.expectedFindings.length);
    for (let i = 0; i < fixture.expectedFindings.length; i++) {
      const actual = analyzeAllFindings.json.findings[i];
      const expected = fixture.expectedFindings[i];
      assert.equal(actual.id, expected.id);
      assert.equal(actual.pattern, expected.pattern);
      assert.equal(actual.occurrences, expected.examples.length);
      assert.equal(actual.affectedSeeds, expected.affected);
      assert.equal(actual.eligibleOpportunities, expected.eligible);
      assert.equal(actual.examples.length, Math.min(expected.examples.length, 2));
      assert.equal(actual.examplesTruncated, expected.examples.length > 2);
    }
    const pageable = analyzeAllFindings.json.findings.find((finding) => finding.occurrences > 1);
    assert.ok(pageable, "fixture must contain a recurring finding");
    const targeted = await runSpire([
      "rounds", "analyze", fixture.seriesId, "1", "2", "--limit", "4",
      "--finding-id", pageable.id, "--example-offset", "1", "--example-limit", "1",
      "--state-dir", obsStateDir, "--json",
    ]);
    assert.equal(targeted.code, 0, targeted.stdout);
    assert.deepEqual(targeted.json.findings.map(({ id }) => id), [pageable.id]);
    const [page] = targeted.json.findings;
    assert.deepEqual(page.examples, pageable.examples.slice(1, 2));
    assert.equal(page.occurrences, pageable.occurrences);
    assert.equal(page.affectedSeeds, pageable.affectedSeeds);
    assert.equal(page.eligibleOpportunities, pageable.eligibleOpportunities);

    // Unchanged opportunities are preserved!
    assert.ok(analyzeAll.json.opportunities.length > 0);
    assert.ok(analyzeAll.json.opportunities.some((o) => o.unchanged > 0), "expected unchanged qualifying opportunities");

    // Direction reversal when swapping baseline & comparison
    const analyzeSwapped = await runSpire([
      "rounds", "analyze", fixture.seriesId, "2", "1", "--limit", "4", "--state-dir", obsStateDir, "--json",
    ]);
    assert.equal(analyzeSwapped.code, 0, analyzeSwapped.stdout);
    assert.equal(analyzeSwapped.json.replayCoverage.analyzedPairs, 4);
    assert.equal(analyzeSwapped.json.overall.meanDelta, -analyzeAll.json.overall.meanDelta);

    // Verify seed playback cursor matches referenced evidence from rounds analyze
    const firstFindingWithExample = analyzeAll.json.findings.find((f) => f.examples.length > 0);
    assert.ok(firstFindingWithExample, "fixture must produce at least one finding example");
    const ref = firstFindingWithExample.examples[0].replayRefs.baseline;
    const replayAtCursor = await runSpire([
      "rounds", "replay", ref.seriesId, String(ref.round),
      "--seed", String(ref.seed), "--phase", ref.phase,
      "--cursor", String(ref.cursor), "--window-size", "5",
      "--state-dir", obsStateDir, "--json",
    ]);
    assert.equal(replayAtCursor.code, 0, replayAtCursor.stdout);
    assert.equal(replayAtCursor.json.ok, true);
    assert.equal(replayAtCursor.json.evidenceStatus, "available");
    assert.equal(replayAtCursor.json.window.items[0].cursor, ref.cursor);
    assert.equal(replayAtCursor.json.window.items[0].act, firstFindingWithExample.examples[0].act);
    assert.equal(replayAtCursor.json.window.items[0].floor, firstFindingWithExample.examples[0].floor);
    assert.equal(replayAtCursor.json.window.items[0].repeatVisit, firstFindingWithExample.examples[0].visits[0]);

    // Also test --phase train seed replay and nextCursor navigation
    const trainReplay = await runSpire([
      "rounds", "replay", fixture.seriesId, "1", "--seed", "100", "--phase", "train",
      "--cursor", "0", "--window-size", "3", "--state-dir", obsStateDir, "--json",
    ]);
    assert.equal(trainReplay.code, 0, trainReplay.stdout);
    assert.equal(trainReplay.json.evidenceStatus, "available");
    assert.equal(trainReplay.json.phase, "train");
    assert.equal(trainReplay.json.window.returned, 3);
    assert.equal(trainReplay.json.window.hasNext, true);
    const trainNext = await runSpire([
      "rounds", "replay", fixture.seriesId, "1", "--seed", "100", "--phase", "train",
      "--cursor", String(trainReplay.json.window.nextCursor), "--window-size", "3",
      "--state-dir", obsStateDir, "--json",
    ]);
    assert.equal(trainNext.code, 0, trainNext.stdout);
    assert.equal(trainNext.json.window.hasPrevious, true);
    assert.equal(trainNext.json.window.previousCursor, 0);

    // Character filter and exact seed selection apply ONLY to replay analysis; aggregate comparison stays full!
    const charFiltered = await runSpire([
      "rounds", "analyze", fixture.seriesId, "1", "2", "--character", "ironclad",
      "--state-dir", obsStateDir, "--json",
    ]);
    assert.equal(charFiltered.code, 0, charFiltered.stdout);
    assert.deepEqual(charFiltered.json.selection.selectedSeeds, [1000]);
    assert.deepEqual(charFiltered.json.overall, cmpBefore.json.overall);

    // 3. Acceptance 2: Aged-out scope & invalid record
    const agedOut = await runSpire([
      "rounds", "replay", fixture.edgeSeriesId, "1", "--seed", "200", "--phase", "train",
      "--state-dir", obsStateDir, "--json",
    ]);
    assert.equal(agedOut.code, 0, agedOut.stdout);
    assert.equal(agedOut.json.ok, true);
    assert.equal(agedOut.json.evidenceStatus, "outside_retention");
    assert.equal(agedOut.json.window, null);
    assert.ok(Number.isFinite(agedOut.json.floors), "summary preserved when outside retention");

    const invalidReplay = await runSpire([
      "rounds", "replay", fixture.edgeSeriesId, "5", "--seed", "2001", "--phase", "eval",
      "--state-dir", obsStateDir, "--json",
    ]);
    assert.equal(invalidReplay.code, 0, invalidReplay.stdout);
    assert.equal(invalidReplay.json.ok, true);
    assert.ok(["invalid", "failed_reconstruction"].includes(invalidReplay.json.evidenceStatus), invalidReplay.stdout);
    assert.equal(invalidReplay.json.window, null);
    assert.ok(Number.isFinite(invalidReplay.json.floors), "summary preserved when recording is invalid");

    const invalidAnalyze = await runSpire([
      "rounds", "analyze", fixture.edgeSeriesId, "4", "5", "--seed", "2000,2001",
      "--state-dir", obsStateDir, "--json",
    ]);
    assert.equal(invalidAnalyze.code, 0, invalidAnalyze.stdout);
    assert.equal(invalidAnalyze.json.replayCoverage.analyzedPairs, 1);
    assert.deepEqual(invalidAnalyze.json.replayCoverage.invalidOrFailedReconstruction.seeds, [2001]);

    // Invalid scope, cursor, and request bounds on obs1
    const badSeries = await runSpire(["rounds", "replay", "no-such-series", "1", "--seed", "1000", "--state-dir", obsStateDir, "--json"]);
    assert.equal(badSeries.code, 1);
    assert.equal(badSeries.json.error.code, "SERIES_NOT_FOUND");

    const badCursor = await runSpire(["rounds", "replay", fixture.seriesId, "1", "--seed", "1000", "--cursor", "99999", "--state-dir", obsStateDir, "--json"]);
    assert.equal(badCursor.code, 1);
    assert.equal(badCursor.json.error.code, "INVALID_CURSOR");

    const badLimit = await runSpire(["rounds", "analyze", fixture.seriesId, "1", "2", "--limit", "51", "--state-dir", obsStateDir, "--json"]);
    assert.equal(badLimit.code, 1);
    assert.equal(badLimit.json.error.code, "BAD_ARGS");

    const badWindow = await runSpire(["rounds", "replay", fixture.seriesId, "1", "--seed", "1000", "--window-size", "101", "--state-dir", obsStateDir, "--json"]);
    assert.equal(badWindow.code, 1);
    assert.equal(badWindow.json.error.code, "BAD_ARGS");

    const badPhase = await runSpire(["rounds", "replay", fixture.seriesId, "1", "--seed", "1000", "--phase", "final", "--state-dir", obsStateDir, "--json"]);
    assert.equal(badPhase.code, 1);
    assert.equal(badPhase.json.error.code, "BAD_ARGS");

    // Stop obs1 so no other peer in the room holds the deleted blob!
    await runSpire(["swarm", "stop", "--state-dir", obsStateDir, "--json"]);

    // 4. Acceptance 2: Remove one selected recording from publisher so a fresh observer cannot recover it!
    const removedDigest = fixture.eval2Episodes[2].digest; // seed 1002 in Round 2
    await publisher.deleteBlob(removedDigest);

    const startObs2 = await runSpire(["swarm", "start", "--config", obsCfgPath, "--state-dir", obs2StateDir, "--json"]);
    assert.equal(startObs2.code, 0, startObs2.stdout);
    await waitFor(async () => {
      const st = await runSpire(["swarm", "status", "--state-dir", obs2StateDir, "--json"]);
      return st.json?.ok && st.json.connection?.readyPeerCount >= 1 && st.json.coverage?.trackedManifests >= 10;
    }, "second fresh observer synced manifests", 30_000);

    // Timeout test on fresh observer (1ms deadline) followed by normal recovery request!
    const timedOut = await runSpire([
      "rounds", "analyze", fixture.seriesId, "1", "2", "--seed", "1000,1001,1002,1003", "--timeout-ms", "1",
      "--state-dir", obs2StateDir, "--json",
    ]);
    assert.equal(timedOut.code, 0, timedOut.stdout);
    assert.equal(timedOut.json.replayCoverage.deadlineExceeded, true);
    assert.ok(
      timedOut.json.replayCoverage.timedOut.count + timedOut.json.replayCoverage.unattempted.count >= 1,
      "tight timeout should record timedOut/unattempted pairs",
    );

    // Follow-up normal request after timeout with the exact same 4 seeds (1002 is missing from publisher & cache)
    const cmpAfter = await runSpire([
      "rounds", "compare", fixture.seriesId, "1", "2", "--state-dir", obs2StateDir, "--json",
    ]);
    assert.equal(cmpAfter.code, 0, cmpAfter.stdout);
    assert.deepEqual(cmpAfter.json.overall, cmpBefore.json.overall);
    assert.deepEqual(cmpAfter.json.byCharacter, cmpBefore.json.byCharacter);

    const analyzeMissing = await runSpire([
      "rounds", "analyze", fixture.seriesId, "1", "2", "--seed", "1000", "--seed", "1001", "--seed", "1002", "--seed", "1003",
      "--timeout-ms", "15000", "--state-dir", obs2StateDir, "--json",
    ]);
    assert.equal(analyzeMissing.code, 0, analyzeMissing.stdout);
    assert.deepEqual(analyzeMissing.json.selection.selectedSeeds, [1000, 1001, 1002, 1003]);
    assert.deepEqual(analyzeMissing.json.overall, cmpBefore.json.overall);
    assert.deepEqual(analyzeMissing.json.byCharacter, cmpBefore.json.byCharacter);
    assert.equal(analyzeMissing.json.replayCoverage.analyzedPairs, 3);
    assert.deepEqual(analyzeMissing.json.replayCoverage.unavailable.seeds, [1002]);
    await runSpire(["swarm", "stop", "--state-dir", obs2StateDir, "--json"]);

    // 5. Acceptance 3: Controller CLI supports read-only rounds replay & analyze
    const provRes = await runSpire([
      "swarm", "provision-controller", "--config", ctrlCfgPath, "--key-file", keyPath, "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(provRes.code, 0, provRes.stdout);
    const startCtrl = await runSpire(["swarm", "start", "--config", ctrlCfgPath, "--state-dir", ctrlStateDir, "--json"]);
    assert.equal(startCtrl.code, 0, startCtrl.stdout);
    await waitFor(async () => {
      const st = await runSpire(["swarm", "status", "--state-dir", ctrlStateDir, "--json"]);
      return st.json?.ok && st.json.connection?.readyPeerCount >= 1 && st.json.coverage?.trackedManifests >= 10;
    }, "controller synced manifests", 30_000);

    const ctrlReplay = await runSpire([
      "rounds", "replay", fixture.seriesId, "1", "--seed", "1000", "--phase", "eval",
      "--window-size", "5", "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(ctrlReplay.code, 0, ctrlReplay.stdout);
    assert.equal(ctrlReplay.json.evidenceStatus, "available");

    const ctrlAnalyze = await runSpire([
      "rounds", "analyze", fixture.seriesId, "1", "2", "--seed", "1000,1001",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(ctrlAnalyze.code, 0, ctrlAnalyze.stdout);
    assert.equal(ctrlAnalyze.json.replayCoverage.analyzedPairs, 2);
    await runSpire(["swarm", "stop", "--state-dir", ctrlStateDir, "--json"]);

    // 6. Offline cached playback (publisher closed -> 0 peers, pinned assets still reachable)
    await publisher.close();
    const restartObs1 = await runSpire(["swarm", "start", "--config", obsCfgPath, "--state-dir", obsStateDir, "--json"]);
    assert.equal(restartObs1.code, 0, restartObs1.stdout);

    const offlineCachedReplay = await runSpire([
      "rounds", "replay", fixture.seriesId, "1", "--seed", "1000", "--phase", "eval",
      "--window-size", "3", "--state-dir", obsStateDir, "--json",
    ]);
    assert.equal(offlineCachedReplay.code, 0, offlineCachedReplay.stdout);
    assert.equal(offlineCachedReplay.json.evidenceStatus, "available");
    assert.equal(offlineCachedReplay.json.offlinePlayback.offlineFromPeers, true);
    assert.equal(offlineCachedReplay.json.offlinePlayback.usableOfflineWithPinnedAssets, true);
  });

  // Stop server completely and restart observer offline: verify result summaries & aggregates stay available
  // and missing playback assets (when uncached in SW) report a specific reason rather than crashing.
  await runSpire(["swarm", "stop", "--state-dir", obsStateDir, "--json"]);
  await stopFixtureServer(service);
  service = null;

  const offlineStart = await runSpire(["swarm", "start", "--config", obsCfgPath, "--state-dir", obsStateDir, "--json"]);
  assert.equal(offlineStart.code, 0, offlineStart.stdout);
  const offlineStatus = await runSpire(["swarm", "status", "--state-dir", obsStateDir, "--json"]);
  assert.equal(offlineStatus.json.state, "cached_offline");

  const offlineCompare = await runSpire([
    "rounds", "compare", fixture.seriesId, "1", "2", "--state-dir", obsStateDir, "--json",
  ]);
  assert.equal(offlineCompare.code, 0, offlineCompare.stdout);
  assert.deepEqual(offlineCompare.json.overall, fixture.expectedCompare.overall);

  const offlineReplayFullDown = await runSpire([
    "rounds", "replay", fixture.seriesId, "1", "--seed", "1000", "--phase", "eval",
    "--state-dir", obsStateDir, "--json",
  ]);
  assert.equal(offlineReplayFullDown.code, 0, offlineReplayFullDown.stdout);
  assert.equal(offlineReplayFullDown.json.ok, true);
  assert.equal(offlineReplayFullDown.json.seed, 1000);
  assert.ok(Number.isFinite(offlineReplayFullDown.json.floors), "offline replay preserves result summary");
  assert.ok(
    ["available", "asset_unavailable", "unavailable"].includes(offlineReplayFullDown.json.evidenceStatus),
    `unexpected offline status: ${offlineReplayFullDown.json.evidenceStatus}`,
  );

  await runSpire(["swarm", "stop", "--state-dir", obsStateDir, "--json"]);
  console.log("PASS: replay_cli_test (seed replay, paired analysis, missing/aged-out/invalid/timeout/offline, observer & controller)");
} finally {
  await runSpire(["swarm", "stop", "--state-dir", obsStateDir, "--json"]).catch(() => {});
  await runSpire(["swarm", "stop", "--state-dir", obs2StateDir, "--json"]).catch(() => {});
  await runSpire(["swarm", "stop", "--state-dir", ctrlStateDir, "--json"]).catch(() => {});
  await stopFixtureServer(service).catch(() => {});
  await rm(workDir, { recursive: true, force: true }).catch(() => {});
}
