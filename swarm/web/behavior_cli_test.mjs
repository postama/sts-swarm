import { otpControlVm, otpRoundId, otpWireMessage } from "./otp_bridge.mjs";
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { chmod, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { parseArgs } from "node:util";
import { inviteLifetimeMs, roomAdmission, signInvite } from "../signaling/invite.mjs";
import { attachRelay } from "../signaling/local.mjs";
import { roomName } from "../signaling/room.mjs";
import { aggregateTrends } from "../ui/src/trends.js";
import { sha256 } from "./blobs.mjs";
import { addCampaignAnalytics, encodeCampaignRollup } from "./campaign_experience.mjs";
import { waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";
import { signAdmin, toHex } from "./protocol.mjs";

const { values: options } = parseArgs({
  options: {
    headless: { type: "boolean" },
    "skip-build": { type: "boolean" },
    chrome: { type: "string" },
  },
});
if (!options.headless) throw new Error("Run with --headless");

const SPIRE_BIN = join(import.meta.dirname, "../bin/spire");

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

async function startFixtureServer(assets, pin, port = 0) {
  return await serve(assets, {
    port,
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

function makeSummary({ floors, win = false, truncated = false, claims = 1, skips = 1, combats = 2, combatWins = 1 }) {
  return {
    count: 1,
    wins: win ? 1 : 0,
    losses: win || truncated ? 0 : 1,
    truncated: truncated ? 1 : 0,
    hp: win ? 25 : (truncated ? 10 : 0),
    decisions: 30 + floors * 5,
    act_ii: Number(floors >= 8),
    act_iii: Number(floors >= 14),
    total_floors: floors,
    combats,
    combat_wins: combatWins,
    combat_hp: combats * 10,
    combat_deck_size: combats * 12,
    card_claims: claims,
    card_skips: skips,
  };
}

function buildRollupFromRuns(runs) {
  const rollup = { version: 1, by_character: Object.create(null) };
  for (const run of runs) {
    addCampaignAnalytics(rollup, run);
  }
  return rollup;
}

async function buildBehaviorFixture(room, engineVersion) {
  const keys = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const pin = toHex(await crypto.subtle.exportKey("raw", keys.publicKey));
  const backup = {
    room,
    publicKey: pin,
    privateKey: toHex(await crypto.subtle.exportKey("pkcs8", keys.privateKey)),
  };

  const common = {
    workload: "campaign_self_play",
    character: "all",
    ascension: 0,
    simulations: 4,
    width: 16,
    heads: 2,
    layers: 1,
    learning_rate: 0.003,
    chunk_size: 1,
    eval_runs: 0,
    eval_start_seed: 0,
    strategic_replay_rounds: 1,
    tactical_replay_rounds: 3,
    engine_version: engineVersion,
  };

  const messages = [];
  const blobs = []; // { digest, base64 }
  const rollupsByDigest = new Map();
  const seriesCompleteEntries = [];

  async function addRound(seriesId, round, opts) {
    const manifest = await signAdmin(otpControlVm, "manifest", {
      ...common,
      series_id: seriesId,
      label: opts.label,
      id: await otpRoundId(seriesId, round),
      round,
      rounds: opts.rounds,
      phase: "train",
      character: opts.character ?? "all",
      start_seed: opts.startSeed,
      chunk_count: opts.chunkCount,
      model_revision: `${round}`.repeat(64),
      created_at: 1_700_000_000_000 + round * 1000,
    }, room, keys.privateKey);
    messages.push(manifest);

    const results = await Promise.all(opts.summaries.map((summary, chunk_index) => otpWireMessage("result", {
      manifest_id: manifest.id,
      chunk_index,
      peer_id: "fixture-pub",
      digest: `${seriesId.slice(-1)}${String(round).padStart(2, "0")}${String(chunk_index).padStart(61, "0")}`.replace(/[^0-9a-f]/g, "a"),
      summary,
    })));
    messages.push(...results);

    let training = null;
    if (opts.withTraining !== false) {
      let analyticsRevision = opts.analyticsRevisionOverride ?? null;
      if (opts.rollupObj) {
        const bytes = new Uint8Array(encodeCampaignRollup(opts.rollupObj));
        analyticsRevision = await sha256(bytes);
        if (opts.seedBlob !== false) {
          blobs.push({ digest: analyticsRevision, base64: bytes.toBase64() });
        }
        rollupsByDigest.set(analyticsRevision, opts.rollupObj);
      } else if (opts.rawInvalidBlobBytes) {
        analyticsRevision = await sha256(opts.rawInvalidBlobBytes);
        blobs.push({ digest: analyticsRevision, base64: opts.rawInvalidBlobBytes.toBase64() });
      }
      training = await signAdmin(otpControlVm, "training", {
        manifest_id: manifest.id,
        model_revision: `${round + 1}`.repeat(64),
        initial_loss: 1.4,
        epochs: [[1.2, 0.3], [1.1, 0.25], [1.0, 0.2]],
        examples: 60,
        optimizer_steps: 10,
        completed_at: 1_700_000_000_500 + round * 1000,
        strategic_initial_loss: 0.4,
        strategic_epochs: [[0.35, 0.15], [0.3, 0.12], [0.25, 0.1]],
        strategic_examples: 20,
        strategic_optimizer_steps: 5,
        analytics_revision: analyticsRevision,
      }, room, keys.privateKey);
      messages.push(training);
    }

    return { manifest, lifecycle: { status: "active", revision: 0 }, results, training };
  }

  // Series 1: Complete 3-round series with UNEQUAL sample sizes across rounds and multiple characters!
  // start_seed=100 -> 100%4=0 (ironclad), 101%4=1 (silent), 102%4=2 (defect), 103%4=3 (watcher)
  // R1: 4 runs (ironclad, silent, defect, watcher)
  const r1Runs = [
    {
      summary: makeSummary({ floors: 4, claims: 3, skips: 1 }),
      analytics: {
        character: "ironclad",
        cards: { BGBodySlam: [4, 1, 1], BGDropkick: [2, 0, 0] },
        relics: ["BoardGame:BurningBlood"],
        campfire: [1, 2],
        elites: [2, 1],
        shops: [2, 1],
        killed_by: "BoardGame:Gremlin Nob",
      },
    },
    {
      summary: makeSummary({ floors: 6, claims: 2, skips: 2 }),
      analytics: {
        character: "silent",
        cards: { BGBodySlam: [2, 1, 0], BGBackflip: [3, 2, 1] },
        relics: ["BoardGame:Anchor"],
        campfire: [2, 1],
        elites: [1, 0],
        shops: [1, 0],
        killed_by: "BoardGame:2 Louse",
      },
    },
    {
      summary: makeSummary({ floors: 3, claims: 1, skips: 1 }),
      analytics: {
        character: "defect",
        cards: { BGLeap: [2, 1, 0] },
        relics: [],
        campfire: [1, 0],
        elites: [0, 0],
        shops: [0, 0],
        killed_by: "BoardGame:Gremlin Nob",
      },
    },
    {
      summary: makeSummary({ floors: 5, claims: 1, skips: 0 }),
      analytics: {
        character: "watcher",
        cards: { BGEruption: [1, 1, 1] },
        relics: [],
        campfire: [0, 1],
        elites: [1, 1],
        shops: [1, 0],
        killed_by: "BoardGame:2 Louse",
      },
    },
  ];
  // R2: 1 run (ironclad only, seed=104 -> 104%4=0) -> unequal sample size in early window [R1, R2]!
  const r2Runs = [
    {
      summary: makeSummary({ floors: 10, win: true, claims: 4, skips: 0 }),
      analytics: {
        character: "ironclad",
        cards: { BGBodySlam: [2, 2, 1], BGInflame: [2, 1, 0] },
        relics: ["BoardGame:BurningBlood"],
        campfire: [0, 2],
        elites: [1, 1],
        shops: [2, 1],
        killed_by: null,
      },
    },
  ];
  // R3: 2 runs (ironclad + silent, seeds 108, 109)
  const r3Runs = [
    {
      summary: makeSummary({ floors: 12, win: true, claims: 3, skips: 1 }),
      analytics: {
        character: "ironclad",
        cards: { BGBodySlam: [3, 3, 2], BGInflame: [3, 2, 1] },
        relics: ["BoardGame:Anchor", "BoardGame:BurningBlood"],
        campfire: [1, 3],
        elites: [2, 2],
        shops: [3, 1],
        killed_by: null,
      },
    },
    {
      summary: makeSummary({ floors: 8, claims: 2, skips: 2 }),
      analytics: {
        character: "silent",
        cards: { BGBackflip: [4, 3, 1] },
        relics: ["BoardGame:Anchor"],
        campfire: [1, 1],
        elites: [1, 1],
        shops: [1, 1],
        killed_by: "BoardGame:Gremlin Nob",
      },
    },
  ];

  const completeSeries = "series-beh-complete";
  seriesCompleteEntries.push(await addRound(completeSeries, 1, {
    label: "beh-complete", rounds: 3, startSeed: 100, chunkCount: 4,
    summaries: r1Runs.map((r) => r.summary), rollupObj: buildRollupFromRuns(r1Runs),
  }));
  seriesCompleteEntries.push(await addRound(completeSeries, 2, {
    label: "beh-complete", rounds: 3, startSeed: 104, chunkCount: 1,
    summaries: r2Runs.map((r) => r.summary), rollupObj: buildRollupFromRuns(r2Runs),
  }));
  seriesCompleteEntries.push(await addRound(completeSeries, 3, {
    label: "beh-complete", rounds: 3, startSeed: 108, chunkCount: 2,
    summaries: r3Runs.map((r) => r.summary), rollupObj: buildRollupFromRuns(r3Runs),
  }));

  // Series 2: Sparse & degraded rollups (R1 loaded, R2 missing manifest, R3 unavailable rollup,
  // R4 missing training report, R5 invalid rollup blob, R6 loaded rollup with partial results 1/2).
  const sparseSeries = "series-beh-sparse";
  const singleIroncladRun = [r1Runs[0]];
  await addRound(sparseSeries, 1, {
    label: "beh-sparse", rounds: 6, character: "ironclad", startSeed: 200, chunkCount: 1,
    summaries: [makeSummary({ floors: 5, claims: 2, skips: 1 })],
    rollupObj: buildRollupFromRuns(singleIroncladRun),
  });
  // R2 intentionally omitted (missing manifest gap).
  await addRound(sparseSeries, 3, {
    label: "beh-sparse", rounds: 6, character: "ironclad", startSeed: 210, chunkCount: 1,
    summaries: [makeSummary({ floors: 6, claims: 3, skips: 1 })],
    analyticsRevisionOverride: "e".repeat(64), // Never seeded on publisher -> unavailable!
  });
  await addRound(sparseSeries, 4, {
    label: "beh-sparse", rounds: 6, character: "ironclad", startSeed: 220, chunkCount: 1,
    summaries: [makeSummary({ floors: 7, claims: 1, skips: 3 })],
    withTraining: false, // Missing training report -> result-summary metrics still available!
  });
  await addRound(sparseSeries, 5, {
    label: "beh-sparse", rounds: 6, character: "ironclad", startSeed: 230, chunkCount: 1,
    summaries: [makeSummary({ floors: 4, claims: 2, skips: 2 })],
    rawInvalidBlobBytes: new TextEncoder().encode(JSON.stringify({ version: 99, by_character: {} })),
  });
  await addRound(sparseSeries, 6, {
    label: "beh-sparse", rounds: 6, character: "ironclad", startSeed: 240, chunkCount: 2,
    summaries: [makeSummary({ floors: 8, claims: 2, skips: 0 })], // Only 1 of 2 chunks -> partial results!
    rollupObj: buildRollupFromRuns([{ ...r1Runs[0], summary: makeSummary({ floors: 8 }) }]),
  });

  return {
    keys,
    pin,
    backup,
    completeSeries,
    sparseSeries,
    seriesCompleteEntries,
    rollupsByDigest,
    messages,
    blobs,
    manifestCount: new Set(messages.filter((m) => m.type === "manifest").map((m) => m.id)).size,
  };
}

async function openPublisherWithBlobs(devtools, origin, room, pin, engineVersion, validInvite, fixture) {
  const { browserContextId } = await devtools.call("Target.createBrowserContext");
  const pubUrl = new URL("/control.html", origin);
  pubUrl.searchParams.set("room", room);
  pubUrl.searchParams.set("admin", pin);
  pubUrl.searchParams.set("invite", validInvite);
  const tab = await devtools.open(pubUrl.href, `(async () => {
    const { LocalStore } = await import("/test-local-store.mjs");
    const store = new LocalStore(${JSON.stringify({ room, publicHex: pin, engineVersion })});
    await store.persist(${JSON.stringify(fixture.messages)});
    for (const item of ${JSON.stringify(fixture.blobs)}) {
      const bytes = Uint8Array.fromBase64(item.base64);
      await store.putBlob(bytes);
    }
  })()`, { browserContextId });
  await waitFor(
    () => devtools.evaluate(tab.sessionId, `swarmStatus().joined && swarmStatus().experiments.length === ${fixture.manifestCount}`),
    "publisher joins private relay with signed behavior fixture and rollup blobs",
  );
  return {
    tab,
    close: async () => {
      await devtools.close(tab).catch(() => {});
      await devtools.call("Target.disposeBrowserContext", { browserContextId }).catch(() => {});
    },
  };
}

const assets = await loadSwarmAssets(options["skip-build"]);
assets.set("/test-local-store.mjs", {
  raw: await readFile(new URL("./local_store.mjs", import.meta.url)),
  type: "text/javascript",
});
const { engine_version: engineVersion } = JSON.parse(assets.get("/engine-version.json").raw.toString("utf8"));
const room = "behavior-cli-m3a";
const fixture = await buildBehaviorFixture(room, engineVersion);
const validInvite = await signInvite({ room, exp: Date.now() + inviteLifetimeMs }, fixture.keys.privateKey);

const workDir = await mkdtemp(join(tmpdir(), "sp-beh-"));
const obsStateDir = join(workDir, "obs");
const ctrlStateDir = join(workDir, "ctrl");
const inviteFile = join(workDir, "invite.tok");
const keyFile = join(workDir, "admin-key.json");
const obsConfigPath = join(workDir, "observer.json");
const ctrlConfigPath = join(workDir, "controller.json");

let service = await startFixtureServer(assets, fixture.pin, 0);
const fixedPort = service.server.address().port;

try {
  await writeFile(inviteFile, `${validInvite}\n`, { mode: 0o600 });
  await chmod(inviteFile, 0o600);
  await writeFile(keyFile, `${JSON.stringify(fixture.backup, null, 2)}\n`, { mode: 0o600 });
  await chmod(keyFile, 0o600);
  await writeFile(obsConfigPath, JSON.stringify({
    origin: service.origin,
    room,
    admin: fixture.pin,
    engineVersion,
    inviteFile,
    ...(options.chrome ? { chrome: options.chrome } : {}),
  }, null, 2), { mode: 0o600 });
  await writeFile(ctrlConfigPath, JSON.stringify({
    mode: "controller",
    origin: service.origin,
    room,
    admin: fixture.pin,
    engineVersion,
    limits: { maxRounds: 5, maxRunsPerRound: 8, maxTotalRuns: 40, maxSimulations: 4, maxConcurrentSeries: 1 },
    ...(options.chrome ? { chrome: options.chrome } : {}),
  }, null, 2), { mode: 0o600 });

  await withChrome(options.chrome, async (devtools) => {
    const publisher = await openPublisherWithBlobs(
      devtools, service.origin, room, fixture.pin, engineVersion, validInvite, fixture,
    );

    try {
      // 1. Start observer daemon & sync metadata (rollups are ONLY on publisher until requested!).
      const obsStart = await runSpire(["swarm", "start", "--config", obsConfigPath, "--state-dir", obsStateDir, "--json"]);
      assert.equal(obsStart.code, 0, `observer start failed: ${obsStart.stdout} ${obsStart.stderr}`);
      await waitFor(async () => {
        const st = await runSpire(["swarm", "status", "--state-dir", obsStateDir, "--json"]);
        return st.json?.ok && st.json.state === "synced_live" && st.json.coverage.trackedManifests === fixture.manifestCount
          ? st.json : null;
      }, "observer syncs fixture metadata", 45_000);

      // Provision & start controller daemon to verify observer/controller read-path parity.
      const prov = await runSpire([
        "swarm", "provision-controller", "--config", ctrlConfigPath, "--key-file", keyFile,
        "--state-dir", ctrlStateDir, "--json",
      ]);
      assert.equal(prov.code, 0, `provision failed: ${prov.stdout}`);
      const ctrlStart = await runSpire(["swarm", "start", "--config", ctrlConfigPath, "--state-dir", ctrlStateDir, "--json"]);
      assert.equal(ctrlStart.code, 0, `controller start failed: ${ctrlStart.stdout}`);
      await waitFor(async () => {
        const st = await runSpire(["swarm", "status", "--state-dir", ctrlStateDir, "--json"]);
        return st.json?.ok && st.json.state === "synced_live" && st.json.coverage.trackedManifests === fixture.manifestCount
          ? st.json : null;
      }, "controller syncs fixture metadata", 45_000);

      // --- Check 1: Full series behavior retrieved via PeerBlobs matches shared UI calculation ---
      const behAllRes = await runSpire([
        "experiments", "behavior", fixture.completeSeries,
        "--from-round", "1", "--to-round", "3", "--character", "all",
        "--state-dir", obsStateDir, "--json",
      ]);
      assert.equal(behAllRes.code, 0, `behavior all failed: ${behAllRes.stdout} ${behAllRes.stderr}`);
      assert.equal(behAllRes.stderr, "");
      const behAll = behAllRes.json;
      assert.equal(behAll.ok, true);
      assert.equal(behAll.schemaVersion, 1);
      assert.equal(behAll.state, "synced_live");
      assert.equal(behAll.scope.room, room);
      assert.equal(behAll.scope.admin, fixture.pin);
      assert.equal(behAll.scope.engineVersion, engineVersion);
      assert.equal(behAll.behaviorCoverage.rollupFetch.digestsLoaded, 3);
      assert.equal(behAll.behaviorCoverage.rollupFetch.digestsUnavailable, 0);

      // Compare against shared UI aggregateTrends().
      const uiAll = aggregateTrends(fixture.seriesCompleteEntries, fixture.rollupsByDigest, {
        ascension: 0, series: fixture.completeSeries, character: "all",
      });
      assert.equal(behAll.mix.runs, uiAll.mix.runs);
      assert.equal(behAll.mix.meanFloors, uiAll.mix.meanFloors);
      assert.equal(behAll.mix.winRate, uiAll.mix.winRate);
      assert.equal(behAll.mix.restRate, uiAll.mix.restRate);
      assert.equal(behAll.mix.smithRate, uiAll.mix.smithRate);
      assert.equal(behAll.mix.eliteWinRate, uiAll.mix.eliteWinRate);
      assert.equal(behAll.tables.runEnders.losses, uiAll.losses);
      assert.equal(behAll.tables.cards.rows.length, uiAll.cards.length);
      for (const uiCard of uiAll.cards) {
        const cliCard = behAll.tables.cards.rows.find((c) => c.key === uiCard.key);
        assert.ok(cliCard, `missing card ${uiCard.key}`);
        assert.equal(cliCard.offered, uiCard.offered);
        assert.equal(cliCard.picked, uiCard.picked);
        assert.equal(cliCard.upgraded, uiCard.upgraded);
        assert.equal(cliCard.pickRate, uiCard.pickRate);
        assert.equal(cliCard.avgFloors, uiCard.avgFloors);
        assert.equal(cliCard.winRate, uiCard.winRate);
        assert.equal(cliCard.pickRateDelta, uiCard.pickRateDelta);
      }
      for (const uiRelic of uiAll.relics) {
        const cliRelic = behAll.tables.relics.rows.find((x) => x.key === uiRelic.key);
        assert.equal(cliRelic.acquired, uiRelic.acquired);
        assert.equal(cliRelic.avgFloors, uiRelic.avgFloors);
        assert.equal(cliRelic.winRate, uiRelic.winRate);
      }
      for (const uiEnder of uiAll.runEnders) {
        const cliEnder = behAll.tables.runEnders.rows.find((x) => x.key === uiEnder.key);
        assert.equal(cliEnder.deaths, uiEnder.deaths);
        assert.equal(cliEnder.lossShare, uiEnder.lossShare);
      }
      // Weighted window check with unequal samples: early=[R1(4 runs, 18 floors), R2(1 run, 10 floors)] -> 28/5 = 5.6
      assert.deepEqual(behAll.windowSplit.earlyRounds, [1, 2]);
      assert.deepEqual(behAll.windowSplit.lateRounds, [3]);
      assert.equal(behAll.windows.floors.early.numerator, 28);
      assert.equal(behAll.windows.floors.early.denominator, 5);
      assert.equal(behAll.windows.floors.early.value, 28 / 5);

      // --- Check 2: Single-character filter, range clipping, and bounded table output ---
      const behIronRes = await runSpire([
        "experiments", "behavior", fixture.completeSeries,
        "--from-round", "1", "--to-round", "3", "--character", "ironclad",
        "--table-limit", "1", "--state-dir", obsStateDir, "--json",
      ]);
      assert.equal(behIronRes.code, 0, behIronRes.stdout);
      const behIron = behIronRes.json;
      const uiIron = aggregateTrends(fixture.seriesCompleteEntries, fixture.rollupsByDigest, {
        ascension: 0, series: fixture.completeSeries, character: "ironclad",
      });
      assert.equal(behIron.mix.runs, uiIron.mix.runs);
      assert.equal(behIron.mix.meanFloors, uiIron.mix.meanFloors);
      assert.equal(behIron.tables.cards.returned, 1);
      assert.equal(behIron.tables.cards.truncated, true);
      assert.equal(behIron.tables.cards.totalRows, uiIron.cards.length);
      assert.equal(behIron.tables.cards.rows[0].key, uiIron.cards[0].key);

      // Range clipping: R2..R3 only
      const behClipRes = await runSpire([
        "experiments", "behavior", fixture.completeSeries,
        "--from-round", "2", "--to-round", "3", "--character", "all",
        "--state-dir", obsStateDir, "--json",
      ]);
      assert.equal(behClipRes.code, 0);
      assert.deepEqual(behClipRes.json.rounds.map((r) => r.round), [2, 3]);
      assert.equal(behClipRes.json.range.hasEarlierRounds, true);
      assert.equal(behClipRes.json.range.earlierPage.toRound, 1);

      // Range bound rejection (> 50 rounds)
      const tooWideRes = await runSpire([
        "experiments", "behavior", fixture.completeSeries,
        "--from-round", "1", "--to-round", "51", "--state-dir", obsStateDir, "--json",
      ]);
      assert.equal(tooWideRes.code, 1);
      assert.equal(tooWideRes.json.error.code, "RANGE_TOO_LARGE");

      // --- Check 3: Controller read-path parity ---
      const ctrlBehRes = await runSpire([
        "experiments", "behavior", fixture.completeSeries,
        "--from-round", "1", "--to-round", "3", "--character", "all",
        "--state-dir", ctrlStateDir, "--json",
      ]);
      assert.equal(ctrlBehRes.code, 0, ctrlBehRes.stdout);
      assert.deepEqual(ctrlBehRes.json.mix, behAll.mix);
      assert.deepEqual(ctrlBehRes.json.windows, behAll.windows);
      assert.deepEqual(ctrlBehRes.json.rounds, behAll.rounds);
      assert.deepEqual(ctrlBehRes.json.tables, behAll.tables);

      // --- Check 4: Sparse range with missing manifest, unavailable rollup, missing training, invalid rollup, partial results ---
      const sparseRes = await runSpire([
        "experiments", "behavior", fixture.sparseSeries,
        "--from-round", "1", "--to-round", "6", "--character", "ironclad",
        "--timeout-ms", "2500", "--state-dir", obsStateDir, "--json",
      ]);
      assert.equal(sparseRes.code, 0, `sparse behavior failed: ${sparseRes.stdout} ${sparseRes.stderr}`);
      const sp = sparseRes.json;
      assert.deepEqual(sp.behaviorCoverage.missingManifestRounds, [2]);
      assert.deepEqual(sp.behaviorCoverage.unavailableRollupRounds, [3]);
      assert.deepEqual(sp.behaviorCoverage.missingTrainingReportRounds, [4]);
      assert.deepEqual(sp.behaviorCoverage.invalidRollupRounds, [5]);
      assert.deepEqual(sp.behaviorCoverage.partialResultRounds, [6]);
      assert.deepEqual(sp.behaviorCoverage.loadedRollupRounds, [1, 6]);
      assert.deepEqual(sp.windowSplit.earlyRounds, [1, 2, 3]);
      assert.deepEqual(sp.windowSplit.lateRounds, [4, 5, 6]);
      // Result-summary metrics remain usable on R3 (unavailable rollup) and R4 (missing training report).
      assert.equal(sp.rounds[2].metrics.claims.status, "ok");
      assert.equal(sp.rounds[3].metrics.claims.status, "ok");
      assert.equal(sp.behaviorCoverage.rollupFetch.digestsLoaded, 2);
      assert.equal(sp.behaviorCoverage.perMetric.claims.contributingRounds, 4);
      assert.equal(sp.behaviorCoverage.perMetric.floors.contributingRounds, 2);
      // Partial result chunk at R6 prevents claiming a complete loss denominator.
      assert.equal(sp.tables.runEnders.lossDenominatorComplete, false);
      assert.equal(sp.tables.runEnders.losses, null);
      assert.equal(sp.tables.runEnders.rows[0].lossShare, null);

      // Observer remains strictly read-only.
      const obsStatusAfter = await runSpire(["swarm", "status", "--state-dir", obsStateDir, "--json"]);
      assert.equal(obsStatusAfter.json.browser.canSign, false);
      assert.equal(obsStatusAfter.json.browser.workers, 0);
    } finally {
      await publisher.close();
    }
  });

  // --- Check 5: Offline cached restoration after stopping server and restarting observer ---
  await stopFixtureServer(service);
  service = null;
  await runSpire(["swarm", "stop", "--state-dir", obsStateDir, "--json"]);
  const obsOfflineStart = await runSpire(["swarm", "start", "--config", obsConfigPath, "--state-dir", obsStateDir, "--json"]);
  assert.equal(obsOfflineStart.code, 0, `offline restart failed: ${obsOfflineStart.stdout}`);

  const offlineBehRes = await runSpire([
    "experiments", "behavior", fixture.completeSeries,
    "--from-round", "1", "--to-round", "3", "--character", "all",
    "--timeout-ms", "2000", "--state-dir", obsStateDir, "--json",
  ]);
  assert.equal(offlineBehRes.code, 0, `offline behavior failed: ${offlineBehRes.stdout}`);
  const off = offlineBehRes.json;
  assert.equal(off.state, "cached_offline");
  assert.equal(off.coverage.state, "cached_offline");
  assert.equal(off.behaviorCoverage.rollupFetch.digestsLoaded, 3);
  assert.equal(off.mix.runs, 7);
  assert.equal(off.tables.runEnders.losses, 5);

  // Verify fixed port reference unused warning suppression
  void fixedPort;
  console.log("PASS: training behavior CLI, peer rollup retrieval, sparse coverage, offline cache, and controller parity verified.");
} finally {
  await runSpire(["swarm", "stop", "--state-dir", obsStateDir, "--json"]).catch(() => {});
  await runSpire(["swarm", "stop", "--state-dir", ctrlStateDir, "--json"]).catch(() => {});
  await stopFixtureServer(service).catch(() => {});
  await rm(workDir, { recursive: true, force: true });
}
