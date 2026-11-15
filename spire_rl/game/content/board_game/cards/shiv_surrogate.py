"""Base and upgraded Shiv surrogate; source: cards/BGColorless/BGShivSurrogate.java."""

from ....definitions import CardDefinition, CardTag, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGShivSurrogate+", 0, (Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),),
    tags=(CardTag.SHIV,),
    exhaust=True, copyable=False, copyable_by_history=True,
)
CARD = CardDefinition(
    "BGShivSurrogate", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),),
    tags=(CardTag.SHIV,),
    exhaust=True, copyable=False, copyable_by_history=True,
    upgrade=UPGRADED,
)
