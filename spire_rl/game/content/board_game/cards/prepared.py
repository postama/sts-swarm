"""Prepared; source: cards/BGGreen/BGPrepared.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


UPGRADED = CardDefinition("BGPrepared+", 0, (
    Effect(EffectType.DRAW_CARDS, 2, Target.SELF),
    Effect(EffectType.DISCARD_CHOSEN_HAND, 2, Target.SELF),
), card_kind=CardKind.SKILL)

CARD = CardDefinition("BGPrepared", 0, (
    Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
    Effect(EffectType.DISCARD_CHOSEN_HAND, 1, Target.SELF),
), upgrade=UPGRADED, card_kind=CardKind.SKILL)
