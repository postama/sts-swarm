# Local Tactical and Strategic Training

This sibling Elixir package (`:spire_ml`) trains unified 4-character Tactical
combat (Pure AlphaZero MCTS) and Strategic campaign (PPO-Clip + undiscounted
GAE) models for the `:spire` board-game simulator. It uses `Nx`, `Axon`, and
`Polaris` with `Nx.BinaryBackend` for tests and `EXLA` CPU compilation for
accelerated experiments.

## Tactical Combat Self-Play (Pure AlphaZero MCTS)

Run from `ml/` (defaults to `MIX_ENV=accelerated`, `experiments/tactical.v4.json`,
and `artifacts/`):

```sh
MIX_OS_CONCURRENCY_LOCK=0 mix spire.tactical --manifest experiments/tactical.v4.json
```

- **Pure AlphaZero search:** Zero-initialized policy logits, seeded root
  Dirichlet noise during self-play, visit-count sampling during training, and
  highest-visit selection with noise disabled during evaluation (zero search
  heuristics or random rollouts).
- **Hidden-information belief sampling:** Infers hidden draw membership from the
  public physical deck and visible zones, preserves the known top prefix, and
  resamples concealed order and gameplay RNG per simulation. Only public
  observations and single-step consequence previews reach the model.
- **Re-evaluation:** Pass `--checkpoint CHECKPOINT_SHA256` (optionally with
  `--suite lethal`, `--suite tradeoff`, or `--suite act_one`) to compare
  Random, Greedy, Initialized, and Trained policies across paired seeds.
- See [tactical-results.md](experiments/tactical-results.md).

## Strategic Campaign Co-Training (PPO-Clip + GAE)

Run from `ml/` (defaults to `MIX_ENV=accelerated` and `experiments/strategic.v4.json`):

```sh
MIX_OS_CONCURRENCY_LOCK=0 mix spire.strategic
MIX_OS_CONCURRENCY_LOCK=0 mix spire.strategic --smoke
MIX_OS_CONCURRENCY_LOCK=0 mix spire.strategic --manifest MANIFEST_PATH \
  --strategic-checkpoint STRATEGIC_SHA256 --tactical-checkpoint TACTICAL_SHA256
```

- Deals Acts I–III from the bundled printed board layouts (`"maps": "board_game"`),
  advancing through Act III and supporting optional `"act_four_unlocked"`.
- **Strategic RL:** Causal reward-to-go targets (crediting only floors settled
  and bosses cleared after each decision), undiscounted GAE (`γ = 1.0, λ = 0.95`),
  PPO-Clip (`ε = 0.2`, importance ratio capped at `10`), global L2 gradient norm
  clipping (`maxNorm = 5.0`), and strictly on-policy Strategic replay
  (`strategic_replay_rounds: 1`) while Tactical retains a multi-round replay
  window (`replay_rounds: 3`).
- Supports resuming either or both checkpoints (continuing parameters, Adam
  state, and vocabulary indices). Truncated runs still contribute completed
  combat encounters to Tactical training.
- See [strategic-results.md](experiments/strategic-results.md).

## Shared Encode-Board-Once Representation

Both Tactical (`SpireTactical.Features`) and Strategic (`SpireTactical.RunFeatures`)
encode each public board once with a pre-RMSNorm Transformer over structured
mechanics. A dedicated value head reads the board directly, and the policy head
combines board representations with sparse action joins and pooled per-actor
simulator deltas.

| Input | Shape | Meaning |
| --- | --- | --- |
| `entity_fields`, `entity_mask` | `[B,E,28]`, `[B,E]` | Public board entities and valid slots |
| `tokens`, `token_numbers`, `token_owners` | `[T,3]`, `[T,21]`, `[T,1]` | Shared mechanics tokens and their pooling groups |
| `entity_owners`, `action_owners` | `[B,E]`, `[B,A]` | Mechanics group for each entity and legal action |
| `actor_entity_idx`, `actor_mask` | `[B,M]`, `[B,M]` | Board slots for the actors referenced by previews |
| `action_scalars`, `action_joins` | `[B,A,24]`, `[B,A,E,3]` | Action quantities and source, target, and route weights |
| `actor_deltas`, `actor_affected` | `[B,A,M,22]`, `[B,A,M]` | Simulator-preview quantities for affected actors |
| `legal_mask` | `[B,A]` | Live action slots |

The vocabulary covers mechanic categories and fields across all four characters
and Ascension `0..13` (`0` = padding, `1` = unknown), with fixed magnitude
scales. Identical mechanics token groups share pooled segments within a batch.
`SpireML.Scenario.build(recipe, seed)` (and `Scenario.prepare/1`) provide
deterministic seeded scenario setup.

## Parity Fixture Export

Export ordered Float32 weights, schema provenance, and CPU EXLA forward/gradient/Adam
parity fixtures for browser verification:

```sh
MIX_OS_CONCURRENCY_LOCK=0 mix spire.export --checkpoint CHECKPOINT_SHA256 --out DIR
MIX_OS_CONCURRENCY_LOCK=0 mix spire.export_strategic --checkpoint CHECKPOINT_SHA256 --out DIR
```

Each bundle writes `schema.json`, `weights.bin`, and `parity_fixtures.json`
under a SHA-256 content-addressed directory. Both `ml/portable/` and
`swarm/portable/` are shared between native Elixir and Popcorn WASM.
