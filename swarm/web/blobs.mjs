import { toHex } from "./protocol.mjs";

export async function sha256(bytes) {
  return toHex(await crypto.subtle.digest("SHA-256", bytes));
}
