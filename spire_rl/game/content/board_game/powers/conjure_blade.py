"""Conjure Blade's starter-Strike bonus; Source: powers/BGConjureBladePower.java."""

from ....definitions import CardTag, Effect, EffectType, PowerDefinition, Target


POWER = PowerDefinition("BGConjureBladePower", (
    Effect(EffectType.GAIN_CARD_DAMAGE_BONUS, 1, Target.SELF,
           required_card_tag=CardTag.STARTER_STRIKE),
))
