# Spire Swarm

A 100% browser-native, peer-to-peer compute and reinforcement-learning swarm.
Browsers run the deterministic Rust simulator (`spire_wasm`) in Web Workers,
train Tactical (combat MCTS, WebGPU or CPU) and Strategic (full-run PPO-Clip +
GAE, CPU) models in Web Workers, exchange manifests, chunks, models, and
experience blobs over WebRTC DataChannels with IndexedDB persistence, and
coordinate via Elixir/OTP/Popcorn (`:spire_swarm`).

## Module Documentation

- **[`web/README.md`](web/README.md)** — Web Workers, `spire_wasm` campaign rollouts,
  WebRTC/IndexedDB protocol, `engine_version` isolation, recorded campaign
  episode frames, `SWC2` campaign checkpoints,
  WebGPU/CPU training, distributed gradient offload, benchmarks, and
  alternatives set aside.
- **[`ui/README.md`](ui/README.md)** — Svelte 5 PWA views (Experiments, Run
  Inspector, Insights, Swarm, Settings), Swarm readouts, replay snapshots,
  training behavior metrics, and paired evaluation methodology.
- **[`cli/README.md`](cli/README.md)** — Headless observer/controller daemons,
  `swarm/bin/spire` CLI, read-only reports, launch preview, bounded controller
  launches, offline `research` archive, `watches`/`events`, local MCP server,
  and review fixtures.
- **[`signaling/README.md`](signaling/README.md)** — Cloudflare Workers +
  SQLite `SignalingRoom` Durable Object deploy, engine-update announcements,
  private swarm invites (`ALLOWED_ADMIN_KEY`), and same-origin TURN.
- **[`MONITORING.md`](MONITORING.md)** — Repeatable monitoring, recording
  diagnostics, and physical-device verification.
- **[`AGENTS.md`](AGENTS.md)** — OTP-vs-JS ownership, `engine_version`
  boundary, and module map.

## Toolchain & Local Development

Requires Rust (with `wasm32-unknown-unknown` target and `wasm-pack`), Elixir
1.19+ / OTP 29 (locked to Popcorn `1.0.2`), and Node.js 26. On a clean
checkout, populate the Cargo dependency cache (`cargo fetch --manifest-path sim/Cargo.toml`)
before running `build_deploy.mjs` (which builds `spire_wasm` with `--offline`).

Run from `swarm/`:

```sh
mix deps.get
npm ci
npm ci --prefix ui
npm ci --prefix signaling
npm run knip
npm run knip:prod
node web/build_deploy.mjs
node web/dev_server.mjs --skip-build --port 8787
```

Open the printed URL for full local WebRTC testing. For UI hot reload, keep
that server running and run `npm run dev --prefix ui` in another terminal.
Cross-origin isolation headers (`COOP: same-origin`, `COEP: require-corp`) are
required for `SharedArrayBuffer` / Popcorn WASM workers.

After building, run `node web/replica_projection_test.mjs --headless --skip-build`
to verify catch-up, duplicate delivery, reissue, and IndexedDB recovery in Chrome.

## Deploy to Cloudflare Workers

From `swarm/`:

```sh
node web/build_deploy.mjs
npx wrangler login
npx wrangler deploy --config signaling/wrangler.toml
```

See [signaling/README.md](signaling/README.md) for engine-update rollouts,
private swarm invites (`ALLOWED_ADMIN_KEY`), and automatic same-origin TURN.

## Verification

Run from `swarm/` (headless suites require local Chrome or Chromium; set
`CHROME_BIN` or pass `--chrome PATH` if not in the default macOS/PATH location):

```sh
node web/build_deploy.mjs
cargo test --manifest-path ../sim/Cargo.toml -p spire_wasm
npm ci
npm ci --prefix ui
npm ci --prefix signaling
npm run knip
npm run knip:prod
mix test
mix format --check-formatted
mix spire_swarm.dead_code
node --test signaling/*.test.mjs web/*.test.mjs ui/src/*.test.js cli/*.test.mjs
node web/observer_test.mjs --headless --skip-build
node web/observer_daemon_test.mjs --headless --skip-build
node web/paired_report_test.mjs --headless --skip-build
node web/report_cli_test.mjs --headless --skip-build
node web/behavior_cli_test.mjs --headless --skip-build
node web/replay_cli_test.mjs --headless --skip-build
node web/research_cli_test.mjs --headless --skip-build
node web/preview_cli_test.mjs --headless --skip-build
node web/ownership_fixture_test.mjs --headless --skip-build
node web/controller_launch_test.mjs --headless --skip-build
node web/controller_lifecycle_test.mjs --headless --skip-build
node web/learner_recovery_test.mjs --headless --skip-build
node web/distributed_gradient_test.mjs --headless --skip-build
node web/mcp_cli_parity_test.mjs --headless --skip-build
node web/watch_decision_test.mjs --headless --skip-build
node web/control_test.mjs --headless --skip-build
node web/swarm_workspace_test.mjs --headless --skip-build
node web/resilience_test.mjs --headless --skip-build
node web/mesh_endurance_test.mjs --headless
node web/compute_endurance_test.mjs --headless --skip-build
node web/campaign_learn_test.mjs --headless --skip-build
node web/train_worker_webgpu_test.mjs --headless --skip-build
```

The Tactical WebGPU integration test requires a hardware WebGPU adapter.
Set `SWARM_WORKSPACE_ARTIFACTS` to capture desktop, tablet, and phone views of
a live campaign with independent contributors.

## Future Roadmap

- **Cooperative Multiplayer (2–4 Players):** Extend the simulator, unified
  parameter-shared models, and swarm self-play/inspector to cooperative 2–4
  player board-game runs.
- **Cross-browser determinism:** Compare canonical experience and transport
  hashes for repeated self-play across browser engines.
