import assert from "node:assert/strict";
import { parseArgs } from "node:util";
import { lockedMessage, roomAdmission } from "../signaling/invite.mjs";
import { attachRelay } from "../signaling/local.mjs";
import { roomName } from "../signaling/room.mjs";
import { evalId, pinAuthority, verifyAdmin } from "./protocol.mjs";
import { inspectorPlayback, mobileInspectorLayout, reports, selectExperiment, waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";

const { values: options } = parseArgs({ options: {
  headless: { type: "boolean" }, "skip-build": { type: "boolean" }, chrome: { type: "string" },
} });
if (!options.headless) throw new Error("Run with --headless");

const room = "browser-learn";
const runsPerRound = 6;
const keys = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
const publicKey = Buffer.from(await crypto.subtle.exportKey("raw", keys.publicKey)).toString("hex");
const privateKey = Buffer.from(await crypto.subtle.exportKey("pkcs8", keys.privateKey)).toString("hex");

function splitPhases({ experiments, ...status }) {
  return {
    ...status,
    experiments: experiments.filter(({ manifest }) => manifest.phase === "train"),
    evaluations: experiments.filter(({ manifest }) => manifest.phase === "eval"),
  };
}

function instrument(injectFailure = false) {
  window.learningEvidence = { sent: {}, trainingWorkers: 0, epochs: [], texts: [], statuses: [] };
  Object.defineProperty(navigator, "clipboard", {
    value: { writeText: async (text) => {
      if (!window.captureClipboard) throw new Error("Clipboard unavailable in harness");
      window.copiedText = text;
    } },
  });
  const evidence = window.learningEvidence;
  evidence.popcorn = { started: 0, terminated: 0 };
  new MutationObserver(() => {
    const status = document.querySelector("#training-status")?.textContent;
    if (status && !evidence.statuses.includes(status)) evidence.statuses.push(status);
  }).observe(document, { subtree: true, childList: true, characterData: true });
  let experienceWorkers = 0;
  const attempts = evidence.experienceAttempts = [];
  window.Worker = class extends Worker {
    constructor(url, options) {
      super(url, options);
      this.popcorn = String(url).endsWith("/out/worker.mjs");
      if (this.popcorn) evidence.popcorn.started++;
      if (String(url).endsWith("/tactical_experience_worker.mjs")) this.experienceId = ++experienceWorkers;
      if (String(url).endsWith("/train_worker.mjs")) {
        evidence.trainingWorkers++;
        this.addEventListener("message", ({ data }) => {
          if (data.epoch) evidence.epochs.push([data.epoch, data.loss]);
        });
      }
    }

    terminate() {
      if (this.popcorn) evidence.popcorn.terminated++;
      return super.terminate();
    }

    postMessage(data, ...options) {
      if (this.experienceId) {
        attempts.push({ id: data.manifest.id, index: data.index, worker: this.experienceId });
        if (injectFailure && attempts.length === 1) {
          queueMicrotask(() => this.dispatchEvent(new MessageEvent("message", { data: { error: "Injected WASM failure" } })));
          return;
        }
      }
      return super.postMessage(data, ...options);
    }
  };
  const send = RTCDataChannel.prototype.send;
  RTCDataChannel.prototype.send = function (text) {
    const { type, digest } = JSON.parse(text);
    if (digest) {
      const hashes = evidence.sent[type] ??= {};
      hashes[digest] = (hashes[digest] ?? 0) + 1;
    }
    return send.call(this, text);
  };
  const fill = CanvasRenderingContext2D.prototype.fillText;
  CanvasRenderingContext2D.prototype.fillText = function (text, ...args) {
    if (this.canvas.getAttribute("aria-label") === "Progress Across Runs" && !evidence.texts.includes(text)) {
      evidence.texts.push(text);
    }
    return fill.call(this, text, ...args);
  };
  const clear = CanvasRenderingContext2D.prototype.clearRect;
  const arc = CanvasRenderingContext2D.prototype.arc;
  const progress = (canvas) => canvas.getAttribute("aria-label") === "Progress Across Runs";
  window.progressPoints = [];
  CanvasRenderingContext2D.prototype.clearRect = function (...args) {
    if (progress(this.canvas)) window.progressPoints = [];
    return clear.call(this, ...args);
  };
  CanvasRenderingContext2D.prototype.arc = function (x, y, radius, ...args) {
    if (progress(this.canvas) && radius === 3) window.progressPoints.push([x, y, this.strokeStyle]);
    return arc.call(this, x, y, radius, ...args);
  };
}

async function verifyCachedModel(devtools, tab, manifest, digest, pending = false) {
  const result = await devtools.evaluate(tab.sessionId, `(async () => {
    const { sha256 } = await import("/blobs.mjs");
    const { tacticalSchemaFor } = await import("/tactical_schema.mjs");
    const { decodeBrowserModel } = await import("/browser_model.mjs");
    const request = indexedDB.open("spire-swarm");
    const db = await new Promise((resolve, reject) => {
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(request.error);
    });
    try {
      const { publicKey } = await window.swarmStatus();
      const store = db.transaction("experience").objectStore("experience");
      const lookup = store.get([${JSON.stringify(manifest.room)}, publicKey,
        ${JSON.stringify(manifest.engine_version)}, ${JSON.stringify(digest)}]);
      const bytes = await new Promise((resolve, reject) => {
        lookup.onsuccess = () => resolve(lookup.result?.bytes);
        lookup.onerror = () => reject(lookup.error);
      });
      if (!bytes) {
        if (${pending}) return null;
        throw new Error("Expected the model in this peer's isolated IndexedDB");
      }
      const { optimizer } = decodeBrowserModel(bytes, tacticalSchemaFor(${JSON.stringify(manifest)}));
      return {
        hash: await sha256(bytes), bytes: bytes.byteLength, step: optimizer.step,
        nonzeroMoments: optimizer.second.filter((value) => value > 0).length,
      };
    } finally {
      db.close();
    }
  })().catch(error => ({ error: error.stack || String(error) }))`);
  assert(!result?.error, result?.error);
  return result;
}

async function learn(devtools, browser, origin) {
  const storageKey = `spire-admin:${origin.replace(/^http/, "ws")}/${room}`;
  const init = `localStorage.setItem(${JSON.stringify(storageKey)}, ${JSON.stringify(JSON.stringify({ room, publicKey, privateKey }))});
    (${instrument.toString()})();`;
  const { browserContextId } = await devtools.call("Target.createBrowserContext");
  const admin = await devtools.open(`${origin}/?room=${room}&workers=2`, undefined, { init });
  const evaluate = (tab, expression) => devtools.evaluate(tab.sessionId, expression);
  try {
    const denied = await devtools.open(`${origin}/?room=${room}&admin=${publicKey}&mode=worker`, undefined, {
      browserContextId,
      init: `window.upgrades = 0; window.WebSocket = class extends WebSocket {
        constructor(url) { super(url); window.upgrades++; }
      };`,
    });
    await waitFor(() => evaluate(denied, `document.querySelector("#status")?.textContent === ${JSON.stringify(lockedMessage)}`),
      "uninvited Chrome client displays the private swarm message");
    assert.equal(await evaluate(denied, `fetch("/rooms/${room}").then(({ status }) => status)`), 403);
    await new Promise((resolve) => setTimeout(resolve, 1200));
    assert.equal(await evaluate(denied, "window.upgrades"), 1);
    await devtools.close(denied);

    const workerInvite = await waitFor(async () => {
      const [status] = await reports(devtools, [admin]);
      if (!status.joined || !status.canSign) return false;
      await evaluate(admin, 'document.querySelector("#invite").click()');
      return evaluate(admin, 'document.querySelector("#invite-url")?.value');
    }, "admin opens a peer-only invite");
    const peerUrl = new URL(workerInvite);
    assert.ok(peerUrl.searchParams.get("invite"));
    peerUrl.searchParams.set("workers", "2");
    const signedPeer = await devtools.open(peerUrl.href, undefined, { browserContextId });
    await waitFor(async () => (await reports(devtools, [signedPeer]))[0].joined, "signed contributor joins the private relay");
    await devtools.close(signedPeer);
    peerUrl.searchParams.delete("invite");
    const peer = await devtools.open(peerUrl.href, undefined, { browserContextId, init: `(${instrument})(true)` });
    const tabs = [admin, peer];
    await waitFor(async () => (await reports(devtools, [peer]))[0].workers === 2, "saved invite reconnects and starts two slots");
    assert.equal(await evaluate(peer, `!!document.querySelector("#contributor-view canvas") &&
      !document.querySelector("#show-experiments, #show-trends, #show-workers, #show-settings")`), true);
    const resize = (count) => waitFor(() => evaluate(peer, `(() => {
      const picker = document.querySelector("#worker-count:enabled");
      if (!picker) return false;
      picker.value = "${count}";
      picker.dispatchEvent(new Event("change", { bubbles: true }));
      return true;
    })()`), "the contributor slot selector is enabled");
    await resize(1);
    await waitFor(() => evaluate(peer, `document.querySelector("#worker-count:enabled")?.value === "1" &&
      document.querySelector("#stop-contributing:enabled") &&
      swarmStatus().then(({ workers }) => workers === 1)`), "contributor resizes to one slot", 15_000);
    await evaluate(peer, 'document.querySelector("#stop-contributing").click()');
    await waitFor(() => evaluate(peer, '!!document.querySelector("#start-contributing:enabled")'), "contributor pauses compute");
    await resize(2);
    await evaluate(peer, 'document.querySelector("#start-contributing").click()');
    await evaluate(admin, 'document.querySelector("#show-contribute").click()');
    await evaluate(admin, 'document.querySelector("#start-contributing").click()');
    await waitFor(async () => {
      const statuses = await reports(devtools, tabs);
      return statuses.every(({ activeWorkers, connected }) =>
        activeWorkers === 4 && connected === 1);
    }, "both Chrome peers are ready to contribute");

    await evaluate(admin, 'document.querySelector("#show-experiments").click()');
    await evaluate(admin, 'document.querySelector("#new-experiment").click()');
    assert.deepEqual(await evaluate(admin, '["rounds", "runs", "simulations", "starting"].map(id => document.getElementById(id).value)'),
      ["3", "32", "4", "fresh"]);
    assert.deepEqual(await evaluate(admin, '[...document.querySelector("#starting").options].map(option => option.value)'),
      ["fresh"]);
    await evaluate(admin, `(() => {
      const field = (id) => document.getElementById(id);
      field("rounds").value = 2;
      field("runs").value = ${runsPerRound};
      field("width").value = 12;
      field("layers").value = 2;
      field("heads").value = 3;
      field("experiment-label").value = "Compact";
      field("experiment").requestSubmit();
    })()`);

    const started = performance.now();
    const snapshots = await waitFor(async () => {
      const statuses = await reports(devtools, tabs);
      for (const status of statuses) {
        for (const run of status.experiments) if (run.trainingError) throw new Error(run.trainingError);
      }
      return statuses.every(({ experiments }) => experiments.length === 4 &&
        experiments.every(({ manifest, results, training }) => manifest.phase === "eval"
          ? results.length === manifest.eval_runs && !training
          : results.length === runsPerRound && training)) && statuses;
    }, "two P2P rounds and both browser Adam training cycles", 240_000);

    for (const [tab, boots] of [[admin, 1], [peer, 3]]) {
      assert.deepEqual(await evaluate(tab, "learningEvidence.popcorn"), { started: boots, terminated: boots },
        "each start or resize releases its temporary main-thread Popcorn VM after the engine check");
    }

    const [first, ...subsequent] = await evaluate(peer, "learningEvidence.experienceAttempts");
    assert(subsequent.some(({ id, index, worker }) => id === first.id && index === first.index && worker !== first.worker),
      "The failed chunk retried in a replacement worker");
    assert(snapshots[1].workers > 0 && snapshots[1].replacementBoots >= 1);

    const [a, b] = snapshots.map(splitPhases);
    assert.equal(a.rejected, 0);
    assert.equal(b.rejected, 0);
    const authority = await pinAuthority(room, a.publicKey);
    // A duplicate can arrive first from different peers. The chunk digest and
    // summary must converge even when the local attribution differs.
    const sorted = (results) => results.map(({ peer_id: _, ...result }) => result)
      .sort((left, right) => left.chunk_index - right.chunk_index);
    assert.equal(a.experiments[1].manifest.model_revision, a.experiments[0].training.model_revision);
    assert.notEqual(a.experiments[0].manifest.model_revision, a.experiments[0].training.model_revision);
    assert.notEqual(a.experiments[1].manifest.model_revision, a.experiments[1].training.model_revision);
    assert(a.experiments[1].training.optimizer_steps > a.experiments[0].training.optimizer_steps);
    assert(a.experiments[1].training.examples > a.experiments[0].training.examples);

    assert.equal(a.evaluations.length, 2);
    for (const { manifest, results, modelReady } of a.evaluations) {
      assert.equal(modelReady, false, "completed evaluation releases its input model");
      const train = a.experiments.find((run) => run.manifest.round === manifest.round);
      const peer = b.evaluations.find((run) => run.manifest.id === manifest.id);
      assert.equal(manifest.id, evalId(train.manifest.series_id, train.manifest.round));
      assert.equal(manifest.model_revision, train.training.model_revision);
      assert.equal(manifest.start_seed, 1_000_000);
      assert.equal(manifest.eval_runs, 16);
      assert(manifest.created_at >= train.training.completed_at);
      assert(train.training.completed_at >= train.manifest.created_at);
      assert.deepEqual(manifest, peer.manifest);
      assert.deepEqual(sorted(results), sorted(peer.results));
      await verifyAdmin(manifest, authority);
    }

    for (const [i, run] of a.experiments.entries()) {
      const { manifest, results, training } = run;
      assert.deepEqual(manifest, b.experiments[i].manifest);
      assert.deepEqual(sorted(results), sorted(b.experiments[i].results));
      assert.deepEqual(training, b.experiments[i].training);
      assert.equal(manifest.round, i + 1);
      assert.equal(manifest.start_seed, 101 + i * runsPerRound);
      assert.equal(manifest.simulations, 4);
      assert.deepEqual([manifest.width, manifest.layers, manifest.heads, manifest.label], [12, 2, 3, "Compact"]);
      await verifyAdmin(manifest, authority);
      await verifyAdmin(training, authority);
      assert(training.epochs.at(-1)[0] < training.initial_loss);
    }

    const second = a.experiments[1].manifest;
    const [roundOneModel, fromPeer] = await Promise.all(tabs.map((tab) =>
      verifyCachedModel(devtools, tab, second, second.model_revision)));
    assert.deepEqual(roundOneModel, fromPeer);
    assert.equal(fromPeer.hash, second.model_revision);
    assert.equal(fromPeer.step, a.experiments[0].training.optimizer_steps);
    assert(fromPeer.nonzeroMoments > 0);
    const finalModel = await verifyCachedModel(devtools, admin, second, a.experiments[1].training.model_revision);
    assert.equal(finalModel.step, a.experiments[1].training.optimizer_steps);
    assert.equal(finalModel.hash, a.experiments[1].training.model_revision);
    const peerFinalModel = await waitFor(() => verifyCachedModel(devtools, peer, second, finalModel.hash, true),
      "the peer keeps the final learned revision after the series");
    assert.deepEqual(peerFinalModel, finalModel);

    assert.match(await evaluate(peer, 'document.querySelector("#contribution-totals").textContent'), /^[1-9]\d* \/ [1-9]\d*$/);
    for (const tab of [admin]) {
      assert.equal(await evaluate(tab, 'document.querySelector("#chart-source").value'), "eval");
      await evaluate(tab, `(() => {
        const select = document.querySelector("#chart-source");
        select.value = "training";
        select.dispatchEvent(new Event("change", { bubbles: true }));
      })()`);
      await evaluate(tab, `(() => {
        const select = document.querySelector("#chart-metric");
        select.value = "loss";
        select.dispatchEvent(new Event("change", { bubbles: true }));
      })()`);
      await waitFor(() => evaluate(tab, `learningEvidence.texts.includes("Training loss") && progressPoints.length === 2`), "both rounds on Progress Across Runs");
      assert.match(await evaluate(tab, 'document.querySelector("[data-experiment-series] .series-summary").textContent'),
        /Eval R2.*Training loss/s);
      await evaluate(tab, 'document.querySelector("[data-experiment-series] [aria-expanded=false]").click()');
      assert.deepEqual(await evaluate(tab, `[...document.querySelectorAll("[data-experiment-series] [data-experiment]")]
        .map(button => button.firstElementChild.textContent.trim())`), ["Round 1 Train", "Round 1 Eval", "Round 2 Train", "Round 2 Eval"]);
    }

    const [adminEvidence, peerEvidence] = await Promise.all(tabs.map((tab) => evaluate(tab, "learningEvidence")));
    assert.equal(adminEvidence.trainingWorkers, 2);
    assert.equal(peerEvidence.trainingWorkers, 0);
    assert.deepEqual(adminEvidence.epochs.map(([epoch]) => epoch), [1, 2, 3, 1, 2, 3]);
    for (const round of [1, 2]) {
      assert(adminEvidence.statuses.some((status) => status.startsWith(`Training Round ${round} → epoch 1/3 (loss `)));
    }
    assert(adminEvidence.sent.blob_part[second.model_revision] >= 2);
    const transferred = a.experiments.map(({ results }) =>
      results.filter(({ digest }) => peerEvidence.sent.blob_part[digest] >= 1).length);
    assert(transferred.some((chunks) => chunks > 0));
    assert.equal(new Set(a.experiments.flatMap(({ results }) => results.map(({ peer_id }) => peer_id))).size, 2);

    const chunk = a.experiments[1].results.find(({ chunk_index }) => chunk_index === 0);
    peerUrl.searchParams.delete("mode");
    const inspector = chunk.peer_id === a.peerId ? await devtools.open(peerUrl.href, undefined, { browserContextId }) : admin;
    const seed = second.start_seed + chunk.chunk_index;
    await waitFor(() => evaluate(inspector, selectExperiment(second.id)), "inspector can open the completed round");
    const playback = await inspectorPlayback(evaluate, inspector, `[aria-label="Inspect seed ${seed}"]`, second.model_revision);
    assert.equal(playback.verification, "Replayed from recorded actions");
    assert.deepEqual(playback.calls, ["playback"]);
    assert.equal(playback.modelReads, 0);
    assert(playback.elapsed < 2_000, `Tactical playback took ${playback.elapsed.toFixed(0)} ms`);
    const combatText = () => evaluate(inspector, 'document.querySelector(".combat-turn") && document.querySelector(".combat-trace").textContent');
    const battle = await waitFor(combatText, "Tactical playback turns");
    assert.match(battle, /[1-9][0-9]* turns?/);
    async function verifyTactical() {
      await evaluate(inspector, 'document.querySelector("#inspector-verify-model").click()');
      await waitFor(() => evaluate(inspector, `(() => {
        const error = document.querySelector("#run-inspector [role=alert]")?.textContent;
        if (error) throw new Error(error);
        return document.querySelector("#inspector-verification")?.textContent === "Verified against Tactical experience";
      })()`), "peer verifies a Round 2 seed using the learned model", 60_000);
      assert.equal(await waitFor(combatText, "model-verified Tactical turns"), battle);
    }
    await verifyTactical();

    await evaluate(inspector, 'document.querySelector("#run-inspector button").click()');
    await devtools.setMobileViewport(inspector, true);
    const mobilePlayback = await inspectorPlayback(evaluate, inspector, `[aria-label="Inspect seed ${seed}"]`, second.model_revision);
    assert.equal(mobilePlayback.verification, "Replayed from recorded actions");
    assert.deepEqual(mobilePlayback.calls, ["playback"]);
    assert.equal(mobilePlayback.modelReads, 0);
    assert.deepEqual(await mobileInspectorLayout(evaluate, inspector), {
      viewport: [390, 844], bounds: [0, 0, 390, 844], overflow: false, deckVisible: true,
    });
    await evaluate(inspector, 'document.querySelector("#inspector-step-forward").click()');
    assert.equal(await evaluate(inspector, 'document.querySelector("#inspector-step-back").disabled'), false);
    await verifyTactical();
    await evaluate(inspector, 'document.querySelector("#run-inspector button").click()');
    await devtools.setMobileViewport(inspector, false);
    if (inspector !== admin) await devtools.close(inspector);

    const learningWall = Math.round(performance.now() - started);
    await devtools.close(admin);
    const returning = await devtools.open(`${origin}/?room=${room}`, undefined, { init });
    await waitFor(async () => {
      const [status] = await reports(devtools, [returning]);
      return status.joined && status.canSign && status.learnedModels.length === 2;
    }, "reopening the room restores both learned revisions from IndexedDB");
    await waitFor(() => evaluate(returning, 'Boolean(document.querySelector("#new-experiment:enabled"))'),
      "restored experiment controls render");
    await evaluate(returning, 'document.querySelector("#new-experiment").click()');
    assert.deepEqual(await evaluate(returning, `(() => {
      const select = document.querySelector("#starting");
      return [select.value, [...select.options].map(option => option.value)];
    })()`), ["latest", ["fresh", "latest", finalModel.hash, fromPeer.hash]]);
    assert.deepEqual(await evaluate(returning, `["width", "layers", "heads"].map(id => {
      const input = document.getElementById(id);
      return [input.valueAsNumber, input.matches(":disabled")];
    })`), [[12, true], [2, true], [3, true]]);
    assert.ok(await evaluate(returning, `["learning-rate", "simulations", "rounds", "ascension", "experiment-label"]
      .every(id => document.getElementById(id).matches(":enabled"))`));
    await evaluate(returning, `(() => {
      document.querySelector("#starting").value = ${JSON.stringify(fromPeer.hash)};
      document.querySelector("#starting").dispatchEvent(new Event("change", { bubbles: true }));
      document.querySelector("#rounds").value = 1;
      document.querySelector("#runs").value = 1;
      document.querySelector("#seed").value = 113;
      document.querySelector("#eval-runs").value = 1;
      document.querySelector("#learning-rate").value = 0.002;
      document.querySelector("#experiment-label").value = "Continuation";
      document.querySelector("#experiment").requestSubmit();
    })()`);
    const continued = await waitFor(async () => {
      const [status] = await reports(devtools, [returning]);
      const run = status.experiments.find(({ manifest }) => manifest.series_id !== second.series_id);
      if (run?.trainingError) throw new Error(run.trainingError);
      return run?.training && run;
    }, "continuation runs from the explicitly selected older revision", 120_000);
    assert.equal(continued.manifest.model_revision, fromPeer.hash);
    assert.equal(continued.manifest.learning_rate, 0.002);
    assert.equal(continued.training.optimizer_steps, fromPeer.step + 3 * Math.ceil(continued.training.examples / 16));

    await evaluate(returning, 'document.querySelector("#new-experiment").click()');
    await evaluate(returning, `(() => {
      document.querySelector("#rounds").value = 1;
      document.querySelector("#runs").value = 1;
      document.querySelector("#ascension").value = 1;
      document.querySelector("#eval-runs").value = 0;
      document.querySelector("#experiment").requestSubmit();
    })()`);
    const uphill = await waitFor(async () => {
      const [status] = await reports(devtools, [returning]);
      const run = status.experiments.find(({ manifest }) => manifest.ascension === 1);
      if (run?.trainingError) throw new Error(run.trainingError);
      return run?.training && run;
    }, "an A1 series with eval disabled", 120_000);
    assert.equal(uphill.manifest.eval_runs, 0);
    assert.equal(Object.hasOwn(uphill.manifest, "label"), false);
    assert.deepEqual(await evaluate(returning, `[
      document.querySelector("#chart-ascension").value, document.querySelector("#chart-source").value,
      [...document.querySelectorAll("[data-series]")].map(row => row.dataset.series), progressPoints.length,
    ]`), ["1", "training", [uphill.manifest.series_id], 1]);

    const select = (id, value) => evaluate(returning, `(() => {
      const input = document.getElementById(${JSON.stringify(id)});
      input.value = ${JSON.stringify(value)};
      input.dispatchEvent(new Event("change", { bubbles: true }));
    })()`);
    await select("chart-ascension", "0");
    assert.equal(await evaluate(returning, 'document.querySelector("#chart-source").value'), "eval");
    await waitFor(() => evaluate(returning, `progressPoints.length === 3 &&
      new Set(progressPoints.map(([, , color]) => color)).size === 2 &&
      learningEvidence.texts.includes("Cumulative Runs") &&
      ["Compact", "Continuation"].every(label =>
        [...document.querySelectorAll(".chart-legend li")].some(chip => chip.textContent.trim() === label))`),
    "two distinct series and three evaluation points at A0");
    await select("chart-axis", "elapsed");
    await waitFor(() => evaluate(returning, `learningEvidence.texts.includes("Elapsed Time") &&
      learningEvidence.texts.some(text => /\\d s$/.test(text)) && progressPoints.length === 3`),
    "three points on the elapsed axis with time-formatted ticks");
    await evaluate(returning, `(() => {
      const canvas = document.querySelector('canvas[aria-label="Progress Across Runs"]');
      canvas.scrollIntoView({ block: "center" });
      const rect = canvas.getBoundingClientRect();
      const [x, y] = progressPoints[0];
      canvas.dispatchEvent(new MouseEvent("mousemove", {
        bubbles: true, clientX: rect.left + x, clientY: rect.top + y,
      }));
    })()`);
    await waitFor(() => evaluate(returning, `learningEvidence.texts.some(text => /^Round [12]\\/[12] · A0$/.test(text)) &&
      learningEvidence.texts.some(text => /^Eval seeds? 1000000/.test(text)) &&
      learningEvidence.texts.some(text => /^Training loss [0-9]/.test(text))`), "rich tooltip for a plotted round");
    await evaluate(returning, 'window.captureClipboard = true; document.querySelector("#copy-comparison").click()');
    const markdown = await evaluate(returning, "window.copiedText");
    for (const text of ["Tactical Self-Play · Ascension 0", "Compact", "Continuation", "Mean HP", "Training loss"]) {
      assert.ok(markdown.includes(text), text);
    }
    assert.ok(!markdown.includes(uphill.manifest.series_id));

    return {
      browser: browser.product, peers: tabs.length, runsPerRound, simulations: 4,
      startingWeights: "fresh", wallMs: learningWall,
      verifiedRoundTwoReplay: seed,
      continuation: { revision: continued.manifest.model_revision, step: continued.training.optimizer_steps },
      browserModel: { bytes: fromPeer.bytes, round2: fromPeer, final: finalModel },
      rounds: a.experiments.map(({ manifest, results, training }) => {
        const stat = (key) => results.reduce((total, { summary }) => total + summary[key], 0);
        return {
          round: manifest.round, startSeed: manifest.start_seed, inputRevision: manifest.model_revision,
          outputRevision: training.model_revision, wins: stat("wins"), losses: stat("losses"),
          truncated: stat("truncated"), meanHp: stat("hp") / runsPerRound, examples: training.examples,
          initialLoss: training.initial_loss, optimizerSteps: training.optimizer_steps,
          epochs: training.epochs.map(([loss, ms]) => ({ loss, ms })),
          chunksPerPeer: [a, b].map(({ peerId }) => results.filter(({ peer_id }) => peer_id === peerId).length),
          trajectoryChunksFromPeer: transferred[manifest.round - 1],
        };
      }),
    };
  } finally {
    await devtools.call("Target.disposeBrowserContext", { browserContextId });
  }
}

const files = await loadSwarmAssets(options["skip-build"]);
const forbiddenRequests = [];
const service = await serve(files, {
  attach: (server) => attachRelay(server, { adminKey: publicKey }),
  async handleRequest(request, response) {
    const url = new URL(request.url, "http://localhost");
    const room = roomName(url.pathname);
    if (room) {
      const result = await roomAdmission(url, room, publicKey, request.headers.upgrade);
      response.writeHead(result.status, Object.fromEntries(result.headers)).end(await result.text());
      return true;
    }
    if (!/^\/(?:blobs|rooms|models|ort)\//.test(request.url)) return false;
    forbiddenRequests.push([request.method, request.url]);
    response.writeHead(404).end();
    return true;
  },
});
try {
  const report = await withChrome(options.chrome, (devtools, browser) => learn(devtools, browser, service.origin));
  assert.deepEqual(forbiddenRequests, []);
  console.log(JSON.stringify({ ...report, storageRequests: 0, staticModelRequests: 0 }, null, 2));
} finally {
  for (const socket of service.relay.clients) socket.terminate();
  service.relay.close();
  service.server.closeAllConnections();
  service.server.close();
}
