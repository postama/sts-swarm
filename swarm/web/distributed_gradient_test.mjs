import assert from "node:assert/strict";
import { parseArgs } from "node:util";
import { attachRelay } from "../signaling/local.mjs";
import { waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";

const { values: options } = parseArgs({
  options: { headless: { type: "boolean" }, "skip-build": { type: "boolean" }, chrome: { type: "string" } },
});
if (!options.headless) throw new Error("Run with --headless");

const assets = await loadSwarmAssets(options["skip-build"]);
const { engine_version: engine } = JSON.parse(assets.get("/engine-version.json").raw);
const trainer = assets.get(`/engine/${engine}/train_worker.mjs`);
trainer.raw = Buffer.concat([
  Buffer.from('Object.defineProperty(self.navigator, "gpu", { value: undefined });\n'),
  trainer.raw,
]);
const { origin, relay, server } = await serve(assets, { attach: attachRelay });

function instrumentGradients() {
  const responsePorts = new WeakSet();
  const NativeWorker = window.Worker;
  const post = MessagePort.prototype.postMessage;
  window.gradientTransfers = 0;
  MessagePort.prototype.postMessage = function (value, ...args) {
    if (responsePorts.has(this) && value instanceof ArrayBuffer) window.gradientTransfers++;
    return post.call(this, value, ...args);
  };
  window.Worker = class extends NativeWorker {
    constructor(url, options) {
      super(url, options);
      if (!String(url).endsWith("/train_worker.mjs")) return;
      this.addEventListener("message", ({ data }) => {
        if (data.gradientPort) responsePorts.add(data.gradientPort);
      });
    }
  };
}

try {
  await withChrome(options.chrome, async (devtools) => {
    const admin = await devtools.open(`${origin}/?room=gradient-integration`, undefined, {
      init: `(${instrumentGradients.toString()})()`,
    });
    const evaluate = (expression) => devtools.evaluate(admin.sessionId, expression);
    await waitFor(() => evaluate("swarmStatus().joined && swarmStatus().canSign"), "signing peer");
    await evaluate('document.querySelector("#show-swarm").click()');
    await evaluate('document.querySelector("#invite").click()');
    const invite = await waitFor(() => evaluate('document.querySelector("#invite-url")?.value'), "compute invite");
    const workerUrl = new URL(invite);
    workerUrl.searchParams.set("workers", "1");
    const { browserContextId } = await devtools.call("Target.createBrowserContext");
    await devtools.open(workerUrl.href, undefined, { browserContextId });
    await waitFor(() => evaluate("swarmStatus().activeWorkers === 1"), "remote compute slot");

    await evaluate('document.querySelector("#show-experiments").click()');
    await evaluate('document.querySelector("#new-experiment").click()');
    await evaluate(`(() => {
      for (const [id, value] of [["rounds", 1], ["runs", 1], ["simulations", 1], ["eval-runs", 0], ["seed", 100]]) {
        document.getElementById(id).value = value;
      }
      document.getElementById("experiment").requestSubmit();
    })()`);
    const trained = await waitFor(async () => {
      const run = await evaluate("swarmStatus().experiments[0]");
      if (run?.trainingError) throw new Error(run.trainingError);
      return run?.training;
    }, "signed report after remote Tactical gradients", 60_000);

    assert(trained.optimizer_steps > 0);
    assert(await evaluate("window.gradientTransfers > 0"), "numerical gradient returned to the learner");
    assert.equal(await evaluate("swarmStatus().experiments.filter(({ training }) => training).length"), 1);
    console.log("A second browser leased Tactical gradient work and returned a gradient to the learner.");
  });
} finally {
  for (const socket of relay.clients) socket.terminate();
  relay.close();
  server.closeAllConnections();
  await new Promise((resolve) => server.close(resolve));
}
