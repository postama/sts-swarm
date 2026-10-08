"""Reprogram and upgrade; source: cards/BGBlue/BGReprogram.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


_EFFECTS = (
    Effect(EffectType.GAIN_STRENGTH, 1, Target.SELF),
    Effect(EffectType.REMOVE_ALL_ORBS, 0, Target.SELF),
)

UPGRADED = CardDefinition("BGReprogram+", 0, _EFFECTS)
CARD = CardDefinition("BGReprogram", 1, _EFFECTS, upgrade=UPGRADED)
