"""Charge Battery and upgrade; source: cards/BGBlue/BGChargeBattery.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

_ENERGY = Effect(EffectType.GAIN_ENERGY, 1, Target.SELF, min_orbs=3)

UPGRADED = CardDefinition("BGChargeBattery+", 1, (
    Effect(EffectType.GAIN_BLOCK, 3, Target.SELF), _ENERGY,
))
CARD = CardDefinition("BGChargeBattery", 1, (
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF), _ENERGY,
), upgrade=UPGRADED)
