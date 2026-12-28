import { otpControlVm, otpRoundId } from "./otp_bridge.mjs";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { parseArgs } from "node:util";
import { attachRelay } from "../signaling/local.mjs";
import { sha256 } from "./blobs.mjs";
import { waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";
import { signAdmin } from "./protocol.mjs";
import { buildSignedFixture } from "./signed_fixture.mjs";

const { values: options } = parseArgs({
  options: { headless: { type: "boolean" }, "skip-build": { type: "boolean" }, chrome: { type: "string" } },
});
if (!options.headless) throw new Error("Run with --headless");

const assets = await loadSwarmAssets(options["skip-build"]);
const room = "learner-recovery";
const { engine_version: engineVersion } = JSON.parse(assets.get("/engine-version.json").raw);
const { keys, pin, backup, train5, train5Results, training5 } =
  await buildSignedFixture(room, engineVersion, { includeTrainResults: true });
const id = await otpRoundId(train5.series_id, 1);
const bytes = [1, 2, 3];
const digest = await sha256(Uint8Array.from(bytes));
const manifest = await signAdmin(otpControlVm, "manifest", {
  ...train5, id, round: 1, rounds: 1, eval_runs: 0, eval_start_seed: 0, chunk_count: 1, model_revision: digest,
}, room, keys.privateKey);
const chunk = { ...train5Results[0], manifest_id: id, digest };
const report = Object.fromEntries(Object.entries(training5).filter(([key]) => ![
  "type", "protocol_version", "room", "signature", "completed_at", "manifest_id", "model_revision", "analytics_revision",
].includes(key)));
const trainer = `/engine/${engineVersion}/train_worker.mjs`;
assets.set("/fixture.html", {
  type: "text/html", raw: Buffer.from("<!doctype html><script>window.swarmStatus = () => ({})</script>"),
});
assets.set("/test-local-store.mjs", {
  type: "text/javascript", raw: await readFile(new URL("./local_store.mjs", import.meta.url)),
});
assets.set(trainer, {
  type: "text/javascript",
  raw: Buffer.from(`
    self.onmessage = ({ data }) => {
      if (data.testMode === "hold") return;
      if (data.testMode === "crash") throw new Error("Fixture learner worker crashed");
      const response = {
        ...${JSON.stringify(report)},
        bytes: Uint8Array.of(4, 5, 6).buffer,
        analyticsBytes: Uint8Array.of(7, 8, 9).buffer,
        __pinned: { trainerUrl: ${JSON.stringify(trainer)}, engineVersion: ${JSON.stringify(engineVersion)} },
      };
      self.postMessage(response);
      self.postMessage(response);
    };
  `),
});

const { origin, relay, server } = await serve(assets, { attach: attachRelay });
const store = `new LocalStore(${JSON.stringify({ room, publicHex: pin, engineVersion })})`;
try {
  await withChrome(options.chrome, async (devtools) => {
    const tab = await devtools.open(`${origin}/fixture.html`, undefined, {
      init: `(() => {
        const NativeWorker = window.Worker;
        window.learnerStarts = 0;
        window.Worker = class extends NativeWorker {
          constructor(url, options) {
            super(url, options);
            if (url !== ${JSON.stringify(trainer)}) return;
            window.learnerStarts++;
            const post = this.postMessage.bind(this);
            this.postMessage = (data, transfer) => post({ ...data, testMode: sessionStorage.learnerMode }, transfer);
          }
        };
        const transaction = IDBDatabase.prototype.transaction;
        IDBDatabase.prototype.transaction = function (stores, mode, ...rest) {
          if (stores === "tier1" && mode === "readwrite" && sessionStorage.learnerMode === "interrupt") {
            throw new Error("Interrupted after the training outbox write");
          }
          return transaction.call(this, stores, mode, ...rest);
        };
      })()`,
    });
    const evaluate = (expression) => devtools.evaluate(tab.sessionId, expression);
    const cached = (expression) => evaluate(`(async () => {
      const { LocalStore } = await import("/test-local-store.mjs");
      const store = ${store};
      return await (${expression});
    })()`);
    const trainingRecord = async () => (await cached("store.load()")).find(({ type }) => type === "training");
    const outbox = () => cached(`store.getOutboxRecord(${JSON.stringify("training:" + id)})`);
    await evaluate(`(async () => {
      const { LocalStore } = await import("/test-local-store.mjs");
      const store = ${store};
      await store.putBlob(Uint8Array.from(${JSON.stringify(bytes)}));
      await store.persist(${JSON.stringify([manifest, chunk])});
      localStorage.setItem(${JSON.stringify(`spire-admin:${origin.replace(/^http/, "ws")}/${room}`)},
        ${JSON.stringify(JSON.stringify(backup))});
      sessionStorage.learnerMode = "hold";
    })()`);
    await devtools.call("Page.navigate", { url: `${origin}/?room=${room}&admin=${pin}` }, tab.sessionId);
    await waitFor(() => evaluate("window.learnerStarts === 1 && swarmStatus().trainingActive"), "in-flight learner");
    assert.equal(await outbox(), null);

    await evaluate('sessionStorage.learnerMode = "crash"');
    await devtools.call("Page.reload", {}, tab.sessionId);
    await waitFor(() => evaluate(
      'window.swarmStatus?.()?.experiments?.[0]?.trainingError?.includes("Fixture learner worker crashed")',
    ), "worker crash projected from OTP");
    assert.equal(await evaluate("window.learnerStarts"), 1);
    await evaluate('sessionStorage.learnerMode = "interrupt"');
    const signed = await waitFor(outbox, "signed training result in the outbox after retry");
    await waitFor(() => evaluate(
      'swarmStatus()?.experiments?.[0]?.trainingError?.includes("Interrupted after the training outbox write")',
    ), "publication interrupted after durable outbox write");
    assert.equal(await evaluate("window.learnerStarts"), 2);
    assert.equal(await trainingRecord(), undefined);

    await evaluate('sessionStorage.learnerMode = "hold"');
    await devtools.call("Page.reload", {}, tab.sessionId);
    const recovered = await waitFor(trainingRecord, "exact signed training report recovered");
    assert.deepEqual(recovered, signed.message);
    assert.deepEqual(await outbox(), signed);
    assert.equal(await evaluate("window.learnerStarts"), 0);
    assert.equal((await cached("store.load()")).filter(({ type }) => type === "training").length, 1);
    console.log("Learner resumes after reload and worker crash, then recovers the single signed report.");
  });
} finally {
  for (const socket of relay.clients) socket.terminate();
  relay.close();
  server.closeAllConnections();
  await new Promise((resolve) => server.close(resolve));
}

