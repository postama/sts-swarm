# Elixir simulator port verification

## Supported scope

The native simulator runs solo combat and campaigns for all four characters.
It covers multi-enemy rows, Defect Orbs, physical card copies and reward
decks, Potions, Relics, enemy and encounter variants, Merchant visits, Events,
Neow, and Ascension 0–13. Quick Start, Daily Climb, and Custom Runs are out of
scope. Supply Acts I–III map graphs.
The simulator supplies the supported Act IV route when unlocked. The rule
baseline is the official reprint rulebook v2.30, with applicable official
clarifications recorded in the [catalog evidence](catalog/README.md).

The [frozen Python inventory](python_inventory.json) records the pre-port
Python scope at revision `6f3d9ce0` and supports replay assertions. The
[scope audit](scope_audit.json) accounts for all 1,853 file entries, 4,151
top-level functions, 115 classes, and 252 frozen encounter key/Ascension pairs.
The native registry has 308 generated pairs within Ascension 0–13.
Behavioral evidence comes from the catalog notes, focused tests, and replays.

| Frozen catalog | Frozen | Exact native keys | Other native representation |
| --- | ---: | ---: | --- |
| Cards, including upgrades | 578 | 576 | Shield/Spear reference options are native row-facing decisions |
| Powers | 88 | 76 | 12 keys reconciled to typed resources, owner-bound rules or deliberate corrections |
| Monsters | 141 | 140 | A2 Taskmaster was retired |
| Encounters | 64 | 64 | |
| Generated encounter key/level pairs | 252 | 168 | Ascensions 14–20 were retired |
| Orbs | 3 | 3 | |
| Potions | 21 | 21 | |
| Relics | 89 | 89 | |
| Events | 41 | 41 | |

The [scope audit](scope_audit.json) records the native paths for the 12
Power mappings, the two [historically excluded reference-card
keys](scope_exclusions.json), and native-only entries. The Shield/Spear
[monster replay suite](../../elixir/test/monster_catalog_test.exs)
compares legal facing rows and the corresponding side effects with Python.
The older [non-Defect metadata audit](catalog_audit.json) and
[closeout review](completion_audit.md) remain evidence for their earlier
scope. The [catalog evidence](catalog/README.md) gives source-specific
claims and distinguishes imported text, printed checks and provisional rules.
Source provenance for the Python definitions is recorded in the
[Python catalog README](provenance/README.md).

## Known gaps

- Full multiplayer turn scheduling, multi-character decision making and
  team-only branches are outside the currently verified solo scope.
- The audit preserves all 142 [Python gameplay-gap
  records](known_gameplay_gaps.json).
  Its descriptions distinguish gaps in the Python/mod baseline from behaviors
  resolved or qualified in Elixir. Refer to the [catalog evidence](catalog/README.md)
  and [run rules](catalog/README.md#open-run-rules) for current limitations and
  unresolved printed evidence.
- The replay suites exercise representative complete combat and run paths,
  staged Events, and selected rules with explicit correction expectations.
  Coverage is sampled across supported configurations. Individual printed
  catalog verification, an exhaustive replay of every catalog interaction,
  and seed equivalence with the original mod remain open.
- The native prototype includes the three starter cards, scenario, and optional
  Lucky Shield. Opening replay checks align its one-in-six Block effect with
  a native shared-die face. Late-round RNG consumption can differ from Python’s
  independent relic stream. The PyTorch encoder is available in Git at revision `6f3d9ce0`
  under `spire_rl/encoding/entity_encoder.py`.

## Model and worker interfaces

Use `Spire.ModelObservation.observe/1` with a `State`, `Combat` or `Run`.
It projects the public board into typed rules, resources, legal action
references and explicitly ordered and unordered collections. Trigger
installation IDs and sequence counters stay private. The hand exposes
per-copy Retain memory, granted Retain, end-turn protection, and free-cost
and discount state. Known draw contents are unordered. The publicly known
top prefix is ordered top-first, and `discard_top` separately identifies
the discard card consulted by top-of-discard rules.

Pass a legal model action through `ModelObservation.engine_action/2` on the
same decision frame before passing it to `Combat.step/2`, `Run.step/2`, or
`Consequence.preview/2`. Treat references as joins. Use order where the
collection declares it, including ordered reaction windows with unordered
members. Gameplay counts and remaining uses retain their numerical values.
Raw `Combat.observe/1` and `Run.observe/1` are useful for diagnostics and
source comparison.

`Spire.Consequence.preview/2` is an optional, independent feature input.
It reads the deterministic prefix from `Combat.preview/2` or
`Run.preview/2`. Results distinguish modified damage before absorption,
Block consumed, actual damage and direct HP loss, healing, status use,
death, resource and stance changes, and queued reaction mechanics. A prefix
reports whether resolution requires chance, a combat choice, a reaction,
a run handoff, or an unresolved run action. Run-layer reveals may stop
before the action with `:requires_resolution`. Use explicit alternate
worker states or replay outcomes for chance experiments. Unknown cards
and RNG are absent from model features.

Use `Spire.Codec` schema version 1 for trusted workers and reproducible
checkpoints. Worker documents include concealed decks, RNG and pending
continuations. See the [frozen exchange contract](serialization.md) for kinds,
payloads and compatibility. See [replay coverage and coupling](replay.md) for
the comparison fields, sources and recorded deviations from Python.

### Mechanics representation decisions

The port already uses shared `Effect` targets, `Quantity.card_count`, typed
Power stacking and duration, card-play predicates, and finite live selection
bounds. The model projection gives inline and queued card callbacks a common
event/body shape with explicit timing. It normalizes singleton selection
timing, die faces, retained-card predicates and scalar quantities. Signed
die adjustments use a model-only `:die_step` unit. Rule payloads on the
worker wire retain their executable representation.

Separate Block grants, simultaneous transfers and captured quantities retain
their execution distinctions. Event counts and top-of-discard state can
change when the same numerical total is produced by a different sequence.
The model projection keeps these distinctions. Source-dependent questions
such as unrestricted Swift Strike row swapping and competing copy
multipliers are still recorded in the catalog and historical closeout notes.

## Verification

### Elixir simulator

```sh
cd elixir
mix test
```

### Elixir formatting

```sh
cd elixir
mix format --check-formatted
```

### Historical Python verification

The frozen Python baseline is Git revision `6f3d9ce0`. The export and audit
scripts below are historical port tooling. Run them from the root of a checkout
that still contains the port tooling, the reference sources, and their environment:

```sh
uv run python -m scripts.port_inventory --check
```

#### Catalog reconciliation

From the repository root:

```sh
(cd elixir && mix run scripts/port_registry.exs /tmp/spire-port-registry.json)
uv run python -m scripts.port_scope_audit --registry /tmp/spire-port-registry.json --check
```

#### Python reference and replay fixtures

From the repository root:

```sh
uv run pytest -q
uv run python -m scripts.port_combat_fixtures --check
uv run python -m scripts.port_die_control_fixtures --check
uv run python -m scripts.port_run_fixtures --check
```

Model training is outside this port verification.
