"""Defragment and upgrade; source: cards/BGBlue/BGDefragment.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

_EFFECTS = (Effect(EffectType.GAIN_ORB_PASSIVE_BONUS, 1, Target.SELF),)

UPGRADED = CardDefinition("BGDefragment+", 3, _EFFECTS, power=True)
CARD = CardDefinition("BGDefragment", 3, _EFFECTS, ethereal=True, power=True,
                      upgrade=UPGRADED)
