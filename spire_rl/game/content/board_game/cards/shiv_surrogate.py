"""Base Shiv surrogate; source: cards/BGColorless/BGShivSurrogate.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

CARD = CardDefinition(
    "BGShivSurrogate", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),),
    exhaust=True,
)
