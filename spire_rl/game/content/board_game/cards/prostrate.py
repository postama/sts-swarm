"""Prostrate and upgrade; source: cards/BGPurple/BGProstrate.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition("BGProstrate+", 1, (
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
    Effect(EffectType.GAIN_MIRACLES, 1, Target.SELF),
))

CARD = CardDefinition("BGProstrate", 1, (
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    Effect(EffectType.GAIN_MIRACLES, 1, Target.SELF),
), upgrade=UPGRADED)
