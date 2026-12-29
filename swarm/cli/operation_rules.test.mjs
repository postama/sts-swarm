import assert from "node:assert/strict";
import { test } from "node:test";
import { runCli } from "./spire.mjs";
import { validateOperationParams } from "../ui/src/operation_rules.js";

async function run(args) {
  const lines = [];
  const originalWrite = process.stdout.write;
  process.stdout.write = (value) => { lines.push(String(value)); return true; };
  try {
    const exitCode = await runCli([...args, "--json"]);
    return { exitCode, result: JSON.parse(lines.at(-1)) };
  } finally {
    process.stdout.write = originalWrite;
  }
}

test("CLI direct and research capture commands share read argument errors", async () => {
  const cases = [
    [["rounds", "compare", "s", "4", "4"], "INVALID_COMPARISON"],
    [["research", "capture", "i", "compare", "s", "4", "4"], "INVALID_COMPARISON"],
    [["experiments", "behavior", "s", "--from-round", "1", "--to-round", "51"], "RANGE_TOO_LARGE"],
    [["research", "capture", "i", "behavior", "s", "--from-round", "1", "--to-round", "51"], "RANGE_TOO_LARGE"],
    [["rounds", "analyze", "s", "4", "4"], "INVALID_COMPARISON"],
    [["research", "capture", "i", "analyze", "s", "4", "4"], "INVALID_COMPARISON"],
  ];
  for (const [args, code] of cases) {
    const result = await run(args);
    assert.equal(result.exitCode, 1);
    assert.equal(result.result.error.code, code);
  }
  const zeroStall = await run(["rounds", "wait", "s", "1", "--timeout-ms", "1", "--stall-ms", "0"]);
  assert.equal(zeroStall.exitCode, 1);
  assert.notEqual(zeroStall.result.error.code, "BAD_ARGS");
});

test("browser operation defaults keep list and show pages at 20", () => {
  assert.equal(validateOperationParams("experiments.list", {}, { defaults: true }).params.limit, 20);
  assert.equal(validateOperationParams("experiments.show", { seriesId: "s" }, { defaults: true }).params.limit, 20);
  for (const [action, params] of [["experiments.list", { limit: null }], ["experiments.show", { seriesId: "s", limit: null }]]) {
    assert.equal(validateOperationParams(action, params, { defaults: true }).ok, false);
    assert.equal(validateOperationParams(action, params, { defaults: false }).ok, false);
  }
});
