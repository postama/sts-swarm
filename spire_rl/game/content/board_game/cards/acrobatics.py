"""Acrobatics; source: cards/BGGreen/BGAcrobatics.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


UPGRADED = CardDefinition("BGAcrobatics+", 1, (
    Effect(EffectType.DRAW_CARDS, 4, Target.SELF),
    Effect(EffectType.DISCARD_CHOSEN_HAND, 1, Target.SELF),
), card_kind=CardKind.SKILL)

CARD = CardDefinition("BGAcrobatics", 1, (
    Effect(EffectType.DRAW_CARDS, 3, Target.SELF),
    Effect(EffectType.DISCARD_CHOSEN_HAND, 1, Target.SELF),
), upgrade=UPGRADED, card_kind=CardKind.SKILL)
