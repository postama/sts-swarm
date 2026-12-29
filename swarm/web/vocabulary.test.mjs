import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import test from "node:test";
import { tacticalSchema } from "./tactical_schema.mjs";
import { strategicSchema } from "./strategic_schema.mjs";

const sha256 = (value) => createHash("sha256").update(value).digest("hex");

test("ordered vocabulary preserves schema IDs and reserved PAD/UNK", () => {
  assert.equal(tacticalSchema.vocab_size, 1053);
  assert.equal(strategicSchema.vocab_size, 1051);
  assert.equal(sha256(JSON.stringify(Object.entries(tacticalSchema.vocabulary))), "2ba65ce178f59b6687e53862bdd9b5ad5dfbfb26b1bbd3c58be6057b1663f3c8");
  assert.equal(sha256(JSON.stringify(Object.entries(strategicSchema.vocabulary))), "415ced033dce17e29ce073c6acbac96dd8a30e50dc9c0272bf5c68e795b853a2");
  assert.equal(Math.min(...Object.values(tacticalSchema.vocabulary)), 2);
  assert.equal(Math.min(...Object.values(strategicSchema.vocabulary)), 2);
  assert.equal(tacticalSchema.vocabulary.PAD, undefined);
  assert.equal(tacticalSchema.vocabulary.UNK, undefined);
});
