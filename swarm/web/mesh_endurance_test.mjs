import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { parseArgs } from "node:util";
import { attachRelay } from "../signaling/local.mjs";
import { waitFor, withChrome } from "./chrome.mjs";
import { loadAssets, serve } from "./hosting.mjs";
import { pinAuthority, signAdmin, toHex } from "./protocol.mjs";

const { values: options } = parseArgs({ options: { headless: { type: "boolean" }, chrome: { type: "string" } } });
if (!options.headless) throw new Error("Run with --headless");

// Run real DataChannels and IndexedDB without booting compute workers.
async function setup({ sender, pin, manifest, training }) {
  const { bootControlVm } = await import("/control_vm.mjs");
  const { OtpMesh } = await import("/otp_mesh.mjs");
  const { roomSettings } = await import("/room_config.mjs");
  const { LocalStore } = await import("/local_store.mjs");
  const { ManifestState, pinAuthority, wireMessage } = await import("/protocol.mjs");
  const authority = await pinAuthority("endurance", pin);
  const replica = new Map();
  const cache = new LocalStore({ ...authority, engineVersion: manifest.engine_version });
  const controlVm = await bootControlVm();
  await controlVm.controlCall(["configure_replica", "endurance", pin, manifest.engine_version], { timeoutMs: 15_000 });
  let writes = 0;
  let skippedOffers = 0;
  let offers = 0;
  let turnRequests = 0;
  let iceClock = 0;
  const connections = [];
  const sent = [];
  const now = Date.now.bind(Date);
  const nativeTransaction = IDBDatabase.prototype.transaction;
  IDBDatabase.prototype.transaction = function (stores, mode) {
    if (stores === "tier1" && mode === "readwrite") writes++;
    return nativeTransaction.call(this, stores, mode);
  };

  const claim = (ttl_ms) => wireMessage("claim", {
    manifest_id: manifest.id, chunk_index: 1023, peer_id: "a", ttl_ms,
  });
  let settings = { url: location.origin.replace(/^http/, "ws") + "/rooms/endurance", getIceServers: async () => [] };
  if (sender) {
    const state = await ManifestState.create(manifest, authority);
    await controlVm.controlCall(["apply_message", manifest, Date.now()], { timeoutMs: 15_000 });
    for (let chunk_index = 0; chunk_index < 1023; chunk_index++) {
      const result = wireMessage("result", {
        manifest_id: manifest.id, chunk_index, peer_id: "a", digest: "a".repeat(64),
        summary: { count: 1, wins: 1, losses: 0, truncated: 0, hp: 1, decisions: 1, act_ii: 0, act_iii: 0,
          total_floors: 2, combats: 1, combat_wins: 1, combat_hp: 1, combat_deck_size: 10, card_claims: 0, card_skips: 0 },
      });
      state.acceptResult(result);
      await controlVm.controlCall(["apply_message", result, Date.now()], { timeoutMs: 15_000 });
    }
    await state.acceptTraining(training);
    await controlVm.controlCall(["apply_message", training, Date.now()], { timeoutMs: 15_000 });
    replica.set(manifest.id, state);

    const signaled = WebSocket.prototype.send;
    WebSocket.prototype.send = function (text) {
      const { type, signal } = JSON.parse(text);
      if (type === "signal") {
        if (signal.description?.type === "offer") {
          offers++;
          if (offers === 1) skippedOffers++;
          if (offers === 2) {
            const c = claim(12_000);
            const ts = Date.now() - 3000;
            state.claim(c, ts);
            void controlVm.controlCall(["apply_message", c, ts]);
          }
        }
        if (offers < 2) return;
      }
      return signaled.call(this, text);
    };
    const send = RTCDataChannel.prototype.send;
    RTCDataChannel.prototype.send = function (text) {
      sent.push(JSON.parse(text));
      return send.call(this, text);
    };
    const Connection = RTCPeerConnection;
    window.RTCPeerConnection = class extends Connection {
      constructor(config) {
        super(config);
        connections.push(this);
      }
    };
    const iceNow = performance.now.bind(performance);
    performance.now = () => iceNow() + iceClock;
    window.fetch = async (url) => {
      if (url.href !== "https://turn.example/turn-credentials") throw new Error("Unexpected credential URL");
      turnRequests++;
      return Response.json({
        ttl: 86_400,
        iceServers: [{ urls: "turn:127.0.0.1:9", username: `temporary-${turnRequests}`, credential: "fixture" }],
      });
    };
    settings.getIceServers = roomSettings("wss://turn.example", "endurance", "", { hosted: true }).getIceServers;
  } else {
    Date.now = () => now() + 7_200_000;
  }

  let mesh;
  const join = (peer_id) => {
    mesh = new OtpMesh({
      ...settings, controlVm, hello: { peer_id, runtime: "control_plane", workers: 0, engine_version: manifest.engine_version },
      rates: () => [], onChange() {}, onError(error) { throw error; },
      async apply(message, batch, receivedAt) {
        if (message.type === "manifest") replica.set(message.id, await ManifestState.create(message, authority));
        else {
          const state = replica.get(message.manifest_id);
          if (message.type === "claim") return state.claim(message, receivedAt);
          if (message.type === "training") await state.acceptTraining(message);
          if (message.type === "result") state.acceptResult(message);
        }
        batch?.messages.push(message);
        return true;
      },
      persistSync: (messages) => messages.length ? cache.persist(messages) : undefined,
    });
  };
  join(sender ? "a" : "b");
  window.endurance = {
    refreshTurn: () => { iceClock = 43_200_000; },
    reconnect: () => { mesh.close(); join("a2"); },
    cached: () => cache.load(),
    status: () => ({
      joined: mesh.joined, ready: mesh.ready.size, rejected: mesh.rejected, offers, skippedOffers, turnRequests, writes,
      connections: connections.map((connection) => ({
        state: connection.connectionState, username: connection.getConfiguration().iceServers[0].username,
      })),
      sentTraining: sent.filter(({ type }) => type === "training").length,
      sentClaims: sent.filter(({ type }) => type === "claim"),
      sentResults: sent.filter(({ type }) => type === "result").length,
      leases: replica.get(manifest.id)?.leases(Date.now()) ?? [],
      localNow: Date.now(),
    }),
  };
}

const keys = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
const { publicHex: pin } = await pinAuthority("endurance", toHex(await crypto.subtle.exportKey("raw", keys.publicKey)));
const manifest = await signAdmin("manifest", {
  id: "endurance:1", series_id: "endurance", round: 1, rounds: 1, phase: "train", workload: "campaign_self_play",
  start_seed: 1, chunk_size: 1, chunk_count: 1024, engine_version: "endurance", model_revision: "b".repeat(64),
  simulations: 1, ascension: 0, width: 8, heads: 1, layers: 1, learning_rate: 0.001, eval_runs: 0,
  character: "all", strategic_replay_rounds: 1, tactical_replay_rounds: 3,
}, "endurance", keys.privateKey);
const training = await signAdmin("training", {
  manifest_id: manifest.id, model_revision: "c".repeat(64), initial_loss: 1, epochs: [[1, 1], [1, 1], [1, 1]],
  examples: 1, optimizer_steps: 1, analytics_revision: "d".repeat(64),
  strategic_initial_loss: 0, strategic_epochs: [], strategic_examples: 0, strategic_optimizer_steps: 0,
}, "endurance", keys.privateKey);
const files = await loadAssets(["control_vm.mjs", "otp_mesh.mjs", "room_config.mjs", "protocol.mjs", "local_store.mjs", "blobs.mjs"]);
files.set("/", {
  type: "text/html", raw: Buffer.from("<!doctype html><script>window.swarmStatus = () => ({})</script>"),
});

const { origin, server, relay } = await serve(files, { attach: attachRelay });
try {
  await withChrome(options.chrome, async (devtools, browser) => {
    const evaluate = (tab, expression) => devtools.evaluate(tab.sessionId, expression);
    const status = (tab) => evaluate(tab, "window.endurance.status()");
    const start = async (sender) => {
      const tab = await devtools.open(origin);
      await evaluate(tab, `(${setup})(${JSON.stringify({ sender, pin, manifest, training })})`);
      return tab;
    };
    const receiver = await start(false);
    await waitFor(async () => (await status(receiver)).joined, "receiver joins");
    const sender = await start(true);
    await waitFor(async () => (await status(sender)).skippedOffers === 1, "first offer is lost");
    await evaluate(sender, "window.endurance.refreshTurn()");
    const received = await waitFor(async () => {
      const snapshot = await status(receiver);
      return snapshot.ready && snapshot;
    }, "timeout, reconciliation and batch persistence", 35_000);
    const sent = await status(sender);
    assert.equal(sent.offers, 2);
    assert.equal(sent.connections[0].state, "closed");
    assert.deepEqual(sent.connections.map(({ username }) => username), ["temporary-1", "temporary-2"]);
    assert.equal(sent.turnRequests, 2);
    assert.equal(sent.sentResults, 1023);
    assert.equal(sent.sentTraining, 1);
    assert.equal(received.writes, 1);
    assert.equal(received.rejected, 0);
    assert.equal(received.leases.length, 1);
    assert.ok(received.leases[0].expires_at > received.localNow);
    assert.ok(sent.sentClaims[0].ttl_ms > 0 && sent.sentClaims[0].ttl_ms <= 9000);
    assert.equal(Object.hasOwn(sent.sentClaims[0], "expires_at"), false);
    const cached = await evaluate(receiver, `window.endurance.cached().then((messages) => ({
      results: messages.filter(({ type }) => type === "result").length,
      training: messages.find(({ type }) => type === "training"),
    }))`);
    assert.equal(cached.results, 1023);
    assert.deepEqual(cached.training, training);

    await evaluate(sender, "window.endurance.reconnect()");
    await waitFor(async () => (await status(sender)).ready === 1, "reconnect with trained inventory", 15_000);
    const reconnected = await status(sender);
    assert.equal(reconnected.sentTraining, 1);
    assert.equal(reconnected.sentResults, 1023);
    assert.equal(reconnected.turnRequests, 2);
    assert.equal((await status(receiver)).writes, 1);
    console.log(`Mesh endurance on ${browser.product}: TURN refresh, lost-offer recovery, 1023 results in one transaction, trained inventory and skewed lease passed`);
  });
} finally {
  for (const socket of relay.clients) socket.terminate();
  relay.close();
  server.closeAllConnections();
  server.close();
}
