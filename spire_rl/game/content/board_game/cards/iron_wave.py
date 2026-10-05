"""Base Iron Wave; source: cards/BGRed/BGIronWave.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

CARD = CardDefinition(
    "BGIron Wave", 1, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    )
)
