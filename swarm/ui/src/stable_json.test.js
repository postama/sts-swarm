import assert from "node:assert/strict";
import { test } from "node:test";
import { stableJsonStringify } from "./stable_json.js";

test("stableJsonStringify preserves deterministic JSON ordering and existing edge semantics", () => {
  const left = { z: [null, true, 2, "x", { "😀": 1, "\uE000": 2 }], a: { y: 3, b: false } };
  const right = { a: { b: false, y: 3 }, z: [null, true, 2, "x", { "\uE000": 2, "😀": 1 }] };
  const expected = '{"a":{"b":false,"y":3},"z":[null,true,2,"x",{"😀":1,"":2}]}';

  assert.equal(stableJsonStringify(left), expected);
  assert.equal(stableJsonStringify(right), expected);
  assert.deepEqual(
    [null, true, false, 0, -1.5, "text", undefined].map(stableJsonStringify),
    ["null", "true", "false", "0", "-1.5", '"text"', undefined],
  );
  assert.equal(stableJsonStringify([undefined, null]), "[,null]");
  assert.equal(stableJsonStringify({ undefinedValue: undefined }), "{\"undefinedValue\":undefined}");
});
