# Simulator (`sim/`)

Workspace of `crates/spire_core` (deterministic rules, structured mechanics, features/tensors, MCTS, playback trace) and `crates/spire_wasm` (`#[wasm_bindgen]` browser facade embedding `data/board_game_catalog.json`).

## Layout

- `crates/spire_core/src/` — Rules & combat (`combat.rs`, `card_play.rs`, `resolver.rs`, `powers.rs`, `enemies.rs`, `mechanics.rs`, `consequence.rs`), full-run progression (`run.rs`, `run_map.rs`, `run_rewards.rs`, `run_event.rs`, `merchant.rs`, `neow.rs`), observations & encoding (`model_observation.rs`, `features.rs`, `run_features.rs`, `tensor.rs`, `nn.rs`), search & self-play (`search.rs`, `belief.rs`, `campaign_self_play.rs`, `runner.rs`, `trace.rs`, `analytics.rs`).
- `crates/spire_wasm/src/lib.rs` — `#[wasm_bindgen]` exports consumed by `swarm/web/`.
- `data/board_game_catalog.json` — Playable card, relic, potion, enemy, event, and map catalog (provenance tracked in `../docs/printed-audit.md`).

## Non-obvious invariants

- **Rust ↔ JS wire contract:** `features.rs`, `tensor.rs` (`STI2` token/entity/action/delta widths, `PAD=0`/`UNK=1`, vocab generation), and `nn.rs` (`SWC2` decode) are mirrored in `swarm/web/{tactical_schema,strategic_schema,strategic_vocabulary,playable_categories,experience_inputs,campaign_model}.mjs`. Changing an effect or encoding requires updating both sides and keeping deterministic Float32 parity.
- **Hidden-information boundary:** Public observations, single-step previews, and MCTS must never leak hidden draw order, RNG state, or future random outcomes.
- **Catalog provenance (`../docs/printed-audit.md`):** Verify catalog behavior against official printed rules/errata, add focused behavioral coverage, keep separate commits per shared behavior or catalog entity, and record audit status in `docs/printed-audit.md` rather than Rust comments. Report what was verified and any remaining limitations.
- **Offline WASM builds:** `swarm/web/build_deploy.mjs` runs `wasm-pack ... -- --offline`; after adding or bumping Cargo dependencies, run `cargo fetch --manifest-path sim/Cargo.toml`.

## Verification

- `cargo fmt --manifest-path sim/Cargo.toml --check`
- `cargo clippy --manifest-path sim/Cargo.toml --workspace --lib -- -A clippy::all -D warnings -D dead_code -D unused_imports`
- `cargo clippy --manifest-path sim/Cargo.toml --workspace --all-targets -- -A clippy::all -D warnings`
- `cargo test --manifest-path sim/Cargo.toml`
- `cargo check --manifest-path sim/Cargo.toml -p spire_wasm --target wasm32-unknown-unknown`
