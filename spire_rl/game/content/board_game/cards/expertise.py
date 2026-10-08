"""Expertise and upgrade; source: cards/BGGreen/BGExpertise.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition("BGExpertise+", 1, (
    Effect(EffectType.DRAW_TO_HAND_SIZE, 7, Target.SELF),
))
CARD = CardDefinition("BGExpertise", 1, (
    Effect(EffectType.DRAW_TO_HAND_SIZE, 6, Target.SELF),
), upgrade=UPGRADED)
