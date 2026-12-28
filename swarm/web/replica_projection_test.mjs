import { otpControlVm } from "./otp_bridge.mjs";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { parseArgs } from "node:util";
import { attachRelay } from "../signaling/local.mjs";
import { waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";
import { signAdmin } from "./protocol.mjs";
import { buildSignedFixture } from "./signed_fixture.mjs";

const { values: options } = parseArgs({
  options: { headless: { type: "boolean" }, "skip-build": { type: "boolean" }, chrome: { type: "string" } },
});
if (!options.headless) throw new Error("Run with --headless");

const assets = await loadSwarmAssets(options["skip-build"]);
assets.set("/fixture.html", {
  type: "text/html", raw: Buffer.from("<!doctype html><script>window.swarmStatus = () => ({})</script>"),
});
assets.set("/test-local-store.mjs", {
  type: "text/javascript", raw: await readFile(new URL("./local_store.mjs", import.meta.url)),
});

const room = "replica-projection";
const { engine_version: engineVersion } = JSON.parse(assets.get("/engine-version.json").raw);
const { keys, pin, train5: manifest, train5Results: results, training5: report } =
  await buildSignedFixture(room, engineVersion, { includeTrainResults: true });
const id = manifest.id;
const reissue = (revision, chunk_index) => signAdmin(otpControlVm, "lifecycle", {
  manifest_id: id, status: "active", revision, reissue_chunks: [chunk_index],
}, room, keys.privateKey);
const claim = (chunk_index) => otpControlVm.controlCall(["wire_message", "claim", {
  manifest_id: id, chunk_index, peer_id: "fixture", ttl_ms: 15_000,
}]).then(({ message }) => message);
const first = await reissue(1, 0);
const second = await reissue(2, 1);
const recomputed = { ...results[0], peer_id: "fixture", reissue_revision: 1 };
const { origin, relay, server } = await serve(assets, { attach: attachRelay });

try {
  await withChrome(options.chrome, async (devtools) => {
    const { browserContextId } = await devtools.call("Target.createBrowserContext");
    async function publisher(records) {
      const tab = await devtools.open(`${origin}/fixture.html`, undefined, { browserContextId });
      await devtools.evaluate(tab.sessionId, `(async () => {
        const { bootControlVm } = await import("/control_vm.mjs");
        const vm = window.fixtureVm = await bootControlVm();
        await vm.controlCall(["configure_replica", ${JSON.stringify(room)}, ${JSON.stringify(pin)}, ${JSON.stringify(engineVersion)}]);
        for (const message of ${JSON.stringify(records)}) {
          const reply = await vm.controlCall(["apply_message", message, Date.now()]);
          if (reply.outcome !== "applied") throw new Error(JSON.stringify(reply));
        }
        await vm.controlCall(["mesh_open", {
          peer_id: "fixture", mesh_id: "fixture", url: ${JSON.stringify(origin.replace(/^http/, "ws") + "/rooms/" + room)},
          hello: { peer_id: "fixture", runtime: "control_plane", engine_version: ${JSON.stringify(engineVersion)}, workers: 0 },
        }]);
      })()`);
      return tab;
    }
    let sender = await publisher([manifest, first]);
    const receiver = await devtools.open(`${origin}/?room=${room}&admin=${pin}`, undefined, {
      init: `(() => {
        const transaction = IDBDatabase.prototype.transaction;
        IDBDatabase.prototype.transaction = function (stores, mode, ...rest) {
          if (stores === "tier1" && mode === "readwrite" && !sessionStorage.failedTier1Write) {
            sessionStorage.failedTier1Write = "true";
            throw new Error("Injected tier1 write failure");
          }
          return transaction.call(this, stores, mode, ...rest);
        };
      })()`,
    });
    const read = (expression) => devtools.evaluate(receiver.sessionId, expression);
    const snapshot = () => read("window.swarmStatus?.()");
    const cached = () => read(`(async () => {
      const { LocalStore } = await import("/test-local-store.mjs");
      return new LocalStore(${JSON.stringify({ room, publicHex: pin, engineVersion })}).load();
    })()`);
    const broadcast = (...messages) => devtools.evaluate(sender.sessionId, `(async () => {
      for (const message of ${JSON.stringify(messages)}) {
        await fixtureVm.controlCast(["mesh_broadcast", message]);
      }
      await fixtureVm.controlCall(["mesh_flush"]);
    })()`);

    const synced = await waitFor(async () => {
      const state = await snapshot();
      return state?.sync?.receivedBatches && !state.applyingSync && state.manifest ? state : null;
    }, "initial catch-up");
    assert.deepEqual(synced.lifecycle.reissue_chunks, [0]);
    assert.match(synced.localStorageStatus, /Injected tier1 write failure/);
    assert.deepEqual(await cached(), []);
    await broadcast(...results);
    const recovered = await waitFor(async () => {
      const messages = await cached();
      return messages.length === 4 ? messages : null;
    }, "live results recover the manifest and signed lifecycle after a cache write failure");
    assert.deepEqual(recovered.find(({ type }) => type === "lifecycle"), first);

    await devtools.close(sender);
    await devtools.call("Page.reload", {}, receiver.sessionId);
    const restored = await waitFor(async () => {
      const state = await snapshot();
      return state?.locallyRecoveredChunks?.length === 2 ? state : null;
    }, "offline IndexedDB restore");
    assert.deepEqual(restored.lifecycle.reissue_chunks, [0]);
    assert.deepEqual(restored.results, results);
    assert.equal(restored.duplicates, 0);

    sender = await publisher([]);
    await waitFor(async () => {
      const inventory = await devtools.evaluate(sender.sessionId, 'fixtureVm.controlCall(["inventory"])');
      return inventory.manifests[id]?.revision === 1;
    }, "restored OTP replica supplies catch-up");
    await waitFor(async () => (await snapshot())?.connected === 1, "reconnected peer");

    await broadcast(manifest, first, results[0], await claim(0));
    const reclaimed = await waitFor(async () => {
      const state = await snapshot();
      return state?.duplicates === 1 && state.leases.length === 1 ? state : null;
    }, "duplicates counted once and reissued chunk claimed");
    assert.equal(reclaimed.leases[0].chunk_index, 0);
    assert.deepEqual(reclaimed.lifecycle.reissue_chunks, [0]);
    assert.equal((await cached()).length, 4);

    await broadcast(recomputed, recomputed);
    const cleared = await waitFor(async () => {
      const state = await snapshot();
      return state?.duplicates === 2 ? state : null;
    }, "one accepted recomputation and one duplicate");
    assert.deepEqual(cleared.lifecycle.reissue_chunks, []);
    assert.deepEqual(cleared.leases, []);
    assert.deepEqual(cleared.results, [recomputed, results[1]]);

    await broadcast(second, await claim(1), report, report);
    const trained = await waitFor(async () => {
      const state = await snapshot();
      return state?.experiments[0]?.training ? state : null;
    }, "training clears pending reissues and leases");
    assert.deepEqual(trained.lifecycle.reissue_chunks, []);
    assert.deepEqual(trained.leases, []);
    assert.equal(trained.learnedModels.length, 1);
    await waitFor(async () => (await cached()).some((message) => message.type === "training"), "training persisted");

    await devtools.close(sender);
    await devtools.call("Page.reload", {}, receiver.sessionId);
    const final = await waitFor(async () => {
      const state = await snapshot();
      return state?.experiments[0]?.training && state.locallyRecoveredChunks.length === 2 ? state : null;
    }, "trained state restores from IndexedDB");
    assert.deepEqual(final.results, [recomputed, results[1]]);
    assert.deepEqual(final.lifecycle.reissue_chunks, []);
    assert.deepEqual(final.experiments[0].training, report);
    assert.equal((await cached()).length, 5);
  });
  console.log("Replica projection passed catch-up, duplicates, reissue, and IndexedDB reload in Chrome.");
} finally {
  for (const socket of relay.clients) socket.terminate();
  relay.close();
  server.closeAllConnections();
  server.close();
}
