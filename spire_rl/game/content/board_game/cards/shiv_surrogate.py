"""Base and upgraded Shiv surrogate; source: cards/BGColorless/BGShivSurrogate.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGShivSurrogate+", 0, (Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),),
    exhaust=True, copyable=False,
)
CARD = CardDefinition(
    "BGShivSurrogate", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),),
    exhaust=True, copyable=False,
    upgrade=UPGRADED,
)
