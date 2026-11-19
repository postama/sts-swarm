# Shared round die and chance boundary

Authority: rulebook v2.30 p.12 specifies one shared die result after drawing,
before start abilities. Die-changing abilities act before other abilities;
die relic, start-of-turn and first-turn start-of-combat abilities then share
the start window. This base port rolls once each round, locks the result and
exposes it as a typed shared resource usable by ordinary conditions.

`Die` stores initial/current face and lock state. `Effect.roll_die` threads the
same explicit RNG as the simulator, produces a face 1..6 and rejects rolling a
locked die. Previews never sample the hidden RNG: they stop at the roll and
expose six equal weights. Later consequences are not presented as known.
The shared face remains observable once rolled; RNG state remains private.

`scripts.port_die_fixtures` checks 96 consecutive rolls against Python's actual
enemy-selection helper, including exact RNG advancement. The six fixed-intent
combat replays now use an identical action on all six faces in the Python
reference so that Python consumes the official roll. This coupling is explicit:
Python otherwise skips rolls when no enemy or item needs the result. The replay
comparisons include face/lock state and still cover 69 transitions.

Tests verify equal-outcome chance descriptions, lock restrictions, numeric face
conditions, simultaneous die/start abilities, cross-RNG preview invariance,
phase timing and serialization. State schema version 5 introduced the die;
see [serialization](serialization.md) for the current schema.

Enemy die-pattern selection and scripted transitions have [separate evidence](enemy_patterns.md).
[Pre-lock controls](die_controls.md) cover adjustments, rerolls and selections.
Die ability copying and inventory/catalog integration remain outstanding.
No die-dependent catalog item is considered ported by these synthetic tests.
