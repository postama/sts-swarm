# Accuracy card

`Spire.Content.BoardGame.Cards.Accuracy` registers `BGAccuracy` and `BGAccuracy+`.
The base costs one Energy; the upgrade costs zero. Both are uncommon Silent
Powers that apply one stack of the [Accuracy Power](accuracy_power.md), then
keep their physical copy in the Power area. Multiple physical copies add stacks.
Neither the card nor the hit resolver dispatches on the display name.

Python `cards/accuracy.py`, imported English localization, and pinned
`cards/BGGreen/BGAccuracy.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on costs, one-stack application,
Power kind, character and rarity. Java's upgrade changes only the cost.
Independent printed-card verification remains pending; shared token behavior
and hit arithmetic follow the official rulebook and the separately documented
Power primitive.

`scripts.port_basic_card_fixtures accuracy_card` records 16 actual Python plays
across both variants, initial Block, draw restriction and seeds. The shared
catalog harness compares resources, zones, RNG, exact previews, serialized card
definitions and name-invariant mechanics. Native tests additionally verify
zero-Energy upgrade eligibility, base affordability, exact stack grants and
physical placement, two-copy stacking, a boosted Shiv followed by an unboosted
ordinary multi-hit, and persistence into the next turn with combat round trips.

This is reference behavior verification, not a claim of fresh printed-card
verification, complete Silent coverage or learned transfer. Potion/copy/replay
interactions and multiplayer component limits remain separate work.
