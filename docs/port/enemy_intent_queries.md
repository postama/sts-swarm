# Queries of declared enemy hits

`Quantity.intended_hits(enemy)` counts the selected move's Attack hit icons
against a player; `Quantity.shared(:attacking_enemy_count)` counts each living
attacker once. Zero-damage hits still count. Defeated enemies do not count.
These are typed counts, suitable for repetition or typed arithmetic, rather
than predicted damage or a test of whether the player's Block would absorb it.

`State.enemy_intents` contains bound selected move bodies, synchronized from
the existing combat pattern tracks. Queries read the same programs combat
executes. Die changes update the projection; no move is projected before its
selection, including the preview boundary before a future roll. The public
observation includes selected programs. Codec preserves them and Combat rejects
stale or altered copies that disagree with its selected tracks. Development
schema versions remain unchanged.

Supported queries compose ordinary hit groups, sequences, repetition,
snapshots and visible conditions. Atomic resource effects and Power grants have
no immediate Attack icons. Unhandled move compositions raise explicitly; the
query does not execute a future move, simulate resource changes in that move,
or inspect a future random outcome. No new enemy catalog entries are involved.

The shared `intent_fixtures` function in
`scripts/port_enemy_pattern_fixtures.py` uses actual selected Python moves and
the source `_enemy_intended_hit_count` and `_attacking_enemy_count` functions.
Its 48 query cases cover three enemies, distinct hit counts, zero damage,
defeated enemies and controlled RNG. It also accepts actual card definitions
for subsequent defensive-card checks. Native tests cover nested count
expressions, target binding, previews, die selection changes, storage and
worker validation. Imported Dark Shackles and Flame Barrier text supplies the
intended-attack and per-hit scopes; fresh printed numerical checks remain
pending. Python parity is distinct from printed verification.

Dark Shackles repeats the ordinary card Block grant once per living attacker,
not once per hit. Dexterity applies to each grant; the Block cap and deferred
Block reactions use the shared resolver. The shared source generator's
`--card dark_shackles` mode verifies both variants in 384 actual plays, and a
native three-attacker interaction verifies three deferred Juggernaut reactions.

`Program.each_enemy(selection, body)` snapshots the existing living enemy
selection in deterministic actor-ID order, binds `chosen_enemy` separately for
each body and skips candidates defeated before their iteration. Nested choices
and nested iterations keep their own bindings. This lets an effect repeat for
each enemy's own declared hits while composing the normal damage resolver.
Native tests verify per-target reads, nested binding scopes, death, previews,
and suspension/resumption across worker serialization. The structured selector,
body and iteration policy are model-facing and serialized on the same schema.
