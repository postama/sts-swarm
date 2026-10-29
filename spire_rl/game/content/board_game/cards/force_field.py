"""Force Field and upgrade; source: cards/BGBlue/BGForceField.java.

The printed card discounts by Powers currently in play. The pinned mod uses
its powersPlayedThisCombat counter instead.
"""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition(
    "BGForceField+", 3, (Effect(EffectType.GAIN_BLOCK, 4, Target.SELF),),
    cost_reduction_per_power_in_play=1,
)
CARD = CardDefinition(
    "BGForceField", 3, (Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),),
    upgrade=UPGRADED, cost_reduction_per_power_in_play=1,
)
