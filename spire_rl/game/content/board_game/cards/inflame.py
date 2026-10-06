"""Inflame and upgrade; source: cards/BGRed/BGInflame.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

_EFFECTS = (Effect(EffectType.GAIN_STRENGTH, 1, Target.SELF),)

UPGRADED = CardDefinition("BGInflame+", 1, _EFFECTS, power=True)
CARD = CardDefinition("BGInflame", 2, _EFFECTS, upgrade=UPGRADED, power=True)
