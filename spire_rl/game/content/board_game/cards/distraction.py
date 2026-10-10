"""Distraction and upgrade; source: cards/BGGreen/BGDistraction.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers.distraction import POWER as DISTRACTION_POWER


_EFFECTS = (Effect(EffectType.APPLY_POWER, 2, Target.SELF,
                   power=DISTRACTION_POWER),)


UPGRADED = CardDefinition("BGDistraction+", 1, _EFFECTS, power=True)
CARD = CardDefinition("BGDistraction", 2, _EFFECTS,
                      power=True, upgrade=UPGRADED)
