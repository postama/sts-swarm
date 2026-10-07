"""Fission and upgrade; source: cards/BGBlue/BGFission.java, actions/BGFissionAction.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

_PER_ORB = (Effect(EffectType.GAIN_ENERGY, 1, Target.SELF),
            Effect(EffectType.DRAW_CARDS, 1, Target.SELF))

UPGRADED = CardDefinition("BGFission+", 0, (
    Effect(EffectType.EVOKE_ALL_ORBS, 0, Target.SELF,
           per_orb_effects=_PER_ORB),
), exhaust=True)
CARD = CardDefinition("BGFission", 0, (
    Effect(EffectType.REMOVE_ALL_ORBS, 0, Target.SELF,
           per_orb_effects=_PER_ORB),
), exhaust=True, upgrade=UPGRADED)
