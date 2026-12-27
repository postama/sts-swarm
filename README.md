# Slay the Spire: The Board Game — Simulator, AlphaZero RL & Browser Compute Swarm

A research and learning project for training an agent to play **Slay the Spire:
The Board Game** through deterministic simulation, structured mechanics
representations, pure-AlphaZero self-play, and peer-to-peer browser compute.

## Architecture

The repository is organized into two sibling packages with strict boundaries:

- **`sim/` — Deterministic simulator, features, and MCTS (`spire_core`, `spire_wasm`):**
  Complete solo board-game rules engine across all four characters (Ironclad,
  Silent, Defect, Watcher) and Ascension `0..13`, including bundled printed
  Acts I–III map layouts, Defect Orbs, row combat, Potions, Relics, Merchant,
  Events, structured mechanics, player-visible observations, deterministic
  single-step consequence previews, versioned worker checkpoints (`Spire.Codec`
  v1), and pure-AlphaZero MCTS. Compiles to `wasm32` (`spire_wasm`) for browser
  Web Workers.
- **[`swarm/`](swarm/README.md) — Browser-native P2P compute & learning swarm (`:spire_swarm`):**
  Pairs `spire_wasm` Web Workers (simulation, MCTS, and Float32 inference) with
  Transformer training in Web Workers. Tactical uses hardware WebGPU or the
  CPU trainer, and Strategic uses the CPU trainer. Elixir/OTP/Popcorn coordinates
  peers and work over WebRTC DataChannels. The Svelte PWA uses a Cloudflare Workers and
  SQLite Durable Object signaling relay with same-origin TURN.

## Quick Start & Verification

### Simulator (`sim/`)

Requires Rust (with `wasm32-unknown-unknown` target and `wasm-pack` for browser builds):

```sh
cargo test --manifest-path sim/Cargo.toml -p spire_core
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
cargo fetch --manifest-path ../sim/Cargo.toml
node web/build_deploy.mjs
node --test signaling/*.test.mjs web/*.test.mjs ui/src/*.test.js
node web/dev_server.mjs --skip-build --port 8787
```

## Documentation

- [Project Specification](PROJECT_SPEC.md) — Durable design principles and architectural boundaries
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
