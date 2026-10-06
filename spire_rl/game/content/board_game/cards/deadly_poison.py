"""Deadly Poison and upgrade; source: cards/BGGreen/BGDeadlyPoison.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

_EFFECTS = (Effect(EffectType.APPLY_POISON, 1, Target.ENEMY),)

UPGRADED = CardDefinition("BGDeadlyPoison+", 0, _EFFECTS)
CARD = CardDefinition("BGDeadlyPoison", 1, _EFFECTS, upgrade=UPGRADED)
