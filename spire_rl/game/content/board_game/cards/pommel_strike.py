"""Base Pommel Strike; source: cards/BGRed/BGPommelStrike.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGPommel Strike+", 1, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
        Effect(EffectType.DRAW_CARDS, 2, Target.SELF),
    ), strike=True
)

CARD = CardDefinition(
    "BGPommel Strike", 1, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
    ), upgrade=UPGRADED, strike=True,
)
