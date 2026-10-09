"""Escape Plan; source: cards/BGGreen/BGEscapePlan.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


UPGRADED = CardDefinition("BGEscapePlan+", 0, (
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
), card_kind=CardKind.SKILL)

CARD = CardDefinition("BGEscapePlan", 0, (
    Effect(EffectType.DRAW_ONE_GAIN_BLOCK_IF_SKILL, 1, Target.SELF),
), upgrade=UPGRADED, card_kind=CardKind.SKILL)
