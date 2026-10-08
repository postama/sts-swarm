"""Sentinel and upgrade; source: cards/BGRed/BGSentinel.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition("BGSentinel+", 1, (
    Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),
), on_exhaust_effects=(Effect(EffectType.GAIN_ENERGY, 3, Target.SELF),))
CARD = CardDefinition("BGSentinel", 1, (
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
), on_exhaust_effects=(Effect(EffectType.GAIN_ENERGY, 2, Target.SELF),),
    upgrade=UPGRADED)
