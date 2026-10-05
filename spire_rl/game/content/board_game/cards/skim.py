"""Base Skim; source: cards/BGBlue/BGSkim.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition("BGSkim+", 1, (Effect(EffectType.DRAW_CARDS, 4, Target.SELF),))
CARD = CardDefinition(
    "BGSkim", 1, (Effect(EffectType.DRAW_CARDS, 3, Target.SELF),), upgrade=UPGRADED
)
