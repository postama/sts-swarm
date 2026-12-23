import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { mkdtemp, readFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { promisify } from "node:util";

test("repeated training benchmarks start from the same model and experience", async (t) => {
  const dir = await mkdtemp(join(tmpdir(), "spire-training-bench-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const output = join(dir, "trial.json");
  await promisify(execFile)(process.execPath, [
    "training_memory_bench.mjs", "--runs", "1", "--replay-rounds", "1",
    "--repetitions", "2", "--output", output,
  ], { cwd: import.meta.dirname });
  const { runs } = JSON.parse(await readFile(output, "utf8"));
  assert.equal(runs.length, 2);
  const reports = runs.map(({ report }) => ({
    ...report,
    epochs: report.epochs.map(([loss]) => loss),
    strategic_epochs: report.strategic_epochs.map(([loss]) => loss),
  }));
  assert.deepEqual(reports[1], reports[0]);
});

test("changing fit width keeps the rollout checkpoint and recorded frames fixed", async (t) => {
  const dir = await mkdtemp(join(tmpdir(), "spire-training-width-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const run = promisify(execFile);
  const measure = async (width) => {
    const output = join(dir, `width-${width}.json`);
    await run(process.execPath, [
      "training_memory_bench.mjs", "--runs", "1", "--replay-rounds", "1",
      "--fit-width", String(width), "--output", output,
    ], { cwd: import.meta.dirname });
    return JSON.parse(await readFile(output, "utf8"));
  };
  const original = await measure(16);
  const wider = await measure(32);
  assert.equal(wider.rolloutModelSha256, original.rolloutModelSha256);
  assert.equal(wider.experienceSha256, original.experienceSha256);
  assert.equal(wider.runs[0].report.examples, original.runs[0].report.examples);
  assert.notEqual(wider.inputModelSha256, original.inputModelSha256);
});
