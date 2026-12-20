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
