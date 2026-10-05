"""Base Backflip; source: cards/BGGreen/BGBackflip.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

CARD = CardDefinition(
    "BGBackflip", 1, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
        Effect(EffectType.DRAW_CARDS, 2, Target.SELF),
    )
)
