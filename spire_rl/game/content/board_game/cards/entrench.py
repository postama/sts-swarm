"""Entrench and upgrade; source: cards/BGRed/BGEntrench.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

_EFFECTS = (Effect(EffectType.DOUBLE_BLOCK, 0, Target.SELF),)

UPGRADED = CardDefinition("BGEntrench+", 1, _EFFECTS)
CARD = CardDefinition("BGEntrench", 1, _EFFECTS, exhaust=True, upgrade=UPGRADED)
