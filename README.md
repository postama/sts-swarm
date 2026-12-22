# Slay the Spire: The Board Game — Simulator, AlphaZero RL & Browser Compute Swarm

A research and learning project for training an agent to play **Slay the Spire:
The Board Game** through deterministic simulation, structured mechanics
representations, pure-AlphaZero self-play, and peer-to-peer browser compute.

## Architecture

The repository is organized into three sibling packages with strict boundaries:

- **`rust/` — Deterministic simulator, features, and MCTS (`spire_core`, `spire_wasm`, `spire_nif`):**
  Complete solo board-game rules engine across all four characters (Ironclad,
  Silent, Defect, Watcher) and Ascension `0..13`, including bundled printed
  Acts I–III map layouts, Defect Orbs, row combat, Potions, Relics, Merchant,
  Events, structured mechanics, player-visible observations, deterministic
  single-step consequence previews, versioned worker checkpoints (`Spire.Codec`
  v1), and pure-AlphaZero MCTS. Compiles to `wasm32` (`spire_wasm`) for browser
  Web Workers and as a native Rustler NIF (`spire_nif`) for `ml/`.
- **[`ml/`](ml/README.md) — Unified 4-character Transformer + Pure AlphaZero & Strategic PPO (`:spire_ml`):**
  Shared Encode-Board-Once pre-RMSNorm Transformer over structured mechanics
  (no opaque card/relic ID memorization) with sparse action joins and pooled
  per-actor simulator deltas. Calls `spire_core` via `spire_nif` for rollouts
  and MCTS, and trains with `Nx`, `Axon`, `Polaris`, and `EXLA`.
- **[`swarm/`](swarm/README.md) — Browser-native P2P compute & learning swarm (`:spire_swarm`):**
  Pairs `spire_wasm` Web Workers (simulation, MCTS, and Float32 inference) with
  pure `Float32Array` autograd + Adam in Web Workers (`< 1e-4` CPU EXLA parity),
  Elixir/OTP/Popcorn (`:spire_swarm`), and a Svelte 5 PWA control plane over
  WebRTC DataChannels with a Cloudflare Workers + SQLite Durable Object
  signaling relay and same-origin TURN.

## Quick Start & Verification

### Simulator (`rust/`)

Requires Rust (with `wasm32-unknown-unknown` target and `wasm-pack` for browser builds):

```sh
cargo test --manifest-path rust/Cargo.toml -p spire_core
```

### Native ML Pipeline (`ml/`)

```sh
cd ml
MIX_OS_CONCURRENCY_LOCK=0 mix deps.get
MIX_OS_CONCURRENCY_LOCK=0 mix test
MIX_OS_CONCURRENCY_LOCK=0 mix format --check-formatted
```

### Browser Compute Swarm (`swarm/`)

Requires Elixir 1.19+ / OTP 29 (for Popcorn 1.0.2), Node.js 26, and Rust with
the `wasm32-unknown-unknown` target and `wasm-pack`.

```sh
cd swarm
MIX_OS_CONCURRENCY_LOCK=0 mix deps.get
MIX_OS_CONCURRENCY_LOCK=0 mix test
MIX_OS_CONCURRENCY_LOCK=0 mix format --check-formatted
npm ci --prefix ui
npm ci --prefix signaling
cargo fetch --manifest-path ../rust/Cargo.toml
node web/build_deploy.mjs
node --test signaling/*.test.mjs web/*.test.mjs ui/src/*.test.js
node web/dev_server.mjs --skip-build --port 8787
```

## Documentation

- [Project Specification](PROJECT_SPEC.md) — Durable design principles and architectural boundaries
- [ML Pipeline & Experiments](ml/README.md) — Encoder, `spire_nif`, native EXLA training, and [Tactical](ml/experiments/tactical-results.md) / [Strategic](ml/experiments/strategic-results.md) logs
- [Browser Compute Swarm](swarm/README.md) — P2P WebRTC protocol, Cloudflare deployment, Comparison Lab, Insights, and Roadmap
- [Catalog Evidence & Rulings](docs/catalog.md) and [Printed Component Audit](docs/printed-audit.md)
- [Worker Checkpoint Contract](docs/worker-checkpoints.md) — `Spire.Codec` v1 specification
- [Reference Assets & Licensing](assets/README.md)

## Disclaimer & License

This is an independent, non-commercial research and learning project and is not
affiliated with, endorsed by, or associated with Mega Crit Games or Contention
Games. *Slay the Spire* and *Slay the Spire: The Board Game* are trademarks and
intellectual property of their respective owners.

Project source code is released under the [MIT License](LICENSE). Third-party
reference localization files under `assets/board_game_mod/` retain their
upstream MIT license (see [assets/README.md](assets/README.md)).
