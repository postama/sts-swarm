const encoder = new TextEncoder();
const decoder = new TextDecoder("utf-8", { fatal: true });
const validRoom = (room) => typeof room === "string" && /^[A-Za-z0-9_-]{1,64}(?![\s\S])/.test(room);

export const inviteLifetimeMs = 30 * 86_400_000;
export const lockedMessage = "This swarm is private. Open a Worker Invite link to contribute, or import an admin key in Settings.";

function encode(bytes) {
  return btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function decode(segment) {
  const bytes = Uint8Array.from(atob(segment.replace(/-/g, "+").replace(/_/g, "/")), (char) => char.charCodeAt(0));
  if (encode(bytes) !== segment) throw new Error("Invalid base64url");
  return bytes;
}

export async function signInvite({ room, exp }, privateKey) {
  const payload = encode(encoder.encode(JSON.stringify({ room, exp })));
  const signature = await crypto.subtle.sign("Ed25519", privateKey, encoder.encode(payload));
  return `${payload}.${encode(new Uint8Array(signature))}`;
}

export async function allowInvite(url, adminKey, expectedRoom) {
  if (adminKey === undefined) return true;
  if (!/^[0-9a-f]{64}(?![\s\S])/i.test(adminKey)) return false;
  const token = url.searchParams.get("invite");
  const segments = token?.match(/^([A-Za-z0-9_-]{1,256})\.([A-Za-z0-9_-]{86})(?![\s\S])/);
  if (!segments) return false;
  const [, payload, signature] = segments;
  try {
    const { room, exp } = JSON.parse(decoder.decode(decode(payload)));
    if (!validRoom(room) || (expectedRoom !== undefined && expectedRoom !== room) ||
        !Number.isSafeInteger(exp) || exp <= Date.now()) return false;
    const bytes = Uint8Array.from(adminKey.match(/../g), (byte) => parseInt(byte, 16));
    const key = await crypto.subtle.importKey("raw", bytes, "Ed25519", false, ["verify"]);
    return await crypto.subtle.verify("Ed25519", key, decode(signature), encoder.encode(payload));
  } catch {
    return false;
  }
}

export async function roomAdmission(url, room, adminKey, upgrade) {
  // A browser cannot read the status of a failed WebSocket upgrade.
  const headers = { "Cache-Control": "no-store", "Access-Control-Allow-Origin": "*" };
  if (!await allowInvite(url, adminKey, room)) return new Response("Forbidden", { status: 403, headers });
  if (upgrade?.toLowerCase() !== "websocket") return new Response("WebSocket required", { status: 426, headers });
}
