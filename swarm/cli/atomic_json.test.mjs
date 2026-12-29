import assert from "node:assert/strict";
import { mkdir, mkdtemp, readdir, readFile, rm, stat, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { atomicWriteJson } from "./atomic_json.mjs";
import { SpireError } from "./config.mjs";

test("atomic JSON replacement creates private directories and files, formats JSON, and replaces without temp files", async () => {
  const root = await mkdtemp(join(tmpdir(), "spire-atomic-json-"));
  const dir = join(root, "missing", "nested");
  const filePath = join(dir, "state.json");
  try {
    await atomicWriteJson(filePath, { second: 2, first: 1 }, "TEST_FAILURE", "write failed");
    assert.equal((await stat(join(root, "missing"))).mode & 0o777, 0o700);
    assert.equal((await stat(dir)).mode & 0o777, 0o700);
    assert.equal((await stat(filePath)).mode & 0o777, 0o600);
    assert.equal(await readFile(filePath, "utf8"), '{\n  "second": 2,\n  "first": 1\n}\n');

    await atomicWriteJson(filePath, { replaced: true }, "TEST_FAILURE", "write failed");
    assert.equal(await readFile(filePath, "utf8"), '{\n  "replaced": true\n}\n');
    assert.deepEqual(await readdir(dir), ["state.json"]);
  } finally {
    await rm(root, { recursive: true, force: true });
  }
});

test("atomic JSON replacement removes its temp file and preserves the existing target on rename failure", async () => {
  const root = await mkdtemp(join(tmpdir(), "spire-atomic-json-failure-"));
  const targetDir = join(root, "target.json");
  await mkdir(targetDir);
  try {
    await assert.rejects(
      atomicWriteJson(targetDir, { changed: true }, "TEST_FAILURE", "write failed"),
      (error) => error instanceof SpireError && error.code === "TEST_FAILURE",
    );
    assert.equal((await stat(targetDir)).isDirectory(), true);
    assert.deepEqual(await readdir(root), ["target.json"]);

    const parentFile = join(root, "parent-file");
    await writeFile(parentFile, "preserve me");
    await assert.rejects(
      atomicWriteJson(join(parentFile, "state.json"), {}, "TEST_FAILURE", "write failed"),
      (error) => !(error instanceof SpireError) && error.code === "EEXIST",
    );
    assert.equal(await readFile(parentFile, "utf8"), "preserve me");
    assert.deepEqual(await readdir(root), ["parent-file", "target.json"]);

    const serializationPath = join(root, "serialization", "state.json");
    const cyclic = {};
    cyclic.self = cyclic;
    await assert.rejects(
      atomicWriteJson(serializationPath, cyclic, "TEST_FAILURE", "write failed"),
      (error) => !(error instanceof SpireError) && error instanceof TypeError,
    );
    assert.deepEqual(await readdir(join(root, "serialization")), []);
    assert.deepEqual(await readdir(root), ["parent-file", "serialization", "target.json"]);
  } finally {
    await rm(root, { recursive: true, force: true });
  }
});
