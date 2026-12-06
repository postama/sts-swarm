# Slay the Spire: The Board Game — Simulator, AlphaZero RL & Browser Compute Swarm

A research and learning project for training an agent to play **Slay the Spire:
The Board Game** through deterministic simulation, structured mechanics
representations, pure-AlphaZero self-play, and peer-to-peer browser compute.

## Architecture

The repository is organized into three sibling packages with strict boundaries:

- **[`elixir/`](elixir/README.md) — Zero-dependency deterministic simulator (`:spire`):**
  Complete solo board-game rules engine across all four characters (Ironclad,
  Silent, Defect, Watcher) and Ascension `0..13`, including bundled printed
  Acts I–III map layouts, Defect Orbs, row combat, Potions, Relics, Merchant,
  Events, structured mechanics, player-visible observations (`Spire.ModelObservation`),
  deterministic single-step consequence previews (`Spire.Consequence`), and
  versioned worker checkpoints (`Spire.Codec`).
- **[`ml/`](ml/README.md) — Unified 4-character Transformer + Pure AlphaZero & Strategic PPO (`:spire_ml`):**
  Shared Encode-Board-Once pre-RMSNorm Transformer over structured mechanics
  (no opaque card/relic ID memorization) with sparse action joins and pooled
  per-actor simulator deltas. Pairs pure-AlphaZero combat MCTS (zero search
  heuristics, zero-initialized policy logits, root Dirichlet noise, visit
  sampling) with Strategic PPO-Clip (`ε = 0.2`) and undiscounted GAE
  (`γ = 1.0, λ = 0.95`) for closed-loop full-run co-training.
- **[`swarm/`](swarm/README.md) — 100% browser-native P2P compute & learning swarm (`:spire_swarm`):**
  Compiles `:spire` and the portable search/encoder to WebAssembly via
  Popcorn 1.0, connects browsers directly over WebRTC DataChannels (with a
  minimal Cloudflare Workers + SQLite Durable Object signaling relay and
  same-origin TURN), and runs pure `Float32Array` autograd + Adam directly in
  Web Workers (`< 1e-4` CPU EXLA parity). Includes a zero-WASM Svelte 5 PWA
  control plane with Ed25519 signed admin commands, strict `engine_version`
  isolation, a Multi-Experiment Comparison Lab, a multi-character Trends
  dashboard, and an instant streaming Run Inspector.

## Quick Start & Verification

### Simulator (`elixir/`)

Requires Elixir 1.18+ and OTP 27+ (zero third-party dependencies):

```sh
cd elixir
mix test
mix format --check-formatted
```

### Native ML Pipeline (`ml/`)

```sh
cd ml
MIX_OS_CONCURRENCY_LOCK=0 mix deps.get
MIX_OS_CONCURRENCY_LOCK=0 mix test
MIX_OS_CONCURRENCY_LOCK=0 mix format --check-formatted
```

### Browser Compute Swarm (`swarm/`)

Requires Elixir 1.19+ / OTP 29 (for Popcorn 1.0.2) and Node.js 22.12+:

```sh
cd swarm
MIX_OS_CONCURRENCY_LOCK=0 mix deps.get
MIX_OS_CONCURRENCY_LOCK=0 mix test
MIX_OS_CONCURRENCY_LOCK=0 mix format --check-formatted
npm ci --prefix ui
npm ci --prefix signaling
node --test signaling/*.test.mjs web/*.test.mjs ui/src/*.test.js
node web/build_deploy.mjs
node web/dev_server.mjs --skip-build --port 8787
```

## Documentation

- [Project Specification](PROJECT_SPEC.md) — Durable design principles and architectural boundaries
- [Elixir Simulator & API](elixir/README.md) — Rules engine, public observations, and consequence previews
- [ML Pipeline & Experiments](ml/README.md) — Encoder, native EXLA training, and [Tactical](ml/experiments/tactical-results.md) / [Strategic](ml/experiments/strategic-results.md) logs
- [Browser Compute Swarm](swarm/README.md) — P2P WebRTC protocol, Cloudflare deployment, Comparison Lab, Trends, and Roadmap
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
