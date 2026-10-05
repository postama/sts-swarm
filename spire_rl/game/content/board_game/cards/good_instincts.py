"""Base and upgraded Good Instincts; source: cards/BGColorless/BGGoodInstincts.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGGood Instincts+", 0, (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),)
)
CARD = CardDefinition(
    "BGGood Instincts", 0, (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),),
    upgrade=UPGRADED,
)
