"""Blade Dance; source: cards/BGGreen/BGBladeDance.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


UPGRADED = CardDefinition("BGBladeDance+", 1, (
    Effect(EffectType.GAIN_SHIV, 3, Target.SELF),
), card_kind=CardKind.SKILL)

CARD = CardDefinition("BGBladeDance", 1, (
    Effect(EffectType.GAIN_SHIV, 2, Target.SELF),
), upgrade=UPGRADED, card_kind=CardKind.SKILL)
