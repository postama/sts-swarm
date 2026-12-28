import test from "node:test";
import assert from "node:assert/strict";
import { assertLaunchConfigObject } from "./launch_config.mjs";
import { SpireError } from "./config.mjs";

test("launch config framing accepts a JSON object without applying semantic rules", () => {
  const raw = { launchMode: "nonsense", initSeed: -1, unknownField: true };
  assert.equal(assertLaunchConfigObject(raw), raw);
});

test("launch config framing rejects non-object JSON values", () => {
  for (const raw of [null, [], "text", 4]) {
    assert.throws(() => assertLaunchConfigObject(raw), (error) =>
      error instanceof SpireError && error.code === "INVALID_LAUNCH_CONFIG");
  }
});
