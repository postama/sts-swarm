"""Third Eye and upgrade; source: cards/BGPurple/BGThirdEye.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition("BGThirdEye+", 1, (
    Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),
    Effect(EffectType.SCRY, 5, Target.SELF),
))

CARD = CardDefinition("BGThirdEye", 1, (
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
    Effect(EffectType.SCRY, 3, Target.SELF),
), upgrade=UPGRADED)
