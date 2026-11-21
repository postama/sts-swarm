# Dagger Spray

`Spire.Content.BoardGame.Cards.DaggerSpray` registers `BGDaggerSpray` and
`BGDaggerSpray+`. Both are common Silent Attacks costing one Energy. Choose
one occupied enemy row and deal two one-damage hits (three upgraded) to that
row, always including the Boss. All hits reuse the original selected row.
The definition composes an enemy-row choice, row selector and one grouped
multi-hit Attack; it does not repeat separate Attacks or select a new row per hit.

Python `cards/dagger_spray.py`, imported English localization and the repository's
`known_gameplay_gaps.json` record the printed single-area-symbol interpretation.
Pinned `cards/BGGreen/BGDaggerSpray.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agrees on cost, values, upgrade and
metadata but uses `DamageAllEnemiesAction` for every hit, reaching every row.
Elixir follows the recorded printed correction and Python's reused row target.
This is repository-recorded printed evidence; a new independent physical-card
inspection remains pending. Shared area, Boss, modifier and token rules retain
their documented official rulebook authority.

`scripts.port_dagger_spray_fixtures` uses the parameterized row-hit harness to
execute 192 actual Python scenarios. Both variants, stances, hit modifiers,
Block, affordable/unaffordable plays, seeds, two rows and a shared Boss are
covered. Every legal row selection compares enemy HP/Block/Vulnerable, player
Weak/Energy, piles and RNG. Tests check exact decision previews, state/card
exchange, one card/Attack completion and name-invariant mechanics. Dagger Spray
does not install Conclude's card-play restriction.

A native lethal-row-member case verifies that later waves keep the chosen row,
skip defeated members, include the Boss once per wave and leave the other row's
resources unchanged. Weak and each affected target's Vulnerable are consumed
once for the grouped Attack. This is behavioral coverage, not learned transfer,
complete multiplayer behavior, full catalog coverage or general copy/replay
support. Instant reactive defenses and Poison/on-hit interactions still require
their own mechanic ports.
