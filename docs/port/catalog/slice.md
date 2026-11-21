# Slice

`Spire.Content.BoardGame.Cards.Slice` registers `BGSlice` and `BGSlice+`.
Both are zero-Energy common Silent Attacks targeting one living enemy. The base
deals one damage; the upgrade deals two. Either gains one additional damage
when its owner currently holds at least one Shiv. Holding five gives the same
bonus as holding one. Slice does not spend a token and is an ordinary card hit,
so token-only Accuracy bonuses do not apply.

The definition composes a typed Shiv resource read, count comparison,
conditional damage quantity, addition and shared hit group. The live condition
is evaluated with the other hit quantities. It uses neither a surrogate relic
identity nor a card-name branch. Strength, stance, Weak, Vulnerable, Block and
Attack/card completion retain their shared behavior.

Python `cards/slice.py` and its `bonus_if_shivs` resolver, imported English
localization, and pinned `cards/BGGreen/BGSlice.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on the values, held-token test,
cost, targeting and metadata. Java checks for a positive token count when
calculating damage. Independent printed-card verification remains pending.
Shared hit and Shiv rules retain the official rulebook authority documented
with those primitives.

`scripts.port_slice_fixtures` records 192 actual Python plays across both
variants, held pools 0/1/5, Strength, Weak, Vulnerable, Block and two seeds.
Tests compare resources, unchanged token counts, Attack/card counters, piles
and RNG, with exact previews, serialized cards/states and name-invariant
mechanics. Native tests play Accuracy and Blade Dance, use Slice while holding
tokens, spend both tokens, and play another Slice to verify the bonus disappears.
Other checks cover owner isolation and the preserved numeric conditional tree.

This does not establish fresh printed-card verification, full Silent coverage,
multiplayer component sharing, potion/copy/replay behavior or learned transfer.
