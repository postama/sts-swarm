"""Machine Learning and upgrade; source: cards/BGBlue/BGMachineLearning.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

_EFFECTS = (Effect(EffectType.GAIN_DRAW_PER_TURN, 1, Target.SELF),)

UPGRADED = CardDefinition("BGMachineLearning+", 0, _EFFECTS, power=True)
CARD = CardDefinition("BGMachineLearning", 1, _EFFECTS, power=True,
                      upgrade=UPGRADED)
