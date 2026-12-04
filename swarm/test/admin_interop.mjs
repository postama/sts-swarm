import { pinAuthority, signAdmin, toHex, verifyAdmin } from "../web/protocol.mjs";

const { room, publicKey, messages } = JSON.parse(process.argv[2]);
const pinned = await pinAuthority(room, publicKey);
for (const message of messages) await verifyAdmin(message, pinned);

const keys = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
console.log(JSON.stringify({
  publicKey: toHex(await crypto.subtle.exportKey("raw", keys.publicKey)),
  messages: await Promise.all(messages.map(({ type, ...message }) =>
    signAdmin(type, message, room, keys.privateKey))),
}));
