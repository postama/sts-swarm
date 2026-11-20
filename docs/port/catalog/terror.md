# Terror

Module: `Spire.Content.BoardGame.Cards.Terror`. Uncommon Silent Skill,
cost 1 in both versions. Apply 1 Vulnerable to a chosen living enemy; base
Exhausts, upgraded discards. The upgrade changes cleanup, not cost or token count.

Python `cards/terror.py` and inspected Java `BGGreen/BGTerror.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on costs, application amount,
kind, metadata and upgrade. Java applies `BGVulnerablePower`. Independent
printed-card verification remains pending. Shared cap, per-hit doubling and
Weak/Vulnerable cancellation follow rulebook v2.30 p.24.

The definition composes the shared Vulnerable effect and ordinary cleanup.
64 actual Python plays vary starting target Vulnerable 0/1/2/3, both versions,
player Block, draw restriction and two seeds. They compare resources, HP,
piles, RNG, previews, definitions and mechanics under renaming. Further tests
play Feel No Pain, Terror and two Twin Strikes. Only base Terror's Exhaust
queues Block; the next Attack consumes one Vulnerable and any player Weak,
with cancellation applied to both hits. The following Attack uses the remaining
unmodified hit arithmetic. Enemy Weak is not consumed by these player actions.
Other checks cover capped legal targets, defeated targets and zero-Energy
rejection for both definitions. Immunities and unported modifiers remain outside
coverage. Passing tests do not establish learned understanding.
