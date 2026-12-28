export const protocolVersion = 3;
export const blobPartBytes = 12 * 1024;
export const maxBlobParts = 2048;
export const campaignCharacters = ["ironclad", "silent", "defect", "watcher"];

export const validRoom = (value) => typeof value === "string" && /^[A-Za-z0-9_-]{1,64}(?![\s\S])/.test(value);
export const toHex = (bytes) => Array.from(new Uint8Array(bytes), (byte) => byte.toString(16).padStart(2, "0")).join("");
export const fromHex = (value) => Uint8Array.from(value.match(/../g), (byte) => Number.parseInt(byte, 16));

export async function pinAuthority(room, publicHex) {
  if (!validRoom(room)) throw new Error("Invalid room name");
  if (typeof publicHex !== "string" || !/^[0-9a-f]{64}$/.test(publicHex)) {
    throw new Error("Enter the room's Ed25519 public key (64 lowercase hex digits)");
  }
  const key = await crypto.subtle.importKey("raw", fromHex(publicHex), "Ed25519", false, ["verify"]);
  return Object.freeze({ room, key, publicHex });
}

export async function signAdmin(controlVm, type, body, room, privateKey) {
  const prepared = await controlVm.controlCall(["prepare_admin", type, body, room, Date.now()]);
  if (!prepared?.ok) throw new Error(prepared?.error ?? "invalid_admin_message");
  const signature = await crypto.subtle.sign("Ed25519", privateKey, new TextEncoder().encode(prepared.payload));
  return { ...prepared.message, signature: toHex(signature) };
}

export async function verifyAdmin(controlVm, message, authority) {
  const result = await controlVm.controlCall(["verify_admin", message, authority.room, authority.publicHex]);
  if (!result?.ok) throw new Error(result?.error ?? "invalid_admin_signature");
}
