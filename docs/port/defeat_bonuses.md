# Defeat-conditioned bonuses

`Actor.minion` is an explicit boolean combat input corresponding to Python's
positive `is_minion` Power flag. `Condition.actor_flag(actor, :minion, value)`
reads it without naming an enemy definition or introducing a numerical token
for a category. Observations and worker exchange preserve the input; players
cannot be minions. It does not implement enemy definitions, summoning or phase
transitions. Development schema versions remain unchanged.

**Unresolved Feed qualification:** Python excludes minions from Feed's Strength
bonus. Imported English Feed text says "If this kills the enemy" without that
exclusion, and official v2.30 p.10 describes Summons as enemies. The examined
rulebook and written-source searches did not establish a Feed-specific
exception. The question has been raised with the user for an official written
clarification. Keeping the source classification explicit does not verify that
exclusion as a board-game rule or establish a mapping for every Summon.

The existing Python gap record also distinguishes Slime Boss's pending split
from Awakened One's first lethal phase. Those require the excluded Monster
systems and must not be claimed verified by ordinary actor-death tests.

`DefeatBonus` composes one ordinary player-to-enemy hit, an eligibility
predicate evaluated before that hit, and one atomic self benefit. It uses the
ordinary hit resolver, including Strength, Weak/Vulnerable, scoped card bonuses,
Block, defeat cleanup and hit facts. Only a fresh defeat reported by that hit
qualifies; low HP, a previously dead target or unrelated later Poison does not.
The benefit is part of the killing hit's result and can resolve at final victory.
Subsequent ordinary card text still stops at victory. Benefits are restricted
to positive atomic resource operations rather than arbitrary terminal programs.

The definition exposes the hit, benefit, predicate and their timing in structured
mechanics. Normal target, event-quantity and card/Power context binding apply
through the wrapper. Worker serialization preserves the rule on the unchanged
development schema, and no new mutable outcome accumulator is introduced.

The parameterized `defeat_bonus_fixtures` generator in
`scripts/port_hit_fixtures.py` uses actual `PlayCard` transitions and accepts
actual card definitions. Its 768 generic cases cover lethal/nonlethal/blocked
hits, modifiers, the Strength cap, explicit minion classification, additional
living enemies, final victory and controlled RNG. Raw source state is retained
beside the established official p.13 defeat-token cleanup correction. Native
tests also cover pre-hit predicate capture, no reward for an already-dead
target, scoped Apotheosis bonuses, invalid benefit shapes, previews and worker
exchange. Regenerate with `python -m scripts.port_hit_fixtures --defeat-bonus`.
