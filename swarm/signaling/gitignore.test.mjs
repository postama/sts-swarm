import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { test } from "node:test";

test("Git ignores Wrangler's local secrets and environment variants", () => {
  const files = [".dev.vars", ".dev.vars.preview"];
  const ignored = execFileSync("git", ["check-ignore", "--no-index", "--", ...files], {
    cwd: new URL("./", import.meta.url),
    encoding: "utf8",
  });
  assert.deepEqual(ignored.trim().split("\n"), files);
});
