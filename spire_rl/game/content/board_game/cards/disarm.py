"""Disarm and upgrade; source: cards/BGRed/BGDisarm.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGDisarm+", 1, (Effect(EffectType.APPLY_WEAK, 3, Target.ENEMY),), exhaust=True
)
CARD = CardDefinition(
    "BGDisarm", 1, (Effect(EffectType.APPLY_WEAK, 2, Target.ENEMY),),
    exhaust=True, upgrade=UPGRADED,
)
