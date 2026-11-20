# Feel No Pain card

Module: `Spire.Content.BoardGame.Cards.FeelNoPain`. Uncommon Ironclad Power,
cost 1 (0 upgraded). Both apply one stack of the shared Feel No Pain ability
and place the physical card in Powers. The upgrade changes cost, not Block.

Python `cards/feel_no_pain.py` and inspected Java `cards/BGRed/BGFeelNoPain.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, upgrade and
applied amount. The Java card delegates to external `FeelNoPainPower`, whose
implementation was not inspected. See [Power evidence](feel_no_pain_power.md)
for callback sources and the official Block-cap correction. Independent
printed-card verification remains pending.

16 actual Python plays verify payment, placement and unchanged resources/piles
before any Exhaust. Elixir tests additionally play two distinct physical copies
to verify stack accumulation and the zero-Energy upgrade. A sequence plays
Feel No Pain, Dark Embrace and Fiend Fire: two hand copies and Fiend Fire itself
Exhaust before their Block/draw/Energy reactions resolve. Sentinel grants Energy,
Dark Embrace draws Body Slam, and Body Slam's later hit reads the 3 Block gained
from Feel No Pain. Pending reactions round-trip through state serialization.
Previews, definitions and mechanics under renaming use the standard fixture
harness. Full combat replay, end-of-combat cleanup and unported modifiers remain
outside these checks; no learning is tested.
