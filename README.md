# Slay the Spire: The Board Game — Simulator, AlphaZero RL & Browser Compute Swarm

A research and learning project for training an agent to play **Slay the Spire:
The Board Game** through deterministic simulation, structured mechanics
representations, self-play, and peer-to-peer browser compute.

## Design Principles

- **Scope:** Standard solo board-game catalog, combat, and full-run decisions
  across all four characters (Ironclad, Silent, Defect, Watcher), Acts I–III,
  and Ascension `0..13`. Quick Start, Daily Climb, and Custom Runs are out of
  scope.
- **Structured mechanics over opaque IDs:** Describe cards, relics, potions,
  powers, and enemies through shared structured mechanics (effects, targets,
  resources, conditions, timing, durations, probabilities) and typed normalized
  quantities rather than opaque entity IDs or pretrained LLM embeddings. Keep
  reusable effect resolution over per-card name dispatch.
- **Simulator-computed single-step consequences:** The deterministic simulator
  is authoritative for legal actions, exact transitions, and single-step
  consequence previews (effective damage, Block consumed, HP changes, immediate
  survival/defeat), derived from the same rules so features and execution
  cannot diverge. Focus neural capacity on strategy, multi-turn synergies,
  hidden information, deck construction, and long-horizon value.
- **Hidden-information boundary & reproducibility:** Support independent state
  clones, controlled RNG, reproducible replays, and coupled counterfactuals.
  Public observations, features, and MCTS must never leak hidden draw order,
  RNG state, or future random outcomes.
- **Unified multi-character models & co-training:** Train a single unified
  checkpoint across all characters (no per-character forks or adapters) so
  playstyle emerges from encoded mechanics and prepares for future 2–4 player
  co-op. Tactical (combat policy/value-guided MCTS with uniform fresh priors,
  root Dirichlet noise in self-play, highest-visit selection in eval) and
  Strategic (run-level PPO-Clip + undiscounted GAE) use the same
  encode-board-once pre-RMSNorm Transformer architecture with independent
  weights and vocabularies and the experiment's shared configured
  `(width, layers, heads)` architecture (default width 16, 1 layer, 2 heads,
  and learning rate 0.003), co-trained in closed-loop full-run
  self-play. Inference (`spire_wasm`) and CPU training use deterministic
  Float32; Tactical training also supports hardware WebGPU.
- **Evaluation discipline:** Keep exploratory training rollups and paired
  held-out evaluations separate; compare compatible rounds over the same seed
  and character population. Distinguish correctness/plumbing tests from playing
  strength, and report counts, distinct seeds, and coverage for replay analysis.
- **Content fidelity:** Official written board-game rules, errata, and
  clarifications are the source of truth; imported text and images are
  reference assets only. Record provenance and rulings in
  [docs/printed-audit.md](docs/printed-audit.md).

## Architecture

The repository is organized into two sibling packages with two Rust ↔ JS wire
contracts: recorded campaign episode frames with a shared per-episode
mechanics-token dictionary, and `SWC2` campaign model checkpoints:

- **[`sim/`](sim/AGENTS.md) — Deterministic simulator, features, and MCTS (`spire_core`, `spire_wasm`):**
  Complete solo board-game rules engine across all four characters and
  Ascension `0..13`, including bundled printed Acts I–III map layouts, Defect
  Orbs, row combat, Potions, Relics, Merchant, Events, structured mechanics,
  player-visible observations, deterministic single-step consequence previews,
  and MCTS. Compiles to `wasm32` (`spire_wasm`) for browser Web Workers.
- **[`swarm/`](swarm/README.md) — Browser-native P2P compute & learning swarm (`:spire_swarm`):**
  Pairs `spire_wasm` Web Workers (simulation, MCTS, and Float32 inference) with
  Transformer training in Web Workers (hardware WebGPU or CPU for Tactical; CPU
  for Strategic). Elixir/OTP/Popcorn coordinates peers and work over WebRTC
  DataChannels. The Svelte PWA uses a Cloudflare Workers and SQLite Durable
  Object signaling relay with same-origin TURN.

## Quick Start & Verification

### Simulator (`sim/`)

Requires Rust (with `wasm32-unknown-unknown` target and `wasm-pack` for browser builds):

```sh
cargo test --manifest-path sim/Cargo.toml -p spire_core
```

After building `swarm/web/rust_wasm`, run
`cargo test --manifest-path sim/Cargo.toml -p spire_wasm` to verify native/WASM
campaign recording parity.

### Browser Compute Swarm (`swarm/`)

Requires Elixir 1.19+ / OTP 29 (for Popcorn 1.0.2), Node.js 26, and Rust with
the `wasm32-unknown-unknown` target and `wasm-pack`.

Enable the repository pre-commit checks with `git config core.hooksPath .githooks`.

```sh
cd swarm
mix deps.get
mix test
mix format --check-formatted
mix spire_swarm.dead_code
npm ci
npm ci --prefix ui
npm ci --prefix signaling
npm run knip
npm run knip:prod
cargo fetch --manifest-path ../sim/Cargo.toml
node web/build_deploy.mjs
node --test signaling/*.test.mjs web/*.test.mjs ui/src/*.test.js cli/*.test.mjs
node web/dev_server.mjs --skip-build --port 8787
```

## Documentation

- [Browser Compute Swarm](swarm/README.md) — Setup, deployment, verification, and links to module READMEs (`cli/`, `web/`, `ui/`, `signaling/`)
- [Printed Component Audit & Rules Rulings](docs/printed-audit.md)
- [Reference Assets & Licensing](assets/README.md)

## Disclaimer & License

This is an independent, non-commercial research and learning project and is not
affiliated with, endorsed by, or associated with Mega Crit Games or Contention
Games. *Slay the Spire* and *Slay the Spire: The Board Game* are trademarks and
intellectual property of their respective owners.

Project source code is released under the [MIT License](LICENSE). Third-party
reference localization files under `assets/board_game_mod/` retain their
upstream MIT license (see [assets/README.md](assets/README.md)).
