# Simmering Fury Power

Module: `Spire.Content.BoardGame.Powers.SimmeringFury`, key
`BGSimmeringFuryPower`. The owner's normal hits gain one additional damage per
stack while the owner is in Wrath. It does not increase Strength, grant a
bonus in other stances, modify raw non-hit damage, affect incoming enemy hits
or increase Wrath's end-turn damage.

Python `powers/simmering_fury.py`, inspected pinned
`powers/BGSimmeringFuryPower.java` and `stances/BGWrathStance.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`, and imported card localization
support this behavior. Java stores the Power amount and implements its bonus
inside Wrath's normal-damage callback. Elixir instead declares a shared
conditional passive hit bonus, so neither the stance table nor hit resolver
dispatches on this Power's name. Independent printed-card verification remains
pending. Shared multi-hit, stance and token rules follow rulebook v2.30
pp.14/17/24.

The registered definition is tested against all 192 resource outcomes in the
shared [hit-bonus fixtures](../hit_bonuses.md), whose Python reference is this
Power's behavior on generic two-hit plays. This entity test compares resulting
damage, Block, token consumption, Energy, Strength and RNG through the shared
primitive; the earlier core test covers the complete generic card-play zones.
It is not a separate set of 192 newly generated card scenarios. Additional
checks verify live stacking/removal, inactive Calm, absence of installed
triggers, previews, worker exchange and mechanics invariance under renaming.
The core tests verify unchanged raw/incoming/end-turn damage and captured
amounts across hit groups.

The [playable card](simmering_fury_card.md) is converted separately. Other passive modifiers,
copy/replay, multiplayer and end-of-combat cleanup remain outside this coverage;
no learned transfer is claimed.
