"""Metallicize and upgrade; source: cards/BGRed/BGMetallicize.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

_EFFECTS = (Effect(EffectType.GAIN_METALLICIZE, 1, Target.SELF),)

UPGRADED = CardDefinition("BGMetallicize+", 0, _EFFECTS, power=True)
CARD = CardDefinition("BGMetallicize", 1, _EFFECTS, upgrade=UPGRADED, power=True)
