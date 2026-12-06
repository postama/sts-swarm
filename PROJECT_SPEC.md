# Project specification

## Purpose and scope

Build a research and learning project for an agent that plays **Slay the Spire:
The Board Game** through simulation, search, and self-play. The long-term scope
includes the complete standard game catalog, combat, and decisions across a
run. Quick Start, Daily Climb, and Custom Runs are outside the simulator scope.

The primary goal is strong strategic play across combat and full runs: turn
sequencing, draw and discard pile awareness, card and relic synergies, deck
building, and path selection. Entities are encoded through their structured
mechanics so the model can read what cards, relics, and enemies do rather than
memorizing opaque IDs. Generalization across shared mechanics is a useful
property of that representation, not the central experiment.

This document records durable goals and design decisions. It describes the
intended system, not a claim that every component exists. Consult the code,
tests, and README for implementation status. The current user request determines
which part of this scope to work on.

## Shared mechanics and quantities

Structured mechanics are the primary representation of game entities. Describe
effects, targets, resources, conditions, timing, duration, and probabilities
explicitly. Share these concepts across entity types: gaining Block from a card
and gaining Block from a relic should reuse the same underlying concept while
preserving their different timing and interactions.

Entity names or arbitrary IDs must not replace this structure. IDs may identify
records and could be evaluated as supplementary model inputs later. Pretrained
language-model embeddings are outside the intended approach; the experiment
concerns representations learned from game mechanics and experience.

Represent numerical values as quantities with meaningful types and scales,
including damage, HP, Block, energy, counts, durations, and probabilities.
Preserve useful magnitude information through normalization. A learned embedding
for each possible number is insufficient as the sole numerical representation.

## Relationships between mechanics

Damage, HP, and Block are related through explicit game rules. For ordinary
damage, Block absorbs damage before HP is lost; healing is bounded by maximum
HP. The model should have access to these relationships rather than depending
entirely on sparse rewards to discover their arithmetic for every new entity.

The simulator is authoritative for exact transitions and should supply
deterministic single-step consequences of legal actions directly to the decision
model. Examples include effective damage, Block consumed, HP changes, and
immediate defeat or survival. Derive such information from the same rules used
by the simulator so that model features and execution cannot silently disagree.
Do not spend neural-network training capacity re-learning deterministic
single-step rules that the simulator can compute directly; focus learning on
strategy, multi-turn interactions, hidden information (such as draw and discard
piles), deck construction, and long-horizon value.

Preserve distinctions that affect decisions: Block can expire, some HP loss
bypasses Block, effect order matters, and repeated hits can behave differently
from one large hit. Do not collapse related quantities into a single value that
erases these differences.

The exact feature set and the balance between simulator-computed previews and
learned representations remain experimental. Structured mechanic encodings are
primarily needed for entities and effects that cannot be evaluated by a single
forward step—such as cards in the draw or discard pile, card rewards, relics,
and multi-turn synergies.

## System boundaries

- **Definitions:** immutable structured rules for entities and effects.
- **State:** current resources, statuses, card locations, entity instances,
  combat phase, and run progression.
- **Engine:** legal actions and exact transitions, independent of neural models.
- **Representation and models:** convert definitions and observable state into
  features and learned representations for decisions and predictions.
- **Search and training:** use the engine and models to generate experience and
  improve decisions.

Prefer reusable effect resolution over dispatch based on individual card or
relic names. Keep content organized by entity type, with playable catalog
entries maintained individually and upgrades represented explicitly.

## Simulation and information

Simulation must support independent state clones, controlled RNG, reproducible
replays, and counterfactual futures. This enables search and comparisons such as
the same encounter with and without a relic. Comparable random events should
be coupled deliberately when conducting such experiments.

Keep complete simulator state distinct from information available to the agent.
Computed features and search must respect game visibility. They must not expose
hidden draw order, RNG state, or a future random outcome as if the player knew
it. Represent or sample uncertainty when a consequence is not observable and
deterministic.

## Deployment

Elixir is required for the deployed simulator and native training pipeline.
The browser swarm supports Tactical policy/value training and full-run
Strategic and Tactical co-training in Web Workers while running the same
deterministic Elixir simulator and search. Verify simulator
behavior with deterministic replays that cover legal actions, state transitions,
and player-visible observations. Record rule corrections and known gameplay gaps
in the catalog evidence.

Preserve the interface between the simulator and the model so they can evolve
independently. Keep the `:spire` simulator package zero-dependency, placing
training and any future distributed runtime in separate packages that depend on
it. Build local Elixir training first while preserving clean, deterministic
boundaries for future distributed workers (see
[docs/decentralized-compute-swarm.md](docs/decentralized-compute-swarm.md)). The
choice of Elixir machine learning libraries and how the trained model is served
remain open decisions.

The experimental swarm keeps deterministic rollout execution independent of
the browser that launched it. Peers replicate manifests, lifecycle revisions,
and completed chunks, and reconcile missing state when they reconnect.
Scheduling leases expire independently of replicated state. Peer connections,
anti-entropy sync, and browser-local IndexedDB caches are strictly scoped to
room, admin public key, and `engine_version` (covering simulator rules,
portable encoding/search, and browser model/trainer math and schemas).
Browsers automatically prune local records from superseded engine versions on
load so rule or model changes start cleanly while UI-only deploys preserve
active experiments. Optional remote storage uses
content-addressed blobs and a completion index outside the simulator.
Browser learning exchanges content-addressed trajectories, weights, and
optimizer state over WebRTC. The browser cache retains the experience required
for recent training and the latest learned models per series. Signed analytics
rollups remain available after older experience is pruned. A campaign revision
binds both models and their optimizer states. Campaign PPO uses decisions from the current Strategic
policy. Tactical learning can reuse search targets from recent campaigns.
Experiment manifests fix model hyperparameters (`width`, `layers`, `heads`,
`learning_rate`), `ascension` (`0..13`), campaign `character` (`all` or a
specific character), and optional disjoint paired held-out evaluation seeds
run in deterministic evaluation mode (noise disabled, highest-visit/greedy
selection) after each round. Concurrent active series share worker slots
fairly so independent configurations can be compared by cumulative runs and
elapsed compute time within the same Ascension level. Each signed campaign
training report pins a content-addressed per-round analytics rollup
(`analytics_revision`) aggregating per-character card offers/picks/upgrades,
relics, campfire/elite/shop mix, and run-ending encounters in `O(catalog)`
space rather than per-run Tier-1 sync. Administrators sign new rounds,
evaluation manifests, and training reports. The browser can run a complete
series using IndexedDB and peer transfers, with no remote artifact store or
native learner.
Each swarm session pins a public key for manifest publication and lifecycle
commands. Compute invites convey the public pin, and administration requires
the private signing key. A mobile control peer can observe and administer
experiments without running the simulator. The Trends Dashboard uses the signed
round analytics and replicated result summaries to compare campaign decisions
and outcomes at a selected Ascension, across series and characters.

Browsers replay learned workloads from recorded public action indices in the
deterministic simulator. The Run Inspector checks the episode summary during
playback and offers a separate audit that reruns self-play with the pinned
models and verifies the complete experience record.

## Model direction

Use a small shared Transformer or similar attention-based encoder to combine
an entity's structured mechanics into a learned representation. Preserve
numerical inputs and relationships alongside that representation where useful.

Encode each public board once with a pre-RMSNorm Transformer. The value head
reads the board directly. The policy head uses sparse action joins and pooled
per-actor simulator deltas. Native and browser training share this architecture,
with deterministic Float32 browser inference and training.

Prefer a single unified model across all characters rather than forked
per-character checkpoints or character-specific adapters. Playstyle differences
emerge from the encoded deck, relics, and structured mechanics themselves,
keeping a compact single-checkpoint footprint suitable for lightweight local,
browser, or mobile inference and preparing directly for future cooperative
multiplayer (where one parameter-shared model controls any seat and understands
teammates' mechanics). Early experiments may still start on a single character
before expanding the training mix.

Separate tactical combat decisions from strategic run-level decisions using
specialized decision models (or specialized heads) that share the same
mechanics encoder:

- **Tactical (combat) model:** Combines encoded entities (hand, draw and
  discard piles, relics, enemies, and intents) with current combat resources,
  statuses, and simulator-computed single-step consequence previews. Uses
  legal-action masking for combat policy predictions, a combat value prediction
  (such as win probability and expected HP preserved), and policy/value-guided
  MCTS with explicit handling of chance and hidden information. MCTS uses model
  priors and values with exact terminal outcomes. Tactical self-play begins
  with fresh model parameters when a checkpoint is absent. Fresh policy heads
  produce uniform legal-action priors. Self-play adds seeded Dirichlet noise at
  the root and samples visit counts throughout combat. Evaluation chooses the
  highest-visit action with noise disabled.
- **Strategic (run) model:** Reuses the shared mechanics encoder over the
  player's deck, relics, HP, gold, map graph, and upcoming boss to guide card
  rewards, upgrades, shops, rest sites, events, and pathing.

Build and validate an initial Tactical (combat) baseline first so combat play
is strong enough to evaluate decks reliably. Once Strategic (run) training
begins, co-train the Tactical and Strategic models together in closed-loop
full-run self-play: the Strategic model drafts cards, upgrades, relics, and
routes that produce evolving decks, the Tactical model continues training on
combats from those evolving decks (avoiding distribution shift from fixed
decks), and the Strategic model learns from the resulting combat and run
outcomes. Support variable-sized collections of cards, relics, enemies, and
other entities; preserve meaningful order (such as effect order and known draw
prefixes) without imposing arbitrary order on collections that are sets.
Optional auxiliary targets (such as survival probability or HP loss) may be
added alongside gameplay rewards where helpful.

## Evaluation and development priorities

Establish simulator correctness and basic encoder/training plumbing before
investing in large-scale reinforcement learning, then prioritize policy/value
training, MCTS, and self-play driven by real gameplay outcomes (encounter wins,
HP preserved, and run progression).

Keep any supervised or auxiliary targets lightweight and optional—useful for
sanity checks or denser feedback alongside gameplay rewards, not as a gating
benchmark to predict deterministic single-step mechanics or prove zero-shot
transfer. Check that entity representations are driven by structured mechanics
rather than opaque names or IDs.

Distinguish correctness tests from playing strength. Tensor shapes, gradients,
checkpoints, and passing engine tests verify plumbing, not strategic skill.
Evaluate learned models primarily by decision quality and gameplay performance
against clear baselines, including concrete tactical benchmarks such as finding
lethal across multi-card sequences (skipping unnecessary Block when an enemy can
be eliminated) and balancing damage versus Block when lethal is not available.

Use typed domain structures and automated tests in each implementation. Add
frameworks or performance infrastructure only to meet a demonstrated need.
Build useful components incrementally.

## Content fidelity and provenance

Official written board-game rules, errata, and applicable official
clarifications are the source of truth. Make differences, source limitations, and
unresolved ambiguities explicit and raise them for clarification. Record source
provenance for playable definitions and verify their behavior with focused
simulation tests.

Imported text and images are reference assets. Their presence does not establish
playable coverage. Completion requires the necessary rules, state, decisions,
and interactions to be implemented and verified across the requested scope.
