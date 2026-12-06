import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFile } from "node:fs/promises";
import { parseArgs } from "node:util";
import { attachRelay } from "../signaling/local.mjs";
import { reports, waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";
import { fromHex, signAdmin, wireMessage } from "./protocol.mjs";

const { values: options } = parseArgs({
  options: { headless: { type: "boolean" }, "skip-build": { type: "boolean" }, chrome: { type: "string" } },
});
if (!options.headless) throw new Error("Run with --headless");

const room = "compute-endurance";
const hash = (text) => createHash("sha256").update(text).digest("hex");

// This fixture controls which valid, content-addressed payloads the admin can fetch.
async function installPeer(scope, id = "fixture") {
  const { MeshRoom } = await import("/mesh_room.mjs");
  const { PeerBlobs } = await import("/peer_blobs.mjs");
  const { LocalStore } = await import("/local_store.mjs");
  const store = new LocalStore(scope);
  const known = new Set();
  let mesh;
  const blobs = new PeerBlobs(store, () => mesh.blobPeers().sort((a, b) => a.remoteId.localeCompare(b.remoteId)),
    (digest) => known.has(digest));
  const requests = [];
  window.fixture = {
    requests,
    join(peer_id) {
      mesh?.close();
      mesh = new MeshRoom({
        url: location.origin.replace(/^http/, "ws") + "/rooms/" + scope.room, getIceServers: async () => [],
        hello: { peer_id, engine_version: scope.engineVersion, runtime: "control_plane", workers: 0 },
        replica: new Map(), apply: () => false, persistSync() {}, rates: () => [], onChange() {},
        onError: (error) => { throw error; },
        blobs: {
          receive(peer, message) {
            if (message.type === "blob_request") requests.push({ digest: message.digest, at: Date.now() });
            blobs.receive(peer, message);
          },
          disconnect: (peer) => blobs.disconnect(peer),
        },
      });
    },
    ready: () => mesh.ready.size,
    sources: () => mesh.blobPeers().map(({ remoteId }) => remoteId).sort(),
    disconnectSource: (id) => mesh.rtc.disconnect(mesh.ready.get(id)),
    async fetch(digest) { return new TextDecoder().decode(await blobs.get(digest)); },
    send(messages) { for (const message of messages) mesh.broadcast(message); },
    async seed(strings) {
      for (const text of strings) known.add(await store.putBlob(new TextEncoder().encode(text)));
    },
  };
  window.fixture.join(id);
}

// Keep the real admin session and its trainer input collection. A stubbed trainer
// lets the fixture focus on scheduling and storage rather than rollout throughput.
function instrumentTraining() {
  window.trained = [];
  const encode = (text) => new TextEncoder().encode(text);
  window.Worker = class extends Worker {
    constructor(url, options) {
      if (!String(url).endsWith("/train_worker.mjs")) {
        super(url, options);
        return;
      }
      const worker = {
        postMessage: ({ manifest, chunks }) => {
          window.trained.push({ id: manifest.id, chunks: chunks.map(({ manifest, result }) => [manifest.round, result.chunk_index]) });
          queueMicrotask(() => {
            const report = {
              bytes: encode("model " + manifest.id),
              initial_loss: 1, epochs: [[1, 1], [1, 1], [1, 1]], examples: 1, optimizer_steps: 1,
              ...(manifest.workload === "campaign_self_play" ? {
                analyticsBytes: encode("analytics " + manifest.id),
                strategic_initial_loss: 1, strategic_epochs: [[1, 1], [1, 1], [1, 1]],
                strategic_examples: 1, strategic_optimizer_steps: 1,
              } : {}),
            };
            worker.onmessage({ data: report });
          });
        },
        terminate() {},
      };
      return worker;
    }
  };
}

async function cacheContains(scope, hashes) {
  const { LocalStore } = await import("/local_store.mjs");
  const store = new LocalStore(scope);
  return Promise.all(hashes.map(async (digest) => Boolean(await store.getBlob(digest))));
}

function makeResult(manifest, digest, chunk_index = 0) {
  return wireMessage("result", {
    manifest_id: manifest.id, chunk_index, peer_id: "fixture", digest,
    summary: {
      count: 1, wins: 0, losses: 1, truncated: 0, hp: 0, decisions: 1, act_ii: 0, act_iii: 0,
      ...(manifest.workload === "campaign_self_play" ? {
        total_floors: 1, combats: 1, combat_wins: 0, combat_hp: 0, combat_deck_size: 10, card_claims: 0, card_skips: 0,
      } : {}),
    },
  });
}

async function scenario(devtools, origin) {
  const init = `(${instrumentTraining})()`;
  const admin = await devtools.open(`${origin}/?room=${room}`, undefined, { init });
  const evaluate = (tab, expression) => devtools.evaluate(tab.sessionId, expression);
  const status = async () => (await reports(devtools, [admin]))[0];
  const joined = await waitFor(async () => {
    const snapshot = await status();
    return snapshot.canSign && snapshot.joined && snapshot;
  }, "signing admin");
  const scope = { room, publicHex: joined.publicKey, engineVersion: joined.engineVersion };
  const backup = await evaluate(admin, `JSON.parse(localStorage.getItem(${JSON.stringify(`spire-admin:${new URL(origin).origin.replace(/^http/, "ws")}/${room}`)}))`);
  const key = await crypto.subtle.importKey("pkcs8", fromHex(backup.privateKey), "Ed25519", false, ["sign"]);
  const context = await devtools.call("Target.createBrowserContext");
  const peer = await devtools.open(`${origin}/fixture.html`, undefined, { browserContextId: context.browserContextId });
  await evaluate(peer, `(${installPeer})(${JSON.stringify(scope)})`);
  await waitFor(() => evaluate(peer, "fixture.ready()"), "fixture peer sync");

  const signedManifest = (series_id, round, rounds, model, chunk_count = 1) => signAdmin("manifest", {
    id: `${series_id}:${round}`, series_id, round, rounds, phase: "train", workload: "campaign_self_play",
    start_seed: 100 + (round - 1) * chunk_count, chunk_size: 1, chunk_count, engine_version: scope.engineVersion, model_revision: hash(model),
    simulations: 1, ascension: 0, width: 8, heads: 1, layers: 1, learning_rate: 0.001, eval_runs: 0, character: "ironclad",
    tactical_replay_rounds: 3, strategic_replay_rounds: 1,
  }, room, key);
  const blocked = await signAdmin("manifest", {
    id: "blocked:1", series_id: "blocked", round: 1, rounds: 1, phase: "train", workload: "tactical_self_play",
    start_seed: 100, chunk_size: 1, chunk_count: 1, engine_version: scope.engineVersion, model_revision: hash("blocked input"),
    simulations: 1, ascension: 0, width: 8, heads: 1, layers: 1, learning_rate: 0.001, eval_runs: 0,
  }, room, key);
  const history = await Promise.all([1, 2, 3, 4].map((r) => signedManifest("history", r, 4, `history model ${r - 1}`, r === 4 ? 2 : 1)));
  const done = await Promise.all([1, 2, 3].map((r) => signAdmin("training", {
    manifest_id: `history:${r}`, model_revision: hash(`history model ${r}`), analytics_revision: hash(`history analytics ${r}`),
    initial_loss: 1, epochs: [[1, 1], [1, 1], [1, 1]], examples: 1, optimizer_steps: 1,
    strategic_initial_loss: 1, strategic_epochs: [[1, 1], [1, 1], [1, 1]], strategic_examples: 1, strategic_optimizer_steps: 1,
  }, room, key)));
  const seeded = [
    "blocked input", ...[0, 1, 2, 3].map((r) => `history model ${r}`),
    ...[1, 2, 3, 4].map((r) => `history experience ${r}`), "last history experience",
    ...[1, 2, 3].map((r) => `history analytics ${r}`),
  ];
  const seed = (tab, strings) => evaluate(tab, `fixture.seed(${JSON.stringify(strings)})`);
  await seed(peer, seeded);
  await evaluate(admin, `(async () => {
    const { LocalStore } = await import("/local_store.mjs");
    const store = new LocalStore(${JSON.stringify(scope)});
    for (const text of ["history model 0", "history analytics 1", "history analytics 2", "history analytics 3"]) {
      await store.putBlob(new TextEncoder().encode(text));
    }
  })()`);

  const send = (messages) => evaluate(peer, `fixture.send(${JSON.stringify(messages)})`);
  const contains = (...texts) => evaluate(admin, `(${cacheContains})(${JSON.stringify(scope)}, ${JSON.stringify(texts.map(hash))})`);
  await send([blocked, makeResult(blocked, hash("missing experience"))]);
  await waitFor(async () => (await status()).trainingStatus?.includes("Waiting for experience"), "missing series enters backoff");
  assert.equal((await status()).experiments.find(({ manifest }) => manifest.id === blocked.id).modelReady, true);
  await send([...history, ...done, ...history.map((manifest, i) => makeResult(manifest, hash(`history experience ${i + 1}`)))]);
  await waitFor(async () => (await contains("history experience 1", "history experience 4")).every(Boolean),
    "admin eagerly cached experience before Round 4 completed");
  assert(!(await status()).experiments.some(({ manifest, training }) => manifest.id === "history:4" && training));
  assert.deepEqual(await contains("history model 0", "history analytics 1"), [true, true]);

  await send([makeResult(history[3], hash("last history experience"), 1)]);
  const advanced = await waitFor(async () => {
    const snapshot = await status();
    return snapshot.experiments.find(({ manifest }) => manifest.id === "history:4")?.training && snapshot;
  }, "another series trains while the first series lacks a blob", 12_000);
  assert.equal(advanced.experiments.find(({ manifest }) => manifest.id === "history:4").modelReady, false);
  assert.equal(advanced.experiments.find(({ manifest }) => manifest.id === blocked.id).training, undefined);
  assert.deepEqual(await evaluate(admin, "trained"), [{ id: "history:4", chunks: [[2, 0], [3, 0], [4, 0], [4, 1]] }]);
  await waitFor(async () => (await contains("history model 0", "history experience 1")).every((present) => !present),
    "obsolete trajectory and model are deleted");
  assert.deepEqual(await contains("history experience 2", "history experience 3", "history experience 4", "last history experience",
    "history model 3", "model history:4", "history analytics 1", "history analytics 2", "history analytics 3", "analytics history:4"),
  Array(10).fill(true));

  await seed(peer, ["missing experience"]);
  await evaluate(peer, 'fixture.join("fixture-reconnected")');
  await waitFor(async () => (await status()).experiments.find(({ manifest }) => manifest.id === blocked.id)?.training,
    "the blocked series resumes after a peer reconnects", 12_000);
  assert.equal((await status()).experiments.find(({ manifest }) => manifest.id === blocked.id).modelReady, false);
  assert.deepEqual(await contains("blocked input"), [true]);

  const canceled = await signedManifest("canceled", 1, 1, "blocked input");
  await send([canceled]);
  const canceledRun = async () => (await status()).experiments.find(({ manifest }) => manifest.id === canceled.id);
  await waitFor(async () => (await canceledRun())?.modelReady, "active round loads its input model");
  await send([await signAdmin("lifecycle", { manifest_id: canceled.id, status: "canceled", revision: 1 }, room, key)]);
  await waitFor(async () => (await canceledRun())?.lifecycle.status === "canceled", "canceled lifecycle applied");
  assert.equal((await canceledRun()).modelReady, false);
  return { pruned: ["old experience", "superseded model"], retained: ["replay window", "latest model", "all analytics"], concurrent: "both series trained" };
}

async function transferRotation(devtools, origin) {
  const scope = { room: "transfer-rotation", publicHex: "a".repeat(64), engineVersion: "transfer-engine" };
  const payload = "part".repeat(8192);
  const digest = hash(payload);
  const tabs = [];
  const contexts = [];
  const evaluate = (tab, expression) => devtools.evaluate(tab.sessionId, expression);
  try {
    for (const id of ["reader", "source-a", "source-b", "source-c"]) {
      const { browserContextId } = await devtools.call("Target.createBrowserContext");
      contexts.push(browserContextId);
      const tab = await devtools.open(`${origin}/fixture.html`, undefined, { browserContextId });
      tabs.push(tab);
      await evaluate(tab, `(${installPeer})(${JSON.stringify(scope)}, ${JSON.stringify(id)})`);
    }
    const [reader, a, b, c] = tabs;
    await evaluate(c, `fixture.seed([${JSON.stringify(payload)}])`);
    await waitFor(async () => (await evaluate(reader, "fixture.sources()")).length === 3, "three synced blob sources");
    await evaluate(reader, `void (fixture.download = fixture.fetch(${JSON.stringify(digest)}))`);
    const latest = (tab) => evaluate(tab, "fixture.requests.at(-1)");
    const first = await waitFor(() => latest(a), "only the first source receives the request");
    assert.equal(first.digest, digest);
    assert.equal(await latest(b), undefined);
    assert.equal(await latest(c), undefined);

    const stalled = await waitFor(() => latest(b), "request rotates after a silent source stalls");
    assert.equal(stalled.digest, digest);
    assert.equal(await latest(c), undefined);
    const disconnectedAt = await evaluate(reader, 'fixture.disconnectSource("source-b"); Date.now()');
    const last = await waitFor(() => latest(c), "request rotates immediately on disconnect");
    assert.equal(last.digest, digest);
    assert(stalled.at - first.at >= 1900);
    assert(last.at - disconnectedAt < 1500);
    assert.equal(await evaluate(reader, "fixture.download"), payload);
    assert.deepEqual(await Promise.all([a, b, c].map((tab) => evaluate(tab, "fixture.requests.length"))), [1, 1, 1]);
  } finally {
    for (const browserContextId of contexts) await devtools.call("Target.disposeBrowserContext", { browserContextId });
  }
}

const files = await loadSwarmAssets(options["skip-build"]);
files.set("/fixture.html", { type: "text/html", raw: Buffer.from("<!doctype html><script>window.swarmStatus = () => ({})</script>") });
for (const name of ["local_store", "mesh_room", "peer_blobs", "rtc_room"]) {
  files.set(`/${name}.mjs`, { type: "text/javascript", raw: await readFile(new URL(`./${name}.mjs`, import.meta.url)) });
}
const { origin, server, relay } = await serve(files, { attach: attachRelay });
try {
  await withChrome(options.chrome, async (devtools) => {
    console.log("Compute endurance", await scenario(devtools, origin));
    await transferRotation(devtools, origin);
    console.log("Blob transfers rotated on stall and disconnect");
  });
} finally {
  for (const socket of relay.clients) socket.terminate();
  relay.close();
  server.closeAllConnections();
  server.close();
}
