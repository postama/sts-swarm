# Swarm (`swarm/`)

Browser-native P2P compute and RL swarm combining Elixir/OTP/Popcorn (`lib/`), browser Web Workers and ML trainers (`web/`), Svelte PWA (`ui/`), Cloudflare Worker signaling (`signaling/`), and Node observer/controller CLI (`cli/`). See [swarm/README.md](README.md) for setup, deploy, and verification commands.

## Module map

- `lib/spire_swarm/` — Authoritative OTP state & coordination (`application.ex`, `control.ex`, `session.ex`, `replica.ex`, `mesh.ex`, `peer.ex`, `peer_supervisor.ex`, `scheduler.ex`, `blob_coordinator.ex`, `protocol.ex`, `launch.ex`, `launch/`, `engine_version.ex`, `transport.ex`, `node_bridge.ex`).
- `web/` ([README](web/README.md)) — Web Workers, `spire_wasm` rollouts, recorded campaign episode frames and `SWC2` campaign checkpoints, Tactical WebGPU/CPU & Strategic CPU trainers, WebRTC/IndexedDB adapters, build/dev scripts, and Chrome E2E tests/benchmarks.
- `ui/` ([README](ui/README.md)) — Svelte 5 PWA (`src/`), Experiments, Run Inspector, Insights, Swarm workspace, and paired evaluation/training-behavior projections.
- `cli/` ([README](cli/README.md)) — `bin/spire` CLI, observer/controller daemons, offline `research` archive, durable `watches`/`events`, and local MCP server.
- `signaling/` ([README](signaling/README.md)) — Cloudflare Worker, SQLite `SignalingRoom` Durable Object, Ed25519 invites, and same-origin TURN.

## Runtime ownership (OTP vs. JS)

- **Elixir/OTP/Popcorn (`swarm/lib/spire_swarm/`) is the default and authoritative home for coordination, orchestration, and domain state in `swarm/`.** Put protocol rules, replicated experiment state, peer/mesh lifecycles, work scheduling and leases, learner/job lifecycles, retries, backoff, timers, retention, and control state machines in OTP processes (`GenServer`, `Supervisor`/`DynamicSupervisor`, `Process.send_after`) behind mockable I/O behaviours (`SpireSwarm.Transport`, `Peer.Driver`, `Mesh.SignalingDriver`, `Scheduler.SlotDriver`) so behavior is verified natively in `mix test`.
- **Keep JavaScript (`swarm/ui/`, `swarm/web/`, `swarm/signaling/`, `swarm/cli/`) thin and restricted to what the browser or host platform genuinely requires:** Svelte UI rendering and projecting OTP-emitted state/events, direct browser/host I/O adapters (WebRTC, WebSocket, IndexedDB, WebCrypto signing, Service Worker, Worker plumbing, `Uint8Array` blob reassembly/hashing), numerical ML/WebGPU execution and Rust WASM invocation, and host-constrained edges (Cloudflare Worker signaling relay, Chrome pipe, POSIX locks/sockets, stdio MCP framing).
- **Do not duplicate or shadow OTP state or logic in JS.** Before adding a stateful map, timer, retry loop, queue, or validation rule in JS, stop and put it in Elixir/OTP instead, letting JS execute side effects and render projected state. When touching existing duplicated JS logic (e.g., mirrored replica state in `session.js` or validation in `protocol.mjs`), prefer moving ownership into OTP and deleting the JS copy rather than expanding it.

## Cross-swarm invariants

- **`engine_version` isolation (`lib/spire_swarm/engine_version.ex`):** Compile-time SHA-256 covers `sim/`, OTP control modules (`lib/spire_swarm/*.ex`), and browser compute/model/WASM assets from `web/asset_inventory.json`; it explicitly excludes `ui/` and `signaling/`. UI/signaling-only deploys must never bump `engine_version`; add browser assets to the inventory and OTP modules are discovered from `lib/spire_swarm/`.
- **Cross-origin isolation:** `SharedArrayBuffer` / Popcorn WASM workers require `Cross-Origin-Opener-Policy: same-origin` and `Cross-Origin-Embedder-Policy: require-corp` across `web/dev_server.mjs`, `ui/vite.config.js`, and `web/build_deploy.mjs` (`_headers`).
