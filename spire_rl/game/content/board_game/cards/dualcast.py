"""Dualcast and upgrade; source: cards/BGBlue/BGDualcast.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

_EFFECTS = (Effect(EffectType.EVOKE_ORB, 2, Target.CHOSEN_ORB),)

UPGRADED = CardDefinition("BGDualcast+", 0, _EFFECTS)
CARD = CardDefinition("BGDualcast", 1, _EFFECTS, upgrade=UPGRADED)
