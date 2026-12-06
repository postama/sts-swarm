# Local Tactical and Strategic training

This Elixir project trains Tactical combat and Strategic campaign models for
the board-game simulator. It uses Nx 1.0.0, Axon 0.9.0, and Polaris 0.2.0,
with `Nx.BinaryBackend` for tests and EXLA 1.0.0 CPU compilation for the
accelerated experiments. The simulator is a path dependency.

## Scenario recipes

`SpireML.Scenario.build(recipe, seed)` returns a seeded combat or run and an
independent action-sampling RNG. Call `Scenario.prepare/1` once to reuse a recipe
across seeds.

Run recipes deal the bundled printed Act I–III layouts by default or with
`"maps": "board_game"`. An explicit `"acts"` recipe supplies one map per Act
with fixed room kinds. Run recipes also accept `"act_four_unlocked"`.

## Encoding

| Input | Shape | Meaning |
| --- | --- | --- |
| `entity_fields`, `entity_mask` | `[B,E,28]`, `[B,E]` | Public board entities and valid slots |
| `tokens`, `token_numbers`, `token_owners` | `[T,3]`, `[T,21]`, `[T,1]` | Shared mechanics tokens and their pooling groups |
| `entity_owners`, `action_owners` | `[B,E]`, `[B,A]` | Mechanics group for each entity and legal action |
| `actor_entity_idx`, `actor_mask` | `[B,M]`, `[B,M]` | Board slots for the actors referenced by previews |
| `action_scalars`, `action_joins` | `[B,A,24]`, `[B,A,E,3]` | Action quantities and source, target, and route weights |
| `actor_deltas`, `actor_affected` | `[B,A,M,22]`, `[B,A,M]` | Simulator-preview quantities for affected actors |
| `legal_mask` | `[B,A]` | Live action slots |

The encoder uses public references for joins and drops them from model inputs.
The training vocabulary consists of mechanic categories and fields, with a
reserved category for unseen values. Fixed scales preserve magnitude beyond
the training range. The schema covers the experiment's combat projection.
Within it the tokens encode selected combat mechanics and public context, such
as cost, effect order, targeting, triggers, enemy intent and installed powers.
The experiment deliberately excludes run-only fields and arbitrary catalog
metadata. Packing lets the encoder carry variable token counts without
allocating padded effect slots for every entity. Batch sizes are rounded up
to a small number of compilation shapes. Entities with identical mechanics
tokens share a pooled segment within the batch. Padding tokens reduce into a
discarded segment and padded entities are masked.

The native model pools mechanics over each entity and action. A pre-RMSNorm
Transformer encodes each board once. A dedicated value head reads the board,
and the policy head also reads action incidence and pooled actor deltas.

## Tactical combat self-play

Run the seeded EXLA CPU experiment from this directory.

```sh
MIX_OS_CONCURRENCY_LOCK=0 mix spire.tactical --manifest experiments/tactical.v4.json
```

The task uses the accelerated Mix environment by default. It accepts
`--manifest` and `--root`, which default to `experiments/tactical.v4.json`
and `artifacts/`. The manifest pins independent training and evaluation seed
ranges, the search budget, and the optimizer settings. Round 1 searches with a fresh
policy/value network and a vocabulary built from the opening training frames.
Subsequent rounds use the preceding checkpoint and continue its Adam state.
Training uses a replay window, drafted-deck elite encounters, and parallel
combat workers that batch their leaf predictions. Trajectories
contain public frames, root visit fractions, and terminal win and HP-fraction
labels. Truncated combats are counted and excluded from training.
Checkpoints and evaluation results are SHA-256-addressed ETF artifacts.

Re-evaluate a saved checkpoint with a separate search configuration by passing
`--checkpoint CHECKPOINT_SHA256`. Add `--suite lethal`, `--suite tradeoff`, or
`--suite act_one` for a focused comparison. Public enemy-turn HP loss
and the HP saved by an action are part of the model inputs.

The held-out suites measure whether the agent finds first-turn lethal,
meets a damage target while preserving HP through the enemy turn, and wins
Act I encounters across the four characters in the v4 workload. The Act I
report includes mean terminal HP fraction, including losses. The benchmark
runs random legal play, one-step greedy play, and both initialized and trained
policy/value models with and without search.

Search takes the public list of physical deck copies. It infers the hidden
draw membership from that list and visible card zones, preserves the known
top prefix, and resamples concealed order and gameplay RNG for each
simulation. The standalone Tactical experiment uses solo combat with
accounted-for draws and no concealed potion deck. Campaign search also
samples potions from the public physical pool. Only public observations and
legal consequence previews reach the model. See the [tactical results](experiments/tactical-results.md)
for the recorded comparison.

## Strategic campaign co-training

From this directory, run the seeded Ironclad experiment with EXLA.

```sh
mix spire.strategic
mix spire.strategic --smoke
mix spire.strategic --manifest MANIFEST_PATH \
  --strategic-checkpoint STRATEGIC_SHA256 --tactical-checkpoint TACTICAL_SHA256
```

The task defaults to the accelerated Mix environment and accepts
`--manifest` and `--root`, which default to `experiments/strategic.v4.json`
and `artifacts/`. The manifest starts at Neow and deals all three Acts using
the bundled printed board layouts (`"maps": "board_game"`), with all dealt map
tokens visible at Act setup. Campaign play advances after Act I and Act II
whenever the engine offers continuation and ends after Act III.

Strategic samples run decisions during self-play and scores legal candidates
with the shared attention encoder. Its value head predicts reward-to-go and
victory. Each decision records the settled floors and cleared bosses at that
point. Its progress target credits only floors settled and bosses cleared
after that decision, with two credits per boss. The target divides by the
number of course floors plus six and caps at 1. The victory target reflects
the completed campaign outcome.
Strategic fits a value baseline and uses the signed advantage of the selected
action, a clipped replay importance ratio, and a small entropy bonus.

Tactical searches each combat with the configured simulation budget and
learns from the same campaigns as Strategic. Round 1 defaults to uniform
Strategic choices and a freshly initialized Tactical network. Pass either or both checkpoint flags to load saved models from
`--root` with compatible manifest model dimensions. `--strategic-checkpoint`
samples run decisions from the saved Strategic policy from Round 1.
`--tactical-checkpoint` guides Tactical search from Round 1. Training continues
each loaded checkpoint's parameters and Adam state, preserving its embedding
table size and existing vocabulary indices. Standalone fixed vocabularies
map unseen categories to the reserved unknown index. The experiment artifact
records the initial checkpoint IDs and each new checkpoint links to its
predecessor.

The manifest's `replay_rounds` sets Tactical's replay depth.
`strategic_replay_rounds` sets Strategic's depth and defaults to
`replay_rounds` when omitted. Set `strategic_replay_rounds` to 1 to
train Strategic PPO on the current round's policy samples while retaining
multiple rounds of Tactical MCTS visit targets. A resumed experiment
starts its replay window with the newly collected Round 1 trajectories.

The run records terminal labels for finished campaigns and finished combats.
A truncated run can still supply combat examples from its completed encounters.

The evaluation compares Random, Heuristic, and Trained Strategic on paired
seeds, using the final Tactical checkpoint and evaluation search settings for
all three. Combat mean HP includes losses, and the report includes deck sizes,
fallback counts, and run stop reasons. The SHA-256 ETF artifacts contain the
manifest and source provenance, separate policy checkpoints, public campaign
trajectories, and per-seed evaluation outcomes. The smoke option uses one seed
per round and one evaluation seed, one epoch, and one Tactical simulation per
decision. See the [Strategic results](experiments/strategic-results.md).

## Tactical model export

From `ml/`, with the checkpoint and its experiment artifact under `artifacts/`:

```sh
MIX_OS_CONCURRENCY_LOCK=0 mix spire.export --checkpoint CHECKPOINT_SHA256 --out DIR
```

The task uses CPU EXLA for its reference predictions. It writes a directory
named by the SHA-256 of the ordered file names and file digests. The bundle
contains the dynamic opset-18 graph, its schema and checkpoint provenance,
and `weights.bin` with Float32 parameters concatenated in schema order.
The four seeded Act I combats provide single-frame and mixed-batch references.
The Adam fixture reuses those batch inputs and records the labels, losses,
every parameter gradient, and updated predictions from one CPU EXLA step starting with zero Adam moments.
The graph exposes masked policy logits and the two sigmoid value components.
Consumers normalize the logits over the legal actions. Schema vocabulary
keys use `atom/name` for atoms and `kind/name` for two-atom categories.
The `portable/` Elixir sources are compiled by both ML and Popcorn.
