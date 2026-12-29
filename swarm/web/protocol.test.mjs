import assert from "node:assert/strict";
import test from "node:test";
import { otpControlVm } from "./otp_bridge.mjs";
import * as protocol from "./protocol.mjs";

test("protocol keeps browser cryptography, hex, and campaign constants", () => {
  assert.deepEqual(protocol.campaignCharacters, ["ironclad", "silent", "defect", "watcher"]);
  assert.equal(protocol.validRoom("room-1"), true);
  assert.equal(protocol.validRoom("bad room"), false);
  for (const name of ["protocolVersion", "blobPartBytes", "maxBlobParts"]) {
    assert.equal(Object.hasOwn(protocol, name), false, `${name} comes from OTP status`);
  }
  const bytes = Uint8Array.of(0, 15, 255);
  assert.equal(protocol.toHex(bytes), "000fff");
  assert.deepEqual(protocol.fromHex("000fff"), bytes);
  for (const name of ["validate", "wireMessage", "encode", "decode", "roundId", "evalId", "finalEvalId", "canonical"]) {
    assert.equal(Object.hasOwn(protocol, name), false, `${name} is retired from JavaScript`);
  }
});

test("OTP status exposes the authoritative blob transport limits", async () => {
  const { protocol: limits } = await otpControlVm.controlCall(["status"]);
  assert.deepEqual(limits && {
    protocol_version: limits.protocol_version,
    blob_part_bytes: limits.blob_part_bytes,
    max_blob_parts: limits.max_blob_parts,
  }, { protocol_version: 3, blob_part_bytes: 12 * 1024, max_blob_parts: 2048 });
});

test("WebCrypto signs the canonical payload prepared by OTP and OTP verifies it", async () => {
  const keys = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const publicHex = protocol.toHex(await crypto.subtle.exportKey("raw", keys.publicKey));
  const authority = await protocol.pinAuthority("experiments", publicHex);
  const message = await protocol.signAdmin(otpControlVm, "lifecycle", {
    manifest_id: "series:1", status: "paused", revision: 1,
  }, "experiments", keys.privateKey);
  assert.equal(message.created_at, undefined);
  assert.equal((await otpControlVm.controlCall(["verify_admin", message, authority.room, authority.publicHex])).ok, true);
  assert.equal((await otpControlVm.controlCall(["verify_admin", { ...message, revision: 2 }, authority.room, authority.publicHex])).ok, false);
});
