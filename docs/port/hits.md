# Hit groups and attack modifiers

Authority: official rulebook v2.30 pp.14 and 24. Strength adds to every hit;
Weak subtracts one per hit; Vulnerable doubles each hit after bonuses. Weak
and Vulnerable cancel each other for an affected target. One Weak is removed
from the attacker and one Vulnerable from each affected target after the whole
multi-hit, not after each hit. Damage effects that are not hits do not inherit
these modifiers.

`Program.hits/4` explicitly groups an attacker, target collection, ordered
damage quantities and a repeat-count quantity. It snapshots amounts and ordinary
modifiers on entry, resolves each hit through the shared damage operation, keeps
individual hit consequences, then consumes tokens once. A group can cover
multiple targets. Targets are an explicit engine-selected collection; row/area
selection legality is still separate. Hit-before-debuff sequencing preserves new
Vulnerable tokens, including reapplication at the cap.

`scripts.port_hit_fixtures` generates 288 cases across player card plays and
enemy actions, including zero damage, multiple hits, Block, Strength, Weak,
Vulnerable and cancellation. 236 cases match Python; 52 have separately stored
official-rule expectations. Python `_take_enemy_turn` consumes Weak and Vulnerable
after each `DEAL_DAMAGE` effect, so some enemy multi-hits change damage or consume
too many tokens. Elixir follows the printed action-wide rule instead. Raw Python
results remain in fixtures; agreement is never claimed for corrected cases.

Tests also cover area groups, post-hit debuffs, distinction from ordinary damage,
definition-relative binding, serialization, deterministic previews and zero
repetition. A zero-count group declares an Attack with no hits: it consumes
Weak and affected targets' Vulnerable once, but creates no fake damage/hit
events. Omitting the group with `Program.repeat(0, ...)` remains a no-op.
This corrects the original zero-count assumption using rulebook v2.30 p.24's
attack-level token wording, Python Finisher's status cleanup and the pinned
Java `BGDamagePerAttackPlayedAction/WeakVulnCancel.WEAKVULN_ZEROHITS` path,
which explicitly procs those tokens and nothing else.

Outstanding: power/card/stance bonuses, incoming caps/prevention, instant
on-hit/on-death rules, fatal rescue, row choice, copying, statuses added during
a multi-hit, and all catalog conversions. Hit events are recorded and deferred;
this does not yet implement every timing exception for reactive defenses.
