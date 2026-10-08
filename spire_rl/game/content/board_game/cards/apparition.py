"""Apparition and upgrade; source: cards/BGColorless/BGApparition.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers import INVINCIBLE_PLAYER


_EFFECTS = (Effect(EffectType.APPLY_POWER, 1, Target.SELF,
                   power=INVINCIBLE_PLAYER),)

UPGRADED = CardDefinition("BGGhostly+", 1, _EFFECTS, exhaust=True)
CARD = CardDefinition("BGGhostly", 1, _EFFECTS, ethereal=True,
                      exhaust=True, upgrade=UPGRADED)
