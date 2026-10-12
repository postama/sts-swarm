"""Starter-card effectiveness; Source: powers/BGApotheosisPower.java."""

from ....definitions import CardTag, Effect, EffectType, PowerDefinition, Target


POWER = PowerDefinition("BGApotheosisPower", (
    Effect(EffectType.GAIN_CARD_DAMAGE_BONUS, 1, Target.SELF,
           required_card_tag=CardTag.STARTER_STRIKE),
    Effect(EffectType.GAIN_CARD_BLOCK_BONUS, 1, Target.SELF,
           required_card_tag=CardTag.STARTER_DEFEND),
))
