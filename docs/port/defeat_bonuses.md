# Defeat-conditioned bonuses

**Feed correction from user clarification:** The user confirmed that Feed's
Strength bonus applies to summoned enemies. Imported English Feed text says
"If this kills the enemy" without a minion exception, and official v2.30 p.10
describes Summons as enemies. The native definition therefore does not exclude
summoned enemies. This is recorded as a user clarification, not an independently
located official erratum. Fresh printed numerical verification remains pending.

Python's minion classification is retained in fixture context so the raw
exclusion remains visible. No minion flag or actor-category predicate is needed
in the native runtime for Feed; the provisional input added during investigation
was removed after the clarification.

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
hits, modifiers, the Strength cap, parameterized eligibility, additional
living enemies, final victory and controlled RNG. Raw source state is retained
beside the established official p.13 defeat-token cleanup correction. Generic
probe eligibility is parameterized directly; actual Feed fixtures remove only
the source exclusion and run the same Python engine transition again. Native
tests also cover pre-hit predicate capture, no reward for an already-dead
target, scoped Apotheosis bonuses, invalid benefit shapes, previews and worker
exchange. Regenerate with `python -m scripts.port_hit_fixtures --defeat-bonus`.

Feed and its upgrade compose this primitive with three damage, a one/two
Strength benefit, one Energy and physical Exhaust. There is no minion exclusion.
The shared generator's `--card feed` mode verifies 1,536 source scenarios,
including the clarified summoned-enemy reward. It retains raw source state and
runs an equivalent actual Python transition with only the contradictory
`excludes_minion` flag removed. Native tests verify a following Strike uses the
new Strength, a later Poison death does not award it, and Havoc's free Feed can
award it at final victory before both nested cleanups complete. No Monster
phase system has been started or claimed verified.
