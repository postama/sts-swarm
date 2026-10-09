"""Blur; source: cards/BGGreen/BGBlur.java, actions/BGGainBlockIfDiscardAction.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


UPGRADED = CardDefinition("BGBlur+", 1, (
    Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),
    Effect(EffectType.GAIN_BLOCK_IF_DISCARDED_THIS_TURN, 1, Target.SELF),
), card_kind=CardKind.SKILL)

CARD = CardDefinition("BGBlur", 1, (
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
    Effect(EffectType.GAIN_BLOCK_IF_DISCARDED_THIS_TURN, 1, Target.SELF),
), upgrade=UPGRADED, card_kind=CardKind.SKILL)
