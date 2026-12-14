export const defaultRoom = "main";

export async function roomForbidden(signaling) {
  const url = new URL(signaling);
  url.protocol = url.protocol === "wss:" ? "https:" : "http:";
  try {
    const response = await fetch(url, { cache: "no-store", signal: AbortSignal.timeout(5000) });
    return response.status === 403;
  } catch {
    return false;
  }
}

export function roomDefaults(location, signalingOverride = null) {
  const hostname = location.hostname.replace(/\.$/, "");
  const loopback = hostname === "localhost" || hostname.endsWith(".localhost") ||
    /^127(?:\.\d+){3}$/.test(hostname) || hostname === "[::1]";
  const hosted = location.protocol === "https:" && !loopback;
  const originSignaling = location.origin.replace(/^http/, "ws");
  return {
    hosted,
    signaling: signalingOverride ?? originSignaling,
    originSignaling,
  };
}

function roomPinKey(origin, room) {
  return `spire-admin-pin:${origin}/${room}`;
}

export function savedRoomPin(origin, room) {
  return localStorage.getItem(roomPinKey(origin, room));
}

export function rememberRoomPin(origin, authority) {
  localStorage.setItem(roomPinKey(origin, authority.room), authority.publicHex);
}

export function roomSettings(signaling, room, ice, { hosted, originSignaling }, getInvite) {
  const url = new URL(signaling);
  if (!["ws:", "wss:"].includes(url.protocol) || url.username || url.password) {
    throw new Error("Use a ws:// or wss:// signaling URL");
  }
  url.pathname = `/rooms/${room}`;
  url.search = "";
  url.hash = "";
  const iceServers = ice.trim() ? JSON.parse(ice) : [];
  if (!Array.isArray(iceServers)) throw new Error("ICE servers must be a JSON array");
  return {
    url, getInvite,
    getIceServers: !ice.trim() && hosted ? hostedIceServers(url, originSignaling, getInvite) : async () => iceServers,
  };
}

function hostedIceServers(signaling, originSignaling = signaling.origin, getInvite) {
  const stun = [{ urls: "stun:stun.cloudflare.com:3478" }];
  if (signaling.protocol !== "wss:") return async () => stun;
  let cached;
  let pending;
  let retryAt = 0;
  return async () => {
    const now = performance.now();
    if (cached && now < cached.expiresAt - cached.ttl / 2) return cached.iceServers;
    if (now < retryAt) return stun;
    return pending ??= refresh(now).finally(() => { pending = undefined; });
  };

  async function refresh(now) {
    try {
      const url = new URL("/turn-credentials", signaling);
      url.protocol = "https:";
      const invite = await getInvite?.();
      if (invite) url.searchParams.set("invite", invite);
      const response = await fetch(url, { cache: "no-store", signal: AbortSignal.timeout(5000) });
      if (response.status === 403 && signaling.origin === originSignaling) return null;
      if (response.ok) {
        const { iceServers, ttl } = await response.json();
        if (Number.isSafeInteger(ttl) && ttl > 0 && Array.isArray(iceServers) &&
            iceServers.length && iceServers.every(validIceServer)) {
          cached = { iceServers, ttl: ttl * 1000, expiresAt: now + ttl * 1000 };
          return iceServers;
        }
      }
    } catch {
      // An unreachable TURN endpoint still permits direct ICE and STUN.
    }
    retryAt = performance.now() + 5000;
    return stun;
  }
}

function validIceServer(server) {
  const urls = [server?.urls].flat();
  return urls.length && urls.every((url) => typeof url === "string" && /^(stun|stuns|turn|turns):/.test(url)) &&
    (!urls.some((url) => /^turns?:/.test(url)) ||
      (typeof server.username === "string" && typeof server.credential === "string"));
}
