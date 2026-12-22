import { fromHex, pinAuthority, toHex, validRoom } from "../../web/protocol.mjs";
import { savedRoomPin } from "../../web/room_config.mjs";

export function keyStorage(origin, room) {
  return `spire-admin:${origin}/${room}`;
}

export async function importBackup(backup) {
  const { room, publicKey, privateKey } = backup;
  if (!validRoom(room)) {
    throw new Error("Invalid swarm channel in the admin backup.");
  }
  if (typeof publicKey !== "string" || !/^[0-9a-f]{64}(?![\s\S])/.test(publicKey)) {
    throw new Error("Invalid Ed25519 public key in the admin backup.");
  }
  const pin = await pinAuthority(room, publicKey);
  if (typeof privateKey !== "string" || !/^[0-9a-f]{96}$/.test(privateKey)) {
    throw new Error("Invalid Ed25519 private key backup");
  }
  const key = await crypto.subtle.importKey("pkcs8", fromHex(privateKey), "Ed25519", true, ["sign"]);
  const challenge = crypto.getRandomValues(new Uint8Array(32));
  const signature = await crypto.subtle.sign("Ed25519", key, challenge);
  if (!await crypto.subtle.verify("Ed25519", pin.key, signature, challenge)) {
    throw new Error("The private key does not match the backup’s public key.");
  }
  return { pin, privateKey: key };
}

export async function exportBackup({ pin, privateKey }) {
  return {
    room: pin.room, publicKey: pin.publicHex,
    privateKey: toHex(await crypto.subtle.exportKey("pkcs8", privateKey)),
  };
}

export async function strictRoomCredentials(origin, room, publicKey) {
  if (!validRoom(room)) {
    const err = new Error("Invalid swarm channel.");
    err.code = "INVALID_CONFIG";
    throw err;
  }
  if (typeof publicKey !== "string" || !/^[0-9a-f]{64}(?![\s\S])/.test(publicKey)) {
    const err = new Error("Controller requires the swarm's Ed25519 public key (64 lowercase hex digits).");
    err.code = "INVALID_CONFIG";
    throw err;
  }
  const storageKey = keyStorage(origin, room);
  const raw = localStorage.getItem(storageKey);
  if (!raw) {
    const err = new Error(
      `Controller admin key is not provisioned for room '${room}' on ${origin}. Run 'spire swarm provision-controller' first.`,
    );
    err.code = "KEY_MISSING";
    throw err;
  }
  let saved;
  try {
    saved = JSON.parse(raw);
  } catch {
    const err = new Error("Provisioned controller admin key backup is corrupt.");
    err.code = "KEY_MISMATCH";
    throw err;
  }
  if (!saved || typeof saved !== "object" || saved.room !== room || saved.publicKey !== publicKey) {
    const err = new Error("Provisioned controller admin key does not match the configured room or public key.");
    err.code = "KEY_MISMATCH";
    throw err;
  }
  try {
    return await importBackup(saved);
  } catch (reason) {
    const err = new Error(reason?.message || "Provisioned controller admin key failed verification.");
    err.code = "KEY_MISMATCH";
    throw err;
  }
}

export async function roomCredentials(origin, room, publicKey) {
  const storageKey = keyStorage(origin, room);
  const prepare = async () => {
    const read = () => JSON.parse(localStorage.getItem(storageKey));
    const saved = read();
    if (saved && saved.room !== room) throw new Error("Saved admin key is for another swarm channel.");
    if (saved && (!publicKey || saved.publicKey === publicKey)) {
      return importBackup(saved);
    }
    const pinned = publicKey || savedRoomPin(origin, room);
    if (pinned) return { pin: await pinAuthority(room, pinned) };

    const pair = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
    const pin = await pinAuthority(room, toHex(await crypto.subtle.exportKey("raw", pair.publicKey)));
    const created = { pin, privateKey: pair.privateKey };
    const backup = await exportBackup(created);
    const concurrent = read();
    if (concurrent) return importBackup(concurrent);
    localStorage.setItem(storageKey, JSON.stringify(backup));
    return created;
  };
  return navigator.locks ? navigator.locks.request(storageKey, prepare) : prepare();
}
