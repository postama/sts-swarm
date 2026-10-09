"""Survivor; source: cards/BGGreen/BGSurvivor.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


UPGRADED = CardDefinition("BGSurvivor+", 1, (
    Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),
    Effect(EffectType.DISCARD_CHOSEN_HAND, 1, Target.SELF),
), card_kind=CardKind.SKILL)

CARD = CardDefinition("BGSurvivor", 1, (
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
    Effect(EffectType.DISCARD_CHOSEN_HAND, 1, Target.SELF),
), upgrade=UPGRADED, card_kind=CardKind.SKILL)
