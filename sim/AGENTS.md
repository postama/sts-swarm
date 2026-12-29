# Simulator (`sim/`)

Workspace of `crates/spire_core` (deterministic rules, structured mechanics, features/tensors, MCTS, playback trace) and `crates/spire_wasm` (`#[wasm_bindgen]` browser facade embedding `data/board_game_catalog.json`).

## Layout

- `crates/spire_core/src/` — Rules & combat (`combat.rs`, `card_play.rs`, `resolver.rs`, `powers.rs`, `enemies.rs`, `mechanics.rs`, `consequence.rs`), full-run progression (`run.rs`, `run_map.rs`, `run_rewards.rs`, `run_event.rs`, `merchant.rs`, `neow.rs`), observations & encoding (`model_observation.rs`, `features.rs`, `run_features.rs`, `tensor.rs`, `nn.rs`), search & self-play (`search.rs`, `belief.rs`, `campaign_self_play.rs`, `runner.rs`, `trace.rs`, `analytics.rs`).
- `crates/spire_core/src/bin/` — Native operator entrypoints, including `strategic_forks.rs` for paired campaign fork evaluation.
- `crates/spire_wasm/src/lib.rs` — `#[wasm_bindgen]` exports consumed by `swarm/web/`.
- `data/board_game_catalog.json` — Playable card, relic, potion, enemy, event, and map catalog (provenance tracked in `../docs/printed-audit.md`).

## Non-obvious invariants

- **Rust ↔ JS wire contracts:** `experience.rs` records compact campaign episode frames (`[board, actor_slots, candidates]`) with a shared per-episode mechanics-token dictionary. Feature and tensor parity across `features.rs`, `run_features.rs`, and `tensor.rs` defines token/entity/action/delta widths, `PAD=0`/`UNK=1`, and vocabulary generation from the compile-time embedded `swarm/web/vocabulary.json`; `swarm/web/vocabulary.mjs` supplies the matching ordered vocabulary to `tactical_schema.mjs`, `strategic_schema.mjs`, and `experience_inputs.mjs`. `SWC2` campaign model bundles contain Strategic and Tactical `STW2` weights/Adam state, decoded in `nn.rs` and encoded/decoded in `swarm/web/campaign_model.mjs` and `browser_model.mjs`. Keep both boundaries and deterministic Float32 parity aligned when changing effects or encodings.
- **Hidden-information boundary:** Public observations, single-step previews, and MCTS must never leak hidden draw order, RNG state, or future random outcomes.
- **Catalog provenance (`../docs/printed-audit.md`):** Verify catalog behavior against official printed rules/errata, add focused behavioral coverage, keep separate commits per shared behavior or catalog entity, and record audit status in `docs/printed-audit.md` rather than Rust comments. Report what was verified and any remaining limitations.
- **Offline WASM builds:** `swarm/web/build_deploy.mjs` runs `wasm-pack ... -- --offline`; after adding or bumping Cargo dependencies, run `cargo fetch --manifest-path sim/Cargo.toml`.

## Verification

- `cargo fmt --manifest-path sim/Cargo.toml --check`
- `cargo clippy --manifest-path sim/Cargo.toml --workspace --lib -- -A clippy::all -D warnings -D dead_code -D unused_imports`
- `cargo clippy --manifest-path sim/Cargo.toml --workspace --all-targets -- -A clippy::all -D warnings`
- `cargo test --manifest-path sim/Cargo.toml`
- After building `swarm/web/rust_wasm`, run `cargo test --manifest-path sim/Cargo.toml -p spire_wasm` for native/WASM recording parity.
- `cargo check --manifest-path sim/Cargo.toml -p spire_wasm --target wasm32-unknown-unknown`
