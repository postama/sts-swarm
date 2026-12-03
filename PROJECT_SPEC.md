# Project specification

## Purpose and scope

Build a research and learning project for an agent that plays **Slay the Spire:
The Board Game** through simulation, search, and self-play. The long-term scope
includes the complete standard game catalog, combat, and decisions across a
run. Quick Start, Daily Climb, and Custom Runs are outside the simulator scope.

The central experiment is whether an agent can transfer its understanding of
shared mechanics to unfamiliar cards, relics, enemies, and combinations. A
successful implementation must support evaluating that transfer, alongside
playing strength.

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

The simulator is authoritative for exact transitions. The preferred direction
is to expose shared resource relationships and relevant consequences of legal
actions to the decision model. Examples include effective damage, Block
consumed, HP changes, and immediate defeat or survival. Derive such information
from the same rules used by the simulator so that model features and execution
cannot silently disagree.

Preserve distinctions that affect decisions: Block can expire, some HP loss
bypasses Block, effect order matters, and repeated hits can behave differently
from one large hit. Do not collapse related quantities into a single value that
erases these differences.

The exact feature set and the balance between computed consequences and learned
representations remain experimental. A shared vocabulary alone does not prove
understanding, and adding a genuinely new mechanic may still require training.
The goal is reusable understanding of existing mechanics, not a guarantee of
universal transfer without further learning.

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

## Deployment and migration

Elixir is required for the deployed simulator and the model training pipeline,
including supervised mechanics experiments and reinforcement learning through
self-play. Complete and verify the simulator port before starting any model
training.
The frozen Python simulator and replay fixtures provide the baseline for the
Elixir port. Verify parity with deterministic replays that cover legal actions, state
transitions, and player-visible observations. Document intentional rule
corrections and carry forward known gameplay gaps so parity remains distinct
from catalog completeness.

Preserve the interface between the simulator and the model so they can evolve
independently. The historical PyTorch encoder is available in Git at the frozen Python
revision for reference. The choice of Elixir machine learning libraries and how the
trained model is served remain open decisions.

## Model direction

Use a small shared Transformer or similar attention-based encoder to combine
an entity's structured mechanics into a learned representation. Preserve
numerical inputs and relationships alongside that representation where useful.

A later state model should allow entities to interact with current resources,
statuses, and intentions. Support variable-sized collections of cards, relics,
enemies, and other entities. Preserve meaningful order, such as effect order,
and avoid imposing arbitrary order on collections that are sets.

Use legal-action masking for policy predictions. Support a value prediction
and additional learning targets, such as damage taken or survival probability.
The intended search direction is policy/value-guided MCTS followed by self-play,
with explicit handling of chance and hidden information as required by the game.

## Evaluation and development priorities

Establish simulator correctness and representation quality before investing in
large-scale reinforcement learning. Build a supervised mechanics experiment
before policy/value training, MCTS, and self-play. Auxiliary targets can provide
denser feedback than eventual win or loss.

Evaluate generalization using held-out entities, numerical ranges, and mechanic
combinations. Check that renaming an entity does not change its mechanics-based
representation. Include interactions involving Block, HP, damage, status
modifiers, timing, and effect order.

Distinguish correctness tests from learning evidence. Tensor shapes, gradients,
and passing engine tests do not establish that a model understands mechanics.
When computed outcomes are inputs, evaluating those same outcomes as prediction
targets is not evidence that the network learned the underlying relationship.
Use separate experiments and clear baselines to assess arithmetic learning,
transfer, and decision quality.

Use typed domain structures and automated tests in each implementation. Add
frameworks or performance infrastructure only to meet a demonstrated need.
Build useful components incrementally.

## Content fidelity and provenance

Official written board-game rules, errata, and applicable official
clarifications are the source of truth. The Python implementation is a starting
reference, not an authority. Make differences, source limitations, and
unresolved ambiguities explicit and raise them for clarification. Record source
provenance for playable definitions and verify their behavior with focused
simulation tests.

Imported text and images are reference assets. Their presence does not establish
playable coverage. Completion requires the necessary rules, state, decisions,
and interactions to be implemented and verified across the requested scope.
