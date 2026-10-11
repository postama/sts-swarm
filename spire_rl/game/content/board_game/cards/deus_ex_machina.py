"""Deus Ex Machina and upgrade; source: cards/BGPurple/BGDeusExMachina.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition("BGDeusExMachina+", 0, (
    Effect(EffectType.GAIN_MIRACLES, 3, Target.SELF),
), exhaust=True)

CARD = CardDefinition("BGDeusExMachina", 0, (
    Effect(EffectType.GAIN_MIRACLES, 2, Target.SELF),
), exhaust=True, upgrade=UPGRADED)
