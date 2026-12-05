import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { copyFile, mkdir, mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { basename, join, resolve } from "node:path";
import { parseArgs, promisify } from "node:util";
import { attachRelay } from "../signaling/local.mjs";
import { localDurability } from "../signaling/storage_local.mjs";
import { readBlob, modelBundle } from "./blobs.mjs";
import { openAdmin, selectExperiment, reports, waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";
import { pinAuthority, verifyAdmin } from "./protocol.mjs";

const execute = promisify(execFile);
const ml = resolve(import.meta.dirname, "../../ml");
const defaultCheckpoint = "1e4aa395334a59245cd79e8def280999f6359a6144a6446faa8fbce7d6a15d6e";
const { values: options } = parseArgs({ options: {
  headless: { type: "boolean" },
  "skip-build": { type: "boolean" },
  chrome: { type: "string" },
  checkpoint: { type: "string", default: defaultCheckpoint },
  root: { type: "string", default: join(ml, "artifacts") },
} });
if (!options.headless) throw new Error("Run with --headless");
assert.match(options.checkpoint, /^[0-9a-f]{64}$/);
const artifactSource = resolve(options.root);
const room = "hybrid";
const count = 4;

async function mlMix(...args) {
  const { stdout, stderr } = await execute("mix", args, {
    cwd: ml,
    env: { ...process.env, MIX_ENV: "accelerated", MIX_OS_CONCURRENCY_LOCK: "0" },
    timeout: 180_000,
  });
  if (stderr.trim()) console.error(stderr.trim());
  return stdout.trim().split("\n");
}

async function initializeArtifacts(root) {
  // Copy only the trusted parent and experiment. Keep test checkpoints in scratch.
  const checkpointDir = join(root, "tactical_checkpoint");
  await mkdir(checkpointDir, { recursive: true });
  const filename = `${options.checkpoint}.etf`;
  await copyFile(join(artifactSource, "tactical_checkpoint", filename), join(checkpointDir, filename));
  const [experiment] = (await mlMix("run", "-e",
    "[root, id] = System.argv(); IO.puts(SpireML.Artifact.read(root, :tactical_checkpoint, id).experiment)",
    "--", root, options.checkpoint)).slice(-1);
  assert.match(experiment, /^[0-9a-f]{64}$/);
  const experimentDir = join(root, "tactical_experiment");
  await mkdir(experimentDir, { recursive: true });
  await copyFile(join(artifactSource, "tactical_experiment", `${experiment}.etf`),
    join(experimentDir, `${experiment}.etf`));
}

async function launch(devtools, tab, workers, revision, seed) {
  const prior = await devtools.evaluate(tab.sessionId, "window.swarmStatus().manifest?.id");
  await devtools.evaluate(tab.sessionId, `(() => {
    const get = (id) => document.getElementById(id);
    get("new-experiment").click();
    get("workload").value = "tactical_self_play";
    get("workload").dispatchEvent(new Event("change", { bubbles: true }));
  })()`);
  await devtools.evaluate(tab.sessionId, `(() => {
    const get = (id) => document.getElementById(id);
    if (get("size").valueAsNumber !== 1) throw new Error("Unexpected Tactical chunk default");
    get("model-revision").value = ${JSON.stringify(revision)};
    get("simulations").value = 4;
    get("seed").value = ${seed};
    get("count").value = ${count};
    const form = get("experiment");
    if (!form.checkValidity()) {
      const invalid = Array.from(form.elements).filter((field) => field.validity && !field.validity.valid);
      throw new Error(invalid.map((field) => [field.name, field.value, field.validationMessage]).join("; "));
    }
    form.requestSubmit();
  })()`);

  const manifest = await waitFor(async () => {
    const status = await devtools.evaluate(tab.sessionId, "window.swarmStatus()");
    if (status.error) throw new Error(status.error);
    return status.manifest?.id !== prior && status.manifest?.model_revision === revision && status.manifest;
  }, "signed Tactical manifest");
  assert.equal(manifest.simulations, 4);

  const [first, second] = await waitFor(async () => {
    const snapshots = await Promise.all(workers.map(async ({ sessionId }) => {
      const selected = await devtools.evaluate(sessionId, `(async () => {
        const status = await window.swarmStatus();
        return status.manifest?.id === ${JSON.stringify(manifest.id)};
      })()`);
      if (!selected) await devtools.evaluate(sessionId, selectExperiment(manifest.id));
      return devtools.evaluate(sessionId, "window.swarmStatus()");
    }));
    for (const snapshot of snapshots) if (snapshot.error) throw new Error(snapshot.error);
    return snapshots.every((status) => status.manifest?.id === manifest.id &&
      status.results.length === count && status.durableChunks.length === count) && snapshots;
  }, `Tactical experience for seed ${seed}`);

  const digests = (status) => status.results.map(({ digest }) => digest).sort();
  assert.deepEqual(digests(first), digests(second));
  const results = first.results.toSorted((a, b) => a.chunk_index - b.chunk_index);
  assert.equal(new Set(results.map(({ peer_id }) => peer_id)).size, workers.length);
  assert.equal(new Set(digests(first)).size, count);
  return { manifest, results };
}

async function verifyStore(origin, authority, manifest, results) {
  const index = new URL(`/rooms/${room}/index?admin=${authority.publicHex}`, origin);
  const response = await fetch(index);
  assert(response.ok);
  const pointers = await response.json();
  const read = async (digest) => JSON.parse(new TextDecoder().decode(await readBlob(origin, digest)));
  assert.deepEqual(await read(pointers[`${manifest.id}/manifest`]), manifest);
  await verifyAdmin(manifest, authority);

  for (const result of results) {
    const ordinal = result.chunk_index;
    const indexed = await read(pointers[`${manifest.id}/chunks/${ordinal}`]);
    assert.equal(indexed.digest, result.digest);
    const [version, id, model, index, episodes] = await read(result.digest);
    assert.deepEqual([version, id, model, index], [1, manifest.id, manifest.model_revision, ordinal]);
    assert.deepEqual(episodes.map(([seed]) => seed), [manifest.start_seed + ordinal]);
    assert(episodes.every(([, , decisions, outcome, frames]) =>
      outcome === null ? frames.length === 0 : outcome.length === 2 && frames.length === decisions));
  }
}

async function learn(devtools, browser, origin, root, initial) {
  const { tab, workerUrl } = await openAdmin(devtools, origin, room);
  await devtools.evaluate(tab.sessionId, `(() => {
    const warn = console.warn;
    console.warn = (...args) => {
      if (args[0] === "Replay worker failed") window.replayFailure = args.map(String).join("\\n");
      return warn.apply(console, args);
    };
  })()`);
  const url = new URL(workerUrl);
  const authority = await pinAuthority(room, url.searchParams.get("admin"));
  const workers = await Promise.all([devtools.open(workerUrl), devtools.open(workerUrl)]);
  await waitFor(async () => {
    const statuses = await reports(devtools, workers);
    return statuses.every((status) => status.joined && status.connected === workers.length);
  }, "control and both compute peers connected by WebRTC");

  const rounds = [];
  let previous = initial;
  const out = join(root, "models");
  for (const seed of [101, 201]) {
    const { manifest, results } = await launch(devtools, tab, workers, previous.model_revision, seed);
    await verifyStore(origin, authority, manifest, results);
    console.log(`Verified ${results.length} durable trajectories for seeds ${seed}–${seed + count - 1}`);

    const replayable = results.find(({ summary }) => !summary.truncated);
    assert.ok(replayable, "At least one Tactical seed finished");
    await devtools.evaluate(tab.sessionId, selectExperiment(manifest.id));
    await devtools.evaluate(tab.sessionId,
      `document.querySelectorAll('button[aria-label^="Inspect seed"]')[${replayable.chunk_index}].click()`);
    await waitFor(() => devtools.evaluate(tab.sessionId, `(() => {
      const error = document.querySelector("#run-inspector [role=alert]");
      if (error) throw new Error(window.replayFailure ?? error.textContent);
      return document.querySelector("#inspector-verification")?.textContent === "Verified against Tactical experience" &&
        Boolean(document.querySelector(".combat-actions li"));
    })()`), "Tactical replay matches the stored episode and renders actions");
    assert.equal(await devtools.evaluate(tab.sessionId, 'document.querySelector("#inspector-seed").valueAsNumber'),
      seed + replayable.chunk_index);
    await devtools.evaluate(tab.sessionId, `document.querySelector("#run-inspector button").click()`);
    await waitFor(() => devtools.evaluate(tab.sessionId, '!document.querySelector("#run-inspector")'), "Tactical inspector closes");
    await devtools.evaluate(tab.sessionId, `document.querySelector("#show-experiments").click()`);

    const output = await mlMix("spire.swarm_learn", "--root", root, "--out", out,
      "--store", origin, "--manifest-id", manifest.id, "--room", room, "--admin", authority.publicHex,
      "--checkpoint", previous.checkpoint_sha256, "--epochs", "1");
    const next = JSON.parse(output.at(-1));
    assert.equal(next.chunks, count);
    assert.equal(next.manifest_id, manifest.id);
    assert(next.training_decisions > 0);
    assert.notEqual(next.checkpoint_sha256, previous.checkpoint_sha256);
    assert.notEqual(next.model_revision, previous.model_revision);

    const [before, after] = await Promise.all([
      modelBundle(origin, previous.model_revision), modelBundle(origin, next.model_revision),
    ]);
    assert.equal(after.schema.checkpoint_sha256, next.checkpoint_sha256);
    assert.notDeepEqual(Buffer.from(after.bytes), Buffer.from(before.bytes));
    const { stdout: parity } = await execute(process.execPath, [
      join(ml, "test/onnx_parity.mjs"), join(out, next.model_revision),
    ]);
    rounds.push({ used_model_revision: previous.model_revision, ...next, onnx_error: JSON.parse(parity) });
    previous = next;
  }
  console.log(JSON.stringify({ browser: browser.product, provider: "wasm", rounds }, null, 2));
}

const files = await loadSwarmAssets(options["skip-build"]);
const scratch = await mkdtemp(join(tmpdir(), "spire-hybrid-"));
let service;
try {
  const root = join(scratch, "artifacts");
  await initializeArtifacts(root);
  service = await serve(files, {
    attach: attachRelay,
    handleRequest: localDurability(join(scratch, "store")),
  });
  const out = join(root, "models");
  const output = await mlMix("spire.export", "--checkpoint", options.checkpoint,
    "--root", root, "--out", out, "--store", service.origin);
  const bundle = output.find((line) => line.startsWith("ONNX bundle "));
  assert(bundle, output.join("\n"));
  const initial = { checkpoint_sha256: options.checkpoint, model_revision: basename(bundle) };
  await withChrome(options.chrome, (devtools, browser) => learn(devtools, browser, service.origin, root, initial));
} finally {
  if (service) {
    for (const socket of service.relay.clients) socket.terminate();
    service.relay.close();
    service.server.closeAllConnections();
    service.server.close();
  }
  await rm(scratch, { recursive: true, force: true });
}
