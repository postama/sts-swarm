"""Owner-relative Weak tokens; source: powers/BGWeakPower.java."""

from ....definitions import EffectType, PowerDefinition


POWER = PowerDefinition("BGWeakened", (), max_stacks=3,
                        status_effect=EffectType.APPLY_WEAK)
