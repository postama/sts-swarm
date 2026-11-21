# Distraction card

`Spire.Content.BoardGame.Cards.Distraction` provides `BGDistraction` and
`BGDistraction+`: uncommon Silent Powers costing two and one energy respectively.
Both apply two stacks of the [Distraction Power](distraction_power.md). The
upgrade changes only cost. The shared card lifecycle retains the physical copy
in the Power zone and records one Power-card play. Runtime stacks do not scale
the Power's fixed two Block; stacked-copy interpretation remains a source limit.

Python `cards/distraction.py` and pinned `cards/BGGreen/BGDistraction.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on costs, grant and upgrade.
Imported English text describes a once-per-turn token-placement trigger. Fresh
printed-card verification remains pending; reference agreement is not official
verification. Token eligibility and multiplayer attribution limits are recorded
with the Power.

`scripts.port_basic_card_fixtures distraction_card` executes 16 actual Python
plays spanning both versions, seeds, initial Block and draw restrictions. Shared
catalog checks compare resources, physical zones and RNG with previews and
serialization. Native checks reject insufficient energy for either version.
A combat replay verifies deferred Block after a Poison card's discard and play
fact, Power-zone persistence, and another eligible grant after the turn reset.
No new entity-specific engine operation or model token was added.
