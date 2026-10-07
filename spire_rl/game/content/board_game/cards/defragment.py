"""Defragment and upgrade; source: cards/BGBlue/BGDefragment.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers import ORB_END_OF_TURN

_EFFECTS = (Effect(EffectType.APPLY_POWER, 1, Target.SELF,
                   power=ORB_END_OF_TURN),)

UPGRADED = CardDefinition("BGDefragment+", 3, _EFFECTS, power=True)
CARD = CardDefinition("BGDefragment", 3, _EFFECTS, ethereal=True, power=True,
                      upgrade=UPGRADED)
