"""Base and upgraded Dash; source: cards/BGGreen/BGDash.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGDash+", 2, (Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY), Effect(EffectType.GAIN_BLOCK, 3, Target.SELF))
)
CARD = CardDefinition(
    "BGDash", 2, (Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY), Effect(EffectType.GAIN_BLOCK, 2, Target.SELF)),
    upgrade=UPGRADED,
)
