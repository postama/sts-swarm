"""Collect and upgrade; source: cards/BGPurple/BGCollect.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition("BGCollect+", 1, (
    Effect(EffectType.GAIN_MIRACLES, 3, Target.SELF),
), exhaust=True)

CARD = CardDefinition("BGCollect", 1, (
    Effect(EffectType.GAIN_MIRACLES, 2, Target.SELF),
), exhaust=True, upgrade=UPGRADED)
