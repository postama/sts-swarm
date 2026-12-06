import { allowInvite } from "./invite.mjs";

const ttl = 86_400;

export async function handleTurnCredentials(request, env, fetchCredentials = fetch) {
  const headers = { "Cache-Control": "no-store", "Cross-Origin-Resource-Policy": "same-origin" };
  const url = new URL(request.url);
  const origin = request.headers.get("Origin");
  const sameOrigin = origin === null
    ? request.headers.get("Sec-Fetch-Site") === "same-origin"
    : origin === url.origin;
  if (!sameOrigin || !await allowInvite(url, env.ALLOWED_ADMIN_KEY)) {
    return new Response("Forbidden", { status: 403, headers });
  }
  if (request.method !== "GET") return new Response("Method not allowed", { status: 405, headers });
  if (!env.TURN_KEY_ID || !env.TURN_KEY_API_TOKEN) {
    return new Response("TURN unavailable", { status: 501, headers });
  }

  const key = encodeURIComponent(env.TURN_KEY_ID);
  try {
    const response = await fetchCredentials(
      `https://rtc.live.cloudflare.com/v1/turn/keys/${key}/credentials/generate-ice-servers`,
      {
        method: "POST",
        headers: { Authorization: `Bearer ${env.TURN_KEY_API_TOKEN}`, "Content-Type": "application/json" },
        body: JSON.stringify({ ttl }),
        signal: AbortSignal.timeout(4000),
        redirect: "manual",
      },
    );
    if (response.ok) {
      const { iceServers } = await response.json();
      if (Array.isArray(iceServers) && iceServers.length) {
        return Response.json({ iceServers, ttl }, { headers });
      }
    }
  } catch {
    // The client can still use direct ICE and STUN if the provider is unavailable.
  }
  return new Response("TURN credentials unavailable", { status: 502, headers });
}
