"""Base Dash; source: cards/BGGreen/BGDash.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

CARD = CardDefinition(
    "BGDash", 2, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
        Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
    )
)
