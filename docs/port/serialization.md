# Core state and rule exchange

`Spire.Codec` uses one fixed **development schema version 1** for every envelope:
rule, trigger, enemy pattern, die control, card, catalog, card-play action,
combat, combat action and full state. `Codec.schema_version/0` exposes that
single value. Envelopes contain `kind`, `schema_version` and `payload`; `kind`
still separates record types. Mechanic/card commits do not increment versions.
The former per-kind numbers are no longer accepted, and no compatibility or
migration layer is claimed for those development snapshots. Once the simulator
representation stabilizes, release versioning/migrations can be defined
separately. This is not a frozen external interchange contract.

The current grammar preserves typed quantities and resource reads, conditions,
ordered sequences, repetition, scopes and snapshots, target/row/player choices,
card movement and draw knowledge, explicit shuffle, Scry, copy/replay and active
play continuations, immutable local card definitions and turn history, physical
attachments and supply, Powers and their state/expiry/budget rules, stances,
tokens, trigger frames and captured recipients. The existing phase/action and
placeholder enemy-pattern records use the same envelope; this does not add
Monster content, Orbs, Potions, Relics, Run progression or training.

Full-state payloads include private RNG, hidden draw order and worker catalog
snapshots. They are for trusted workers and replay harnesses only. Model
observations still come from `State.observe/1` and the combat observation API,
which distinguish visible information and uncertain consequences. Rule payloads
retain the same structured mechanics the interpreter executes. No Python or
Java runtime is invoked by Elixir.

Keys are sorted recursively and ordered lists stay ordered. Quantities and RNG
states remain exact JSON integers; consumers need an integer-safe parser, not
JavaScript Number for 64-bit RNG state. Decoding validates a strictly integral
version one, exact document kind and fields, fixed enum/operation whitelists,
typed constructors and state/resource/zone invariants. No input string is
converted to an arbitrary atom or executed as code. A legacy payload does not
become valid just by changing its version: missing semantic fields remain
errors.

Tests check all ten envelope kinds against the single version, canonical round
trips and strict rejection of other numbers, floats, strings, null and booleans.
Nested state/catalog/action envelopes validate the same version independently.
Existing behavioral tests continue to execute worker round trips through pending
choices, chance boundaries and reactions, including independent deterministic
tasks. These tests establish exchange/engine behavior, not learned transfer or
a hardened untrusted network service.

Rulebook v2.30 audit checkpoints use `enemy_layout.bosses`, a list of Boss actor
IDs. The reader migrates a prior singular `boss` to a list. It accepts the inert
fields in older standard solo run checkpoints and rejects checkpoints from
retired run modes. Older rooms may omit `token_back`.
