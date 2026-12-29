# Swarm Signaling & Cloudflare Deployment (`swarm/signaling/`)

Cloudflare Worker (`worker.js`) hosting the static PWA (with `COOP`/`COEP`
headers and an `engine_version`-keyed Service Worker cache) alongside the
hibernatable SQLite-backed `SignalingRoom` Durable Object (`room.mjs`) for peer
discovery and WebRTC SDP/ICE signaling, optional Ed25519 invites
(`invite.mjs`), and same-origin TURN (`turn.mjs`).

## Deploy to Cloudflare Workers

From `swarm/`:

```sh
node web/build_deploy.mjs
npx wrangler login
npx wrangler deploy --config signaling/wrangler.toml
```

The build writes `/engine-version.json` with the compiled simulator and browser
compute fingerprint. The PWA reads it at startup and boots the Popcorn control
VM from `/engine/<engine_version>/control_vm.mjs` with runtime assets under
`/engine/<engine_version>/out/`. Before pruning IndexedDB records or joining the
mesh, the browser verifies the VM's `status.engine_version`; compute peers also
check the fingerprint against their WASM runtime before claiming chunks. The
Service Worker caches pinned compute assets, including the Tactical WebGPU
shader, when requested and serves cached copies if the network fails.

The signaling relay announces engine changes across versions. Browsers verify
the deployment, finish and publish in-flight work, then reload and rejoin with
their previous local worker count. The Swarm view shows peers that are still
updating. A UI-only deploy keeps the existing workers running. Headless
observers and controllers expose the update in `spire swarm status` and remain
on their configured engine until restarted with the new engine pin.

## Private Swarm Access

In the admin browser, copy the 64-hex **Ed25519 public key** from **Settings**
and back up the admin keypair. Configure the public key in Cloudflare:

```sh
npx wrangler secret put ALLOWED_ADMIN_KEY --config signaling/wrangler.toml
```

For local Wrangler development, set `ALLOWED_ADMIN_KEY` in
`signaling/.dev.vars` using the same public key. Leave the variable unset to
keep room signaling and same-origin TURN open.

With the key configured, the Worker requires a signed invite for each room
upgrade and same-origin TURN request. Admin browsers sign their own tokens.
Use **Copy Worker Invite** to share a 30-day link for a room. Treat the link as
a bearer credential. The contributor browser saves it for that relay and room
and can reuse it on reload. After it expires, use a fresh link to reconnect.
Changing the configured key invalidates older links for subsequent requests.

## Automatic Same-Origin TURN

Create a TURN key under **Cloudflare Dashboard → Realtime → TURN Server**,
configure secrets, and redeploy:

```sh
npx wrangler secret put TURN_KEY_ID --config signaling/wrangler.toml
npx wrangler secret put TURN_KEY_API_TOKEN --config signaling/wrangler.toml
npx wrangler deploy --config signaling/wrangler.toml
```

`/turn-credentials` enforces same-origin requests (rejecting cross-origin
requests with HTTP 403), issues 24-hour credentials, and clients automatically
refresh credentials after 12 hours (falling back to Cloudflare STUN if
unavailable).
