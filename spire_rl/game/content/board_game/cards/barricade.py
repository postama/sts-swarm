"""Barricade and upgrade; source: cards/BGRed/BGBarricade.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

_EFFECTS = (Effect(EffectType.GAIN_BARRICADE, 0, Target.SELF),)

UPGRADED = CardDefinition("BGBarricade+", 1, _EFFECTS, power=True)
CARD = CardDefinition("BGBarricade", 2, _EFFECTS, upgrade=UPGRADED, power=True)
