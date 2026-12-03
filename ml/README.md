# Local mechanics training

This sibling Elixir project trains an action-conditioned predictor for the board-game
simulator. It uses Nx 1.0.0, Axon 0.9.0, and Polaris 0.2.0. Tests, dataset
generation and throughput benchmarks use the native BEAM path with
`Nx.BinaryBackend`. The recorded training run uses the optional EXLA 1.0.0
CPU compiler. The simulator is a path dependency and carries no ML dependencies.

## Reproduce Phase 0

From this directory, with Elixir 1.18+ and OTP 27+:

```sh
mix deps.get
mix test
mix format --check-formatted
mix spire.dataset
mix spire.bench
MIX_ENV=accelerated mix spire.train --dataset DATASET_SHA256
MIX_ENV=accelerated mix spire.eval --training TRAINING_SHA256
```

Each command accepts `--manifest` and `--root`, defaulting to
`experiments/phase0.v1.json` and `artifacts/`. Copy the printed dataset ID into
the training command and the printed training ID into the evaluation command.
The manifest fixes scenario recipes, seed ranges, model configuration, and the
benchmark workload. The first accelerated build needs the platform's C++ build
tools and an EXLA-supported CPU target. A copy of the manifest with
`model.compiler` set to `"evaluator"` can run training and evaluation with
`Nx.BinaryBackend` in the default Mix environment. The artifact index records the simulator revision and
source digest, generator source, dependency lock, and runtime. Training also
records the encoder schema and training source, and the checkpoint stores model
parameters and Adam state. Artifacts are immutable local ETF files addressed by
SHA-256. Load artifacts from trusted local runs.

## Scenario and dataset contracts

`SpireML.Scenario.build(recipe, seed)` returns a seeded combat or run and an
independent action-sampling RNG. For repeated builds, call `Scenario.prepare/1`
once and reuse the prepared recipe. `SpireML.Dataset.rows(spec, split, range)`
replays a seed range independently of partitioning or dispatch order. A worker
can reproduce a shard from the pinned dataset spec, split name and seed range.

The supervised dataset samples up to two legal card plays from controlled
single-enemy combat frames. These are constructed mechanics probes, with random
public HP, Block and statuses. They do not estimate the natural frequency of
game states. The benchmark also starts full combats from setup. Run recipes
support deterministic worker replay and full-run rollouts.

A `"mode": "run"` recipe can use `"map_layouts"` to deal seeded maps. Supply a
nonempty list of layouts for each of `"exordium"`, `"city"`, and `"beyond"`.
Each layout has `"start"`, `"paths"` as `[from, to]` pairs, and `"rooms"` as
`[key, row, space]` triples. Use `"dark"` for eight dark slots and `"light"` for
seven light slots. Fixed spaces use the room kinds `"combat"`, `"elite"`,
`"event"`, `"campfire"`, `"treasure"`, `"shop"`, and `"boss"`. Each route starts
at a fixed encounter in row 0, advances one row per edge, and leads to a single
boss. Alternatively, `"acts"` takes one explicit map with fixed room kinds per
Act. Both recipe forms accept `"uncertain_future"` and `"act_four_unlocked"`
as optional booleans.

A training example contains the pre-action `Spire.ModelObservation`, the
selected legal reference from that frame, and a separate label vector derived
from the next public frame after executing the play. Labels are player HP and
Block deltas, enemy HP and Block deltas, and enemy defeat. A preview boundary
check excludes choices and hidden chance. The preview trace, RNG, and private
checkpoints stay out of the examples. The dataset tracks attempted and excluded
decisions.

## Encoding and evaluation

| Input | Shape | Meaning |
| --- | --- | --- |
| `entity_fields`, `entity_mask` | `[B,E,F]`, `[B,E]` | Roles, zones, scaled resources, HP fraction, multiplicity, ordered position and valid entities |
| `tokens`, `token_numbers` | `[N,3]`, `[N,Q]` | Pooled mechanics tokens carrying field, category and scope, plus normalized quantities, depth and ordered positions |
| `token_owners`, `entity_owners` | `[N,1]`, `[B,E]` | Segment indices for pooled mechanics and the group selected by each entity |
| `action`, `joins` | `[B,3]`, `[B,E,2]` | Play kind, X-cost amount and presence, plus source and enemy joins |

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

The attention model uses shared learned pooling over each entity's mechanics
and one multi-head attention block over the entities. The pooled MLP baseline
uses the same fields and masks, with mean token pooling and per-entity feedforward
layers. The constant baseline uses training-set mean deltas and defeat
prevalence. The manifest specifies disjoint seed ranges for validation and
five held-out slices. The card slice holds out both the base and upgraded
versions of Iron Wave and Heavy Blade. The relic slice samples Anger to probe
Wrist Blade's zero-cost attack bonus. The enemy slice uses Blue Slaver. The
synthetic slices test larger effect amounts and held-out compositions of
familiar effects. Each evaluation reports sample counts, four per-target
MAEs, defeat Brier score, and metrics for each training seed.

See [Phase 0 results](experiments/phase0-results.md) for the recorded experiment.

## Tactical combat self-play

Run the seeded EXLA CPU experiment from this directory.

```sh
mix spire.tactical --manifest experiments/tactical.v2.json
```

The task uses the accelerated Mix environment by default. It accepts
`--manifest` and `--root`, which default to `experiments/tactical.v1.json`
and `artifacts/`. The manifest pins independent training and evaluation seed
ranges, the search budget, and the optimizer settings. The first round trains
from uniform-prior search with random rollouts. Subsequent rounds use the
preceding checkpoint's policy and value and continue its Adam state. The v2
manifest adds a replay window, drafted-deck elite encounters, and parallel
combat workers that batch their leaf predictions. Trajectories
contain public frames, root visit fractions, and terminal win and HP-fraction
labels. Truncated combats are counted and excluded from training.
Checkpoints and evaluation results are SHA-256-addressed ETF artifacts.

Re-evaluate a saved checkpoint with a separate search configuration by passing
`--checkpoint CHECKPOINT_SHA256`. Add `--suite lethal`, `--suite tradeoff`, or
`--suite act_one` for a focused comparison. The preview manifest mixes a
simulator-backed prior into the root action scores so it can account for HP
lost when passing through an observable enemy turn.

The held-out suites measure whether the agent finds first-turn lethal,
meets a damage target while preserving HP through the enemy turn, and wins
four Act I encounters with an Ironclad starter deck. The Act I report also
includes mean terminal HP, including losses. The benchmark runs random legal
play, one-step greedy play, uniform-prior search, and both initialized and
trained policy/value models with and without search.

Search takes the public list of physical deck copies. It infers the hidden
draw membership from that list and visible card zones, preserves the known
top prefix, and resamples concealed order and gameplay RNG for each
simulation. Search is scoped to solo combat with accounted-for draws and no
concealed potion deck. Only public observations and legal consequence
previews reach the model. See the [tactical results](experiments/tactical-results.md)
for the recorded comparison.
