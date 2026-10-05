"""Blind and upgrade; source: cards/BGColorless/BGBlind.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGBlind+", 0, (Effect(EffectType.APPLY_WEAK, 2, Target.ENEMY),),
    exhaust=True,
)
CARD = CardDefinition(
    "BGBlind", 0, (Effect(EffectType.APPLY_WEAK, 1, Target.ENEMY),),
    exhaust=True, upgrade=UPGRADED,
)
