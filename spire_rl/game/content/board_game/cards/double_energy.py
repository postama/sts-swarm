"""Double Energy and upgrade; source: cards/BGBlue/BGDoubleEnergy.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

_EFFECTS = (Effect(EffectType.MULTIPLY_ENERGY, 2, Target.SELF),)

UPGRADED = CardDefinition("BGDoubleEnergy+", 0, _EFFECTS, exhaust=True)
CARD = CardDefinition("BGDoubleEnergy", 1, _EFFECTS, exhaust=True,
                      upgrade=UPGRADED)
