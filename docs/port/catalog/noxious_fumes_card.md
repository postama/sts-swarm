# Noxious Fumes card

`Spire.Content.BoardGame.Cards.NoxiousFumes` provides uncommon Silent Powers
`BGNoxiousFumes` and `BGNoxiousFumes+`, both costing one energy. The base applies
one stack of the [single-target Power](noxious_fumes_power.md); the upgrade
applies one stack of the [chosen-row Power](noxious_fumes_area_power.md). Neither
applies Poison during the card play. Physical copies remain in the Power zone,
and their distinct runtime abilities coexist in the ordinary turn-start window.

Python `cards/noxious_fumes.py` and pinned `cards/BGGreen/BGNoxiousFumes.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` support the cost and separate
Power grants. Java substitutes the single-target Power in Shield and Spear
because its area Power cannot choose a row. Elixir uses the recorded printed
chosen-row correction for every encounter and does not reproduce that workaround.
Fresh printed-card verification remains pending; the Power notes distinguish
reference behavior, recorded printed evidence and the user-selected scarcity
convention.

`scripts.port_basic_card_fixtures noxious_fumes_card` executes 16 Python plays
across both versions, seeds, initial Block and draw restrictions. Shared checks
compare resources, zones and RNG, plus previews and worker exchange. Native
checks reject zero-energy plays. A combat replay verifies no immediate Poison,
physical persistence, separate stack entries, and the next turn's post-die
enemy/row choices in either ability order. Serialized choices produce identical
outcomes and exact previews, including the Boss once in the row effect. These
correctness checks do not establish learned transfer or full catalog coverage.
