"""Limit Break and upgrade; source: cards/BGRed/BGLimitBreak.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

_EFFECTS = (Effect(EffectType.DOUBLE_STRENGTH, 0, Target.SELF),)

UPGRADED = CardDefinition("BGLimit Break+", 1, _EFFECTS)
CARD = CardDefinition("BGLimit Break", 1, _EFFECTS, exhaust=True, upgrade=UPGRADED)
