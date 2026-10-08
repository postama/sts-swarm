"""Stack and upgrade; source: cards/BGBlue/BGStack.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition("BGStack+", 1, (
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF, bonus_per_orb=1),
))
CARD = CardDefinition("BGStack", 1, (
    Effect(EffectType.GAIN_BLOCK, 0, Target.SELF, bonus_per_orb=1),
), upgrade=UPGRADED)
