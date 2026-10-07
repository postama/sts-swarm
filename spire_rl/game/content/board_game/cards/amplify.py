"""Amplify and upgrade; source: cards/BGBlue/BGAmplify.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers import AMPLIFY

UPGRADED = CardDefinition("BGAmplify+", 1, (
    Effect(EffectType.APPLY_POWER, 5, Target.SELF, power=AMPLIFY),
), power=True, exhaust=True)
CARD = CardDefinition("BGAmplify", 1, (
    Effect(EffectType.APPLY_POWER, 3, Target.SELF, power=AMPLIFY),
), power=True, exhaust=True, upgrade=UPGRADED)
