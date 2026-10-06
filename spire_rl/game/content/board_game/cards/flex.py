"""Flex and upgrade; source: cards/BGRed/BGFlex.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

_EFFECTS = (Effect(EffectType.GAIN_TEMP_STRENGTH, 1, Target.SELF),)

UPGRADED = CardDefinition("BGFlex+", 0, _EFFECTS)
CARD = CardDefinition("BGFlex", 0, _EFFECTS, exhaust=True, upgrade=UPGRADED)
