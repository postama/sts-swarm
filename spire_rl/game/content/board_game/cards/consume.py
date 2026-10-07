"""Consume and upgrade; source: cards/BGBlue/BGConsume.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

_EFFECTS = (Effect(EffectType.GAIN_ORB_EVOKE_BONUS, 1, Target.SELF),)

UPGRADED = CardDefinition("BGConsume+", 1, _EFFECTS, power=True)
CARD = CardDefinition("BGConsume", 2, _EFFECTS, power=True, upgrade=UPGRADED)
