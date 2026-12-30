# Swarm (`swarm/`)

Browser-native P2P compute and RL swarm combining Elixir/OTP/Popcorn (`lib/`), browser Web Workers and ML trainers (`web/`), Svelte PWA (`ui/`), Cloudflare Worker signaling (`signaling/`), and Node observer/controller CLI (`cli/`). See [swarm/README.md](README.md) for setup, deploy, and verification commands.

## Module map

- `lib/spire_swarm/` — Authoritative OTP state & coordination (`application.ex`, `control.ex`, `session.ex`, `replica.ex`, `mesh.ex`, `peer.ex`, `peer_supervisor.ex`, `scheduler.ex`, `blob_coordinator.ex`, `protocol.ex`, `launch.ex`, `launch/`, `engine_version.ex`, `transport.ex`, `node_bridge.ex`).
- `web/` ([README](web/README.md)) — Web Workers, `spire_wasm` rollouts, recorded campaign episode frames and `SWC2` campaign checkpoints, Tactical WebGPU/CPU & Strategic CPU trainers, WebRTC/IndexedDB adapters, build/dev scripts, and Chrome E2E tests/benchmarks.
- `ui/` ([README](ui/README.md)) — Svelte 5 PWA (`src/`), Experiments, Run Inspector, Insights, Swarm workspace, and paired evaluation/training-behavior projections.
- `cli/` ([README](cli/README.md)) — `bin/spire` CLI, observer/controller daemons, offline `research` archive, durable `watches`/`events`, and local MCP server.
- `signaling/` ([README](signaling/README.md)) — Cloudflare Worker, SQLite `SignalingRoom` Durable Object, Ed25519 invites, and same-origin TURN.

## Cross-runtime entry points

| To trace | Start here | Follow the boundary to |
| --- | --- | --- |
| Rollout and replay | [`tactical_experience_worker.mjs`](web/tactical_experience_worker.mjs) and [`replay_worker.mjs`](web/replay_worker.mjs) | [`campaign_rollout.mjs`](web/campaign_rollout.mjs) builds rollout configs. [`rust_engine.mjs`](web/rust_engine.mjs) loads the generated bindings and calls `warmup_catalog`, `run_campaign`, and `playback_campaign` in the [Rust WASM facade](../sim/crates/spire_wasm/src/lib.rs). |
| Replica, launches and lifecycle | [`session.js`](ui/src/session.js) | [`control_vm.mjs`](web/control_vm.mjs) sends calls and casts to [`Control`](lib/spire_swarm/control.ex) or directly to named OTP processes such as [`Session`](lib/spire_swarm/session.ex). `apply_message` reaches [`Replica`](lib/spire_swarm/replica.ex). Follow `replica_changes` and `session_*` event producers back to the UI handler. |
| Mesh and compute slots | [`otp_mesh.mjs`](web/otp_mesh.mjs) and [`compute.js`](ui/src/compute.js) | `mesh_*` and `scheduler_*` requests enter `Control` and reach [`Mesh`](lib/spire_swarm/mesh.ex) and [`Scheduler`](lib/spire_swarm/scheduler.ex). For WebRTC data-channel callbacks, check the embedded browser driver in [`peer.ex`](lib/spire_swarm/peer.ex). |
| Native Node calls to OTP | [`otp_bridge.mjs`](web/otp_bridge.mjs) | [`NodeBridge`](lib/spire_swarm/node_bridge.ex) reads JSON lines and calls the same `Control` handlers. Browser events and I/O run through the Popcorn path above. |
| Tactical WebGPU training | [`train_worker.mjs`](web/train_worker.mjs) | [`tactical_gpu_program.mjs`](web/tactical_gpu_program.mjs) packs tensors and emits named commands with positional arguments. [`tactical_gpu.mjs`](web/tactical_gpu.mjs) binds buffers and dispatches those names as [WGSL entry points](web/tactical_gpu.wgsl). Match argument positions to `arg(i)` in the kernel. |

For a browser/OTP message, search its exact request or event name in the
linked producer and consumer first. Use the corresponding ExUnit module test
for OTP behavior, [`campaign_experience.test.mjs`](web/campaign_experience.test.mjs)
for the WASM recording contract, and
[`train_worker_webgpu_test.mjs`](web/train_worker_webgpu_test.mjs) for
shader, gradient, and Adam parity.

## Runtime ownership (OTP vs. JS)

- **Elixir/OTP/Popcorn (`swarm/lib/spire_swarm/`) is the default and authoritative home for coordination, orchestration, and domain state in `swarm/`.** Put protocol rules, replicated experiment state, peer/mesh lifecycles, work scheduling and leases, learner/job lifecycles, retries, backoff, timers, retention, and control state machines in OTP processes (`GenServer`, `Supervisor`/`DynamicSupervisor`, `Process.send_after`) behind mockable I/O behaviours (`SpireSwarm.Transport`, `Peer.Driver`, `Mesh.SignalingDriver`, `Scheduler.SlotDriver`) so behavior is verified natively in `mix test`.
- **Keep JavaScript (`swarm/ui/`, `swarm/web/`, `swarm/signaling/`, `swarm/cli/`) thin and restricted to what the browser or host platform genuinely requires:** Svelte UI rendering and projecting OTP-emitted state/events, direct browser/host I/O adapters (WebRTC, WebSocket, IndexedDB, WebCrypto signing, Service Worker, Worker plumbing, `Uint8Array` blob reassembly/hashing), numerical ML/WebGPU execution and Rust WASM invocation, and host-constrained edges (Cloudflare Worker signaling relay, Chrome pipe, POSIX locks/sockets, stdio MCP framing).
- **Do not duplicate or shadow OTP state or logic in JS.** Before adding a stateful map, timer, retry loop, queue, or validation rule in JS, stop and put it in Elixir/OTP instead, letting JS execute side effects and render projected state. When touching existing duplicated JS logic (e.g., mirrored replica state in `session.js` or validation in `protocol.mjs`), prefer moving ownership into OTP and deleting the JS copy rather than expanding it.

## Cross-swarm invariants

- **`engine_version` isolation (`lib/spire_swarm/engine_version.ex`):** Compile-time SHA-256 covers `sim/`, OTP control modules (`lib/spire_swarm/*.ex`), and browser compute/model/WASM assets from `web/asset_inventory.json`; it explicitly excludes `ui/` and `signaling/`. UI/signaling-only deploys must never bump `engine_version`; add browser assets to the inventory and OTP modules are discovered from `lib/spire_swarm/`.
- **Cross-origin isolation:** `SharedArrayBuffer` / Popcorn WASM workers require `Cross-Origin-Opener-Policy: same-origin` and `Cross-Origin-Embedder-Policy: require-corp` across `web/dev_server.mjs`, `ui/vite.config.js`, and `web/build_deploy.mjs` (`_headers`).
