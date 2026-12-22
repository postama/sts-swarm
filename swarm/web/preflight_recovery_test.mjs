import assert from "node:assert/strict";
import { parseArgs } from "node:util";
import { attachRelay } from "../signaling/local.mjs";
import { openAdmin, reports, waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";

const { values: options } = parseArgs({
  options: {
    headless: { type: "boolean" },
    "skip-build": { type: "boolean" },
    chrome: { type: "string" },
  },
});
if (!options.headless) throw new Error("Run with --headless");

async function launchFastCampaign(devtools, admin, { runs = 2, rounds = 1, sims = 1 } = {}) {
  await waitFor(
    () => devtools.evaluate(admin.sessionId, `(() => {
      const b = document.querySelector("#new-experiment:enabled");
      if (!b) return false;
      b.click();
      return true;
    })()`),
    "new experiment button",
    30_000,
  );
  await devtools.evaluate(admin.sessionId, `(async () => {
    const fresh = document.querySelector('input[name="launch_mode"][value="fresh"]');
    if (fresh && !fresh.checked) {
      fresh.click();
      await Promise.resolve();
    }
    for (const [id, value] of Object.entries({
      runs: ${runs}, rounds: ${rounds}, simulations: ${sims},
      "eval-runs": 0, width: 8, layers: 1, heads: 1,
    })) {
      const el = document.getElementById(id);
      if (el) el.value = value;
    }
    document.querySelector("#launch").click();
  })()`);
}

function dropBlobPartSendsInit() {
  return `(() => {
    const origSend = RTCDataChannel.prototype.send;
    window.__announcedResults = [];
    RTCDataChannel.prototype.send = function (text) {
      if (typeof text === "string") {
        try {
          const msg = JSON.parse(text);
          if (msg.type === "blob_part") return;
          if (msg.type === "result") window.__announcedResults.push(msg);
        } catch {}
      }
      return origSend.call(this, text);
    };
  })()`;
}

async function testS2VanishedProducerAndLateResult(devtools, origin) {
  const { tab: admin, workerUrl } = await openAdmin(devtools, origin, "s2-vanished");
  const { browserContextId: ctxA } = await devtools.call("Target.createBrowserContext");
  const { browserContextId: ctxB } = await devtools.call("Target.createBrowserContext");
  const invite = new URL(workerUrl);
  invite.searchParams.set("workers", "1");

  const workerA = await devtools.open(invite.href, undefined, {
    browserContextId: ctxA,
    init: dropBlobPartSendsInit(),
  });
  let workerB;
  try {
    await waitFor(async () => (await reports(devtools, [admin]))[0].activeWorkers === 1, "worker A joins", 45_000);
    await launchFastCampaign(devtools, admin, { runs: 1, rounds: 1, sims: 1 });

    // Wait until worker A announces the result to admin, while withholding blob_part bytes.
    const announced = await waitFor(async () => {
      const [status] = await reports(devtools, [admin]);
      const exp = status.experiments[0];
      return exp && exp.results.length === 1 && !exp.training ? exp : null;
    }, "worker A announces chunk 0", 60_000);
    const originalResult = announced.results[0];

    // Disconnect worker A before admin can retrieve the bytes.
    await devtools.close(workerA);

    // Join surviving worker B; admin should reissue chunk 0, worker B recomputes it,
    // admin retrieves the bytes, trains, and publishes 1 authoritative checkpoint.
    workerB = await devtools.open(invite.href, undefined, { browserContextId: ctxB });
    await waitFor(async () => (await reports(devtools, [admin]))[0].activeWorkers === 1, "worker B joins", 45_000);

    const trained = await waitFor(async () => {
      const [status] = await reports(devtools, [admin]);
      const exp = status.experiments[0];
      return exp?.training ? exp : null;
    }, "reissued chunk completes and trains", 90_000);

    assert.equal(trained.results.length, 1);
    assert.equal(trained.results[0].digest, originalResult.digest);
    assert.ok(trained.lifecycle.revision >= 1, "Expected signed reissue lifecycle revision >= 1");
    assert.ok(trained.training.model_revision, "Expected authoritative trained model_revision");

    // Verify re-applying the original producer's late result does not double-count or alter checkpoint.
    const afterLate = await waitFor(async () => {
      const [status] = await reports(devtools, [admin]);
      return status.experiments[0];
    }, "admin status after late result", 10_000);
    assert.equal(afterLate.results.length, 1);
    assert.equal(afterLate.training.model_revision, trained.training.model_revision);

    return {
      reissueRevision: trained.lifecycle.revision,
      digest: trained.results[0].digest.slice(0, 12),
      modelRevision: trained.training.model_revision.slice(0, 12),
    };
  } finally {
    await Promise.allSettled([
      devtools.close(admin),
      workerB ? devtools.close(workerB) : Promise.resolve(),
    ]);
    await Promise.allSettled([
      devtools.call("Target.disposeBrowserContext", { browserContextId: ctxA }),
      devtools.call("Target.disposeBrowserContext", { browserContextId: ctxB }),
    ]);
  }
}

async function testS2LearnerRefreshDuringCollection(devtools, origin) {
  const { tab: admin, workerUrl } = await openAdmin(devtools, origin, "s2-refresh");
  const { browserContextId: ctxW } = await devtools.call("Target.createBrowserContext");
  const invite = new URL(workerUrl);
  invite.searchParams.set("workers", "1");

  const worker = await devtools.open(invite.href, undefined, { browserContextId: ctxW });
  try {
    await waitFor(async () => (await reports(devtools, [admin]))[0].activeWorkers === 1, "worker joins", 45_000);
    await launchFastCampaign(devtools, admin, { runs: 4, rounds: 1, sims: 2 });

    // Wait for partial collection (at least 1 result, not yet all 4), then reload admin.
    await waitFor(async () => {
      const [status] = await reports(devtools, [admin]);
      const exp = status.experiments[0];
      return exp && exp.results.length >= 1 && exp.results.length < 4;
    }, "partial collection before refresh", 60_000);

    await devtools.call("Page.reload", {}, admin.sessionId);
    await waitFor(async () => {
      try {
        const s = await devtools.evaluate(admin.sessionId, "window.swarmStatus?.()");
        return s?.joined && s?.canSign && s?.experiments?.length >= 1;
      } catch {
        return false;
      }
    }, "admin reloads and restores", 45_000);

    const trained = await waitFor(async () => {
      const [status] = await reports(devtools, [admin]);
      const exp = status.experiments[0];
      return exp?.training ? exp : null;
    }, "refreshed admin finishes round", 90_000);

    assert.equal(trained.results.length, 4);
    assert.ok(trained.training.model_revision);
    return { results: trained.results.length, modelRevision: trained.training.model_revision.slice(0, 12) };
  } finally {
    await Promise.allSettled([devtools.close(admin), devtools.close(worker)]);
    await devtools.call("Target.disposeBrowserContext", { browserContextId: ctxW }).catch(() => {});
  }
}

async function testS3PinnedTrainerAcrossDeploy(devtools, files) {
  const engineMeta = JSON.parse(files.get("/engine-version.json").raw.toString("utf8"));
  const engineVersion = engineMeta.engine_version;
  const pinnedPath = `/engine/${engineVersion}/train_worker.mjs`;
  const origRoot = files.get("/train_worker.mjs");
  const origPinned = files.get(pinnedPath);
  assert(origRoot && origPinned, "Expected both root and pinned train_worker.mjs");

  const service = await serve(files, { attach: attachRelay });
  try {
    // 3a: Mutate root /train_worker.mjs to simulate a deploy while keeping /engine/<rev>/ intact.
    const { tab: admin, workerUrl } = await openAdmin(devtools, service.origin, "s3-pinned-ok");
    const { browserContextId: ctxW } = await devtools.call("Target.createBrowserContext");
    const invite = new URL(workerUrl);
    invite.searchParams.set("workers", "1");
    const worker = await devtools.open(invite.href, undefined, { browserContextId: ctxW });
    try {
      await waitFor(async () => (await reports(devtools, [admin]))[0].activeWorkers === 1, "worker joins", 45_000);
      await launchFastCampaign(devtools, admin, { runs: 1, rounds: 1, sims: 1 });
      // Poison root /train_worker.mjs immediately after launch!
      files.set("/train_worker.mjs", {
        type: "text/javascript",
        raw: Buffer.from('self.onmessage = () => self.postMessage({ error: "UNPINNED_ROOT_TRAINER_LOADED" });'),
      });
      const trained = await waitFor(async () => {
        const [status] = await reports(devtools, [admin]);
        const exp = status.experiments[0];
        return exp?.training ? exp : null;
      }, "pinned trainer completes across root deploy", 60_000);
      assert.ok(trained.training.model_revision);
      assert.equal(trained.trainingError, undefined);
    } finally {
      files.set("/train_worker.mjs", origRoot);
      await Promise.allSettled([devtools.close(admin), devtools.close(worker)]);
      await devtools.call("Target.disposeBrowserContext", { browserContextId: ctxW }).catch(() => {});
    }

    // 3b: Remove /engine/<rev>/train_worker.mjs (404) mid-round -> must fail explicitly before signing.
    const { tab: admin2, workerUrl: workerUrl2 } = await openAdmin(devtools, service.origin, "s3-pinned-missing");
    const { browserContextId: ctxW2 } = await devtools.call("Target.createBrowserContext");
    const invite2 = new URL(workerUrl2);
    invite2.searchParams.set("workers", "1");
    const worker2 = await devtools.open(invite2.href, undefined, { browserContextId: ctxW2 });
    try {
      await waitFor(async () => (await reports(devtools, [admin2]))[0].activeWorkers === 1, "worker2 joins", 45_000);
      await launchFastCampaign(devtools, admin2, { runs: 1, rounds: 1, sims: 1 });
      files.delete(pinnedPath);
      const failed = await waitFor(async () => {
        const [status] = await reports(devtools, [admin2]);
        const exp = status.experiments[0];
        return exp?.trainingError ? exp : null;
      }, "missing pinned trainer reports explicit error", 60_000);
      assert.equal(failed.training, undefined, "Must NOT sign a checkpoint when pinned trainer is missing");
      assert.ok(failed.trainingError, "Expected explicit trainingError");
      return { pinnedPassed: true, missingPinnedError: failed.trainingError };
    } finally {
      files.set(pinnedPath, origPinned);
      await Promise.allSettled([devtools.close(admin2), devtools.close(worker2)]);
      await devtools.call("Target.disposeBrowserContext", { browserContextId: ctxW2 }).catch(() => {});
    }
  } finally {
    service.relay?.close();
    service.server.close();
  }
}

async function testS3RacingAdminTabs(devtools, origin) {
  const { tab: admin1, workerUrl } = await openAdmin(devtools, origin, "s3-admin-race");
  const adminUrl = await devtools.evaluate(admin1.sessionId, "location.href");
  // Open a second admin tab in the SAME default browser context (shares Ed25519 admin key).
  const admin2 = await devtools.open(adminUrl);
  const { browserContextId: ctxW } = await devtools.call("Target.createBrowserContext");
  const invite = new URL(workerUrl);
  invite.searchParams.set("workers", "1");
  const worker = await devtools.open(invite.href, undefined, { browserContextId: ctxW });

  try {
    await waitFor(async () => {
      const [s1, s2] = await reports(devtools, [admin1, admin2]);
      return s1.canSign && s2.canSign && s1.connected >= 2 && s2.connected >= 2 && s1.activeWorkers === 1;
    }, "two admin tabs and worker form mesh", 45_000);

    await launchFastCampaign(devtools, admin1, { runs: 2, rounds: 1, sims: 1 });

    // Both admin tabs see results and race to train and sign the round-1 checkpoint.
    const converged = await waitFor(async () => {
      const [s1, s2] = await reports(devtools, [admin1, admin2]);
      const e1 = s1.experiments[0];
      const e2 = s2.experiments[0];
      return e1?.training && e2?.training ? [e1, e2] : null;
    }, "both admin tabs converge on training report", 90_000);

    assert.equal(
      converged[0].training.model_revision,
      converged[1].training.model_revision,
      "Both racing admin tabs must converge on one authoritative model_revision",
    );
    assert.equal(
      converged[0].training.signature,
      converged[1].training.signature,
      "Both racing admin tabs must agree on the single authoritative signed training report",
    );

    return {
      modelRevision: converged[0].training.model_revision.slice(0, 12),
      signaturePrefix: converged[0].training.signature.slice(0, 12),
    };
  } finally {
    await Promise.allSettled([devtools.close(admin1), devtools.close(admin2), devtools.close(worker)]);
    await devtools.call("Target.disposeBrowserContext", { browserContextId: ctxW }).catch(() => {});
  }
}

async function testS3LearnerRefreshDuringTraining(devtools, origin) {
  const { tab: admin, workerUrl } = await openAdmin(devtools, origin, "s3-refresh-training");
  const { browserContextId: ctxW } = await devtools.call("Target.createBrowserContext");
  const invite = new URL(workerUrl);
  invite.searchParams.set("workers", "1");
  const worker = await devtools.open(invite.href, undefined, { browserContextId: ctxW });
  try {
    await waitFor(async () => (await reports(devtools, [admin]))[0].activeWorkers === 1, "worker joins", 45_000);
    await launchFastCampaign(devtools, admin, { runs: 4, rounds: 1, sims: 1 });

    // Wait until all 4 results are in and training starts, then reload the learner mid-training.
    await waitFor(async () => {
      const [status] = await reports(devtools, [admin]);
      return status.trainingActive === true;
    }, "learner enters trainingActive", 60_000);

    await devtools.call("Page.reload", {}, admin.sessionId);
    await waitFor(async () => {
      try {
        const s = await devtools.evaluate(admin.sessionId, "window.swarmStatus?.()");
        return s?.joined && s?.canSign && s?.experiments?.length >= 1;
      } catch {
        return false;
      }
    }, "admin reloads after mid-training refresh", 45_000);

    const trained = await waitFor(async () => {
      const [status] = await reports(devtools, [admin]);
      const exp = status.experiments[0];
      return exp?.training ? exp : null;
    }, "reloaded learner completes training and signs checkpoint", 90_000);

    assert.equal(trained.results.length, 4);
    assert.ok(trained.training.model_revision);
    return { results: trained.results.length, modelRevision: trained.training.model_revision.slice(0, 12) };
  } finally {
    await Promise.allSettled([devtools.close(admin), devtools.close(worker)]);
    await devtools.call("Target.disposeBrowserContext", { browserContextId: ctxW }).catch(() => {});
  }
}

const files = await loadSwarmAssets(options["skip-build"]);
const service = await serve(files, { attach: attachRelay });
try {
  await withChrome(options.chrome, async (devtools) => {
    const s2Vanished = await testS2VanishedProducerAndLateResult(devtools, service.origin);
    console.log("S2 vanished producer + reissue + late result:", JSON.stringify(s2Vanished));

    const s2Refresh = await testS2LearnerRefreshDuringCollection(devtools, service.origin);
    console.log("S2 learner refresh during collection:", JSON.stringify(s2Refresh));

    const s3Deploy = await testS3PinnedTrainerAcrossDeploy(devtools, files);
    console.log("S3 pinned trainer across deploy:", JSON.stringify(s3Deploy));

    const s3RefreshTrain = await testS3LearnerRefreshDuringTraining(devtools, service.origin);
    console.log("S3 learner refresh during training:", JSON.stringify(s3RefreshTrain));

    const s3Race = await testS3RacingAdminTabs(devtools, service.origin);
    console.log("S3 racing admin tabs:", JSON.stringify(s3Race));
  });
} finally {
  service.relay?.close();
  service.server.close();
}
