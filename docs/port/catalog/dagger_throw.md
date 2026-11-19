# Dagger Throw

Module: `Spire.Content.BoardGame.Cards.DaggerThrow`. Common Silent Attack,
cost 1: deal 2 damage (3 upgraded), draw one card, then discard one card from
the resulting hand. The played card stays outside the hand until that choice
finishes. Damage, draw and manual discard reuse shared rules; no card-name
dispatch or new primitive is needed.

Python `cards/dagger_throw.py` and Java `cards/BGGreen/BGDaggerThrow.java`
at commit `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on costs, damage,
upgrade and effect order. Java confirms character and rarity. Independent
printed-card verification remains pending.

`scripts.port_dagger_throw_fixtures` records 96 actual Python plays covering
both versions, Strength/Weak/Vulnerable combinations, enemy Block, immediate
draw versus reshuffle, blocked draws and two RNG seeds. Every legal discard
selection is compared for damage, resources, hand/draw piles, RNG state and
manual-discard count. As with Survivor and Prepared, raw Python cleanup order
is preserved beside the corrected order: the chosen discard precedes the
played card's cleanup (rulebook p.12). This changes discard ordering, so the
fixtures are not claimed as unconditional raw parity.

Additional behavior tests cover immediate combat victory before draw/discard
(rulebook p.13), an empty hand with drawing blocked, and discarding a newly
drawn Reflex with After Image in play. Reflex and After Image share a reaction
window after the full printed program finishes; their order is selectable.
The interaction verifies one discard action, one Block and two later draws.
These Elixir interaction tests do not establish Python interaction parity.

Tests verify exact choice consequences, public chance boundaries during hidden
draws, serialized pending choices and reactions, structured card round trips,
and mechanics unchanged by renaming. These are correctness checks, not learned
transfer evidence.
