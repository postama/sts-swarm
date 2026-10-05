"""Base Finesse; source: cards/BGColorless/BGFinesse.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

CARD = CardDefinition(
    "BGFinesse", 0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
    ), exhaust=True,
)
