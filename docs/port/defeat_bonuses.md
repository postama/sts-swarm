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
