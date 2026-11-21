# Leg Sweep

`Spire.Content.BoardGame.Cards.LegSweep` registers uncommon Silent Skills
`BGLegSweep` and `BGLegSweep+`, both costing two energy. Gain three Block, then
apply one Weak to a chosen living enemy. The upgrade increases Block to four.
The ordered body composes ordinary typed Block and Weak effects; cleanup
discards the physical copy. No entity-specific engine rule is added.

Python `cards/leg_sweep.py` and pinned `cards/BGGreen/BGLegSweep.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` support cost, quantities, order and
upgrade. Fresh printed-card verification remains pending. The official player
Block cap is enforced by the shared resolver, separately from raw Python values.

`scripts.port_basic_card_fixtures leg_sweep` executes 16 Python plays across
both versions, initial Block, draw restrictions and seeds. Shared checks compare
resources, zones and RNG, with raw Python Block and corrected capped expectations,
previews, serialization and name-independent mechanics. Native checks reject
insufficient energy and cover capped Block plus Weak zero/two/three on one of
two enemies. Block-event predicates see the state before Weak is added, but
their bodies and Distraction wait until the card has finished and discarded.
Only actual token additions trigger Distraction, and its extra Block cannot
exceed the shared cap. Incoming Block bonuses, unported cost overrides and
multiplayer attribution remain separate mechanics; these correctness tests
do not demonstrate learned transfer.
