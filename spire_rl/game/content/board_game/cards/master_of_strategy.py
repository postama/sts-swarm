"""Base Master of Strategy; source: cards/BGColorless/BGMasterOfStrategy.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGMaster of Strategy+", 0,
    (Effect(EffectType.DRAW_CARDS, 4, Target.SELF),), exhaust=True,
)

CARD = CardDefinition(
    "BGMaster of Strategy", 0,
    (Effect(EffectType.DRAW_CARDS, 3, Target.SELF),), exhaust=True,
    upgrade=UPGRADED,
)
