"""Rupture and upgrade; source: cards/BGRed/BGRupture.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

_EFFECTS = (
    Effect(EffectType.LOSE_HP, 1, Target.SELF),
    Effect(EffectType.GAIN_STRENGTH, 1, Target.SELF),
)

UPGRADED = CardDefinition("BGRupture+", 0, _EFFECTS)
CARD = CardDefinition("BGRupture", 1, _EFFECTS, upgrade=UPGRADED)
