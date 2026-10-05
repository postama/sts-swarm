"""Base Flash of Steel; source: cards/BGColorless/BGFlashOfSteel.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

CARD = CardDefinition(
    "BGFlash of Steel", 0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
    ), exhaust=True,
)
