import assert from "node:assert/strict";
import test from "node:test";
import { validateIpcRequest } from "./ipc.mjs";
import { toManifestLaunchConfig, validateLaunchConfigObject } from "./launch_config.mjs";

const hex = (c) => c.repeat(64);

test("validateLaunchConfigObject accepts valid fresh and resume configs and maps to manifest config", () => {
  const fresh = validateLaunchConfigObject({
    launchMode: "fresh",
    initSeed: 777,
    startSeed: 101,
    rounds: 4,
    runsPerRound: 8,
    evalRuns: 6,
    evalStartSeed: 200_000,
    simulations: 8,
    learningRate: 0.002,
    width: 24,
    layers: 2,
    heads: 4,
    character: "ironclad",
    ascension: 3,
    label: "  test fresh  ",
  });
  assert.equal(fresh.launchMode, "fresh");
  assert.equal(fresh.initSeed, 777);
  assert.equal(fresh.label, "test fresh");
  const manifestFresh = toManifestLaunchConfig(fresh);
  assert.equal(manifestFresh.launch_mode, "fresh");
  assert.equal(manifestFresh.init_seed, 777);
  assert.equal(manifestFresh.chunk_count, 8);
  assert.equal(manifestFresh.eval_runs, 6);
  assert.equal(manifestFresh.eval_start_seed, 200_000);
  assert.equal(manifestFresh.label, "test fresh");

  const resume = validateLaunchConfigObject({
    launchMode: "resume",
    starting: "latest",
    startSeed: 500,
    rounds: 2,
    runsPerRound: 4,
    evalRuns: 0,
  });
  assert.equal(resume.launchMode, "resume");
  assert.equal(resume.starting, "latest");
  assert.equal(resume.width, undefined);
  assert.equal(resume.evalStartSeed, 0);
  const manifestResume = toManifestLaunchConfig(resume);
  assert.equal(manifestResume.launch_mode, "resume");
  assert.equal(manifestResume.starting, "latest");
  assert.equal(Object.hasOwn(manifestResume, "init_seed"), false);
  assert.equal(Object.hasOwn(manifestResume, "width"), false);

  const explicitResume = validateLaunchConfigObject({
    launchMode: "resume",
    starting: hex("a"),
  });
  assert.equal(toManifestLaunchConfig(explicitResume).parent_model_revision, hex("a"));
});

test("validateLaunchConfigObject rejects unknown fields, credentials, missing initSeed, and invalid ranges", () => {
  assert.throws(
    () => validateLaunchConfigObject({
      launchMode: "fresh",
      initSeed: 1,
      privateKey: "secret",
      evalCode: "process.exit(1)",
    }),
    (err) => {
      assert.equal(err.code, "INVALID_LAUNCH_CONFIG");
      const fields = err.details.issues.map((i) => i.field).sort();
      assert.deepEqual(fields, ["evalCode", "privateKey"]);
      return true;
    },
  );

  // Fresh launch requires explicit initSeed and forbids starting.
  assert.throws(
    () => validateLaunchConfigObject({ launchMode: "fresh", starting: "latest" }),
    (err) => {
      assert.equal(err.code, "INVALID_LAUNCH_CONFIG");
      const fields = err.details.issues.map((i) => i.field);
      assert.ok(fields.includes("initSeed"));
      assert.ok(fields.includes("starting"));
      return true;
    },
  );

  // Resume launch requires starting and forbids initSeed.
  assert.throws(
    () => validateLaunchConfigObject({ launchMode: "resume", initSeed: 42 }),
    (err) => {
      assert.equal(err.code, "INVALID_LAUNCH_CONFIG");
      const fields = err.details.issues.map((i) => i.field);
      assert.ok(fields.includes("initSeed"));
      assert.ok(fields.includes("starting"));
      return true;
    },
  );

  // Invalid heads dividing width, invalid character, out-of-range learning rate.
  assert.throws(
    () => validateLaunchConfigObject({
      launchMode: "fresh",
      initSeed: 1,
      width: 16,
      heads: 3,
      character: "hermit",
      learningRate: 0.5,
    }),
    (err) => {
      assert.equal(err.code, "INVALID_LAUNCH_CONFIG");
      const fields = err.details.issues.map((i) => i.field);
      assert.ok(fields.includes("heads"));
      assert.ok(fields.includes("character"));
      assert.ok(fields.includes("learningRate"));
      return true;
    },
  );
});

test("IPC validates experiments.preview requests and rejects unknown fields or invalid limits", () => {
  const valid = validateIpcRequest(JSON.stringify({
    version: 1,
    action: "experiments.preview",
    params: {
      config: { launchMode: "fresh", initSeed: 123, rounds: 5, runsPerRound: 4 },
      scheduleLimit: 10,
    },
  }));
  assert.equal(valid.action, "experiments.preview");
  assert.equal(valid.params.scheduleLimit, 10);
  assert.equal(valid.params.config.initSeed, 123);

  assert.throws(
    () => validateIpcRequest(JSON.stringify({
      version: 1,
      action: "experiments.preview",
      params: { config: { launchMode: "fresh", initSeed: 1 }, extra: true },
    })),
    /unsupported fields: extra/,
  );

  assert.throws(
    () => validateIpcRequest(JSON.stringify({
      version: 1,
      action: "experiments.preview",
      params: { config: { launchMode: "fresh", initSeed: 1 }, scheduleLimit: 51 },
    })),
    /scheduleLimit must be an integer between 1 and 50/,
  );
});
