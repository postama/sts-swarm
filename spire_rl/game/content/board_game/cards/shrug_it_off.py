"""Base Shrug It Off; source: cards/BGRed/BGShrugItOff.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGShrug It Off+", 1, (
        Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
    )
)

CARD = CardDefinition(
    "BGShrug It Off", 1, (
        Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
    ), upgrade=UPGRADED,
)
