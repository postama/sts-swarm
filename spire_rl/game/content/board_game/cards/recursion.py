"""Recursion and upgrade; source: cards/BGBlue/BGRecursion.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

_EFFECTS = (Effect(EffectType.RECURSE_ORB, 1, Target.CHOSEN_ORB),)

UPGRADED = CardDefinition("BGRecursion+", 0, _EFFECTS)
CARD = CardDefinition("BGRecursion", 1, _EFFECTS, upgrade=UPGRADED)
