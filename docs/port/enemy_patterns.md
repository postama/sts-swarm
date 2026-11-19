# Shared enemy action patterns

Authority: rulebook v2.30 p.13 describes fixed, die-selected and cube action
patterns, including non-repeating opening positions and repeating red positions.
Each enemy action reuses the same compositional programs as cards and items.
The shared round die selects all die-pattern enemies; they do not roll
independently. The move's `acts_last` flag delays it after ordinary moves while
retaining the supplied board order within each group.

`EnemyPattern` stores scripted positions, optional loop start and a complete,
non-overlapping six-face die mapping. An opening script can fall through to
die actions. Explicit next positions and typed conditional branches support
reusable transitions. Branches evaluate current visible resources after the
enemy body/reactions finish. `EnemyTrack` stores the completed action count,
forced next position and current selection independently of definitions.

Locking the die selects moves, then ordered intent effects run before start
abilities. Full enemy bodies execute later in the Enemy Turn. A future round's
preview clears obsolete selections and stops before the roll; previous intents
are not misrepresented as the next round's known choice.

## Verification

Python references: `_set_enemy_move_for_roll`, `_current_enemy_move`,
`_apply_enemy_intent_effects`, `_take_enemy_turn`, `EnemyMove` and
`ScriptedEnemyMove`. `scripts.port_enemy_pattern_fixtures` produces 12 replays
with eight turn transitions each, covering die actions, intent Block, opening
scripts, loops and explicit jumps. Script-only references explicitly consume
the round roll Python would otherwise skip. Tests compare player HP, enemy
Block/Strength, counters, move selection, forced positions, face and RNG.

Additional tests verify one shared roll for multiple enemies, delayed ordering,
HP-conditioned branches, complete JSON round-trips and invalid positions/face
coverage. Conditional branches are synthetic composition tests, not a claim
that specific conditional catalog entities have been verified. Model trees
preserve numerical faces, order, conditions, effects and transition edges.

Combat schema version 2 includes pattern definitions, tracks and pending intent
effects. Standalone patterns use version 1. Worker checkpoints preserve this
state; see [serialization](serialization.md) for the current core state version. Existing fixed-program callers
are lowered to one-position repeating patterns through the same interpreter.

Remaining: named enemy definitions/catalog conversion, HP/ally/summon phase
overrides, on-death/revival/summon continuations, turn-scaled resources, boss/row
ordering derivation and special enemy powers. [Pre-lock die controls](die_controls.md)
now update tentative intents before locking. The
supplied enemy order must already reflect board placement and boss rules.
