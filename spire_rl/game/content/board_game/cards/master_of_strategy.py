"""Base Master of Strategy; source: cards/BGColorless/BGMasterOfStrategy.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

CARD = CardDefinition(
    "BGMaster of Strategy", 0,
    (Effect(EffectType.DRAW_CARDS, 3, Target.SELF),), exhaust=True,
)
