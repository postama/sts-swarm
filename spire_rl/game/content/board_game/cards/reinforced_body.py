"""Reinforced Body and upgrade; source: cards/BGBlue/BGReinforcedBody.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition("BGReinforcedBody+", -1, (
    Effect(EffectType.GAIN_BLOCK, 0, Target.SELF, x_amount_per_energy=1),
    Effect(EffectType.GAIN_BLOCK, 0, Target.SELF, x_amount_per_energy=1),
))

CARD = CardDefinition("BGReinforcedBody", -1, (
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF, x_amount_per_energy=1),
), min_x_energy=1, upgrade=UPGRADED)
