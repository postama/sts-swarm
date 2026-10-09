"""Cloak and Dagger; source: cards/BGGreen/BGCloakAndDagger.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


UPGRADED = CardDefinition("BGCloakAndDagger+", 1, (
    Effect(EffectType.GAIN_SHIV, 2, Target.SELF),
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
), card_kind=CardKind.SKILL)

CARD = CardDefinition("BGCloakAndDagger", 1, (
    Effect(EffectType.GAIN_SHIV, 1, Target.SELF),
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
), upgrade=UPGRADED, card_kind=CardKind.SKILL)
