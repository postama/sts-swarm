"""Base and upgraded Swift Strike; source: cards/BGColorless/BGSwiftStrike.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGSwift Strike+", 0, (Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),), strike=True
)
CARD = CardDefinition(
    "BGSwift Strike", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),),
    upgrade=UPGRADED, strike=True,
)
