"""Riddle with Holes; source: cards/BGGreen/BGRiddleWithHoles.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


UPGRADED = CardDefinition("BGRiddleWithHoles+", 2, (
    Effect(EffectType.GAIN_SHIV, 5, Target.SELF),
), card_kind=CardKind.SKILL)

CARD = CardDefinition("BGRiddleWithHoles", 2, (
    Effect(EffectType.GAIN_SHIV, 4, Target.SELF),
), upgrade=UPGRADED, card_kind=CardKind.SKILL)
