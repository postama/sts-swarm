import { chmod, mkdir, readFile, rm, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { parseArgs } from "node:util";
import { inviteLifetimeMs, signInvite } from "../signaling/invite.mjs";
import { waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets } from "./hosting.mjs";
import { runSpire, startFixtureServer, stopFixtureServer } from "./test/cli_harness.mjs";
import { buildResearchFixture } from "./test/research_fixture.mjs";

const { values: options } = parseArgs({
  options: {
    "skip-build": { type: "boolean", default: true },
    dir: { type: "string", default: "/tmp/spire-research-review" },
    chrome: { type: "string" },
    room: { type: "string", default: "research-review" },
  },
});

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

const { keys, pin, seriesId, messages, blobs } = await buildResearchFixture(options.room, engineVersion, {
  seriesId: "series-act1-review",
  label: "act1-review",
  evalStartSeed: 3000,
});

const validInvite = await signInvite({ room: options.room, exp: Date.now() + inviteLifetimeMs }, keys.privateKey);
const service = await startFixtureServer(assets, pin);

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
  await stopFixtureServer(service);
}
