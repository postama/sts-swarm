"""Rage and upgrade; source: cards/BGRed/BGRage.java and actions/BGRageAction.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

_EFFECTS = (Effect(EffectType.GAIN_BLOCK_PER_ATTACK_IN_HAND, 1, Target.SELF),)

UPGRADED = CardDefinition("BGRage+", 0, _EFFECTS)
CARD = CardDefinition("BGRage", 1, _EFFECTS, upgrade=UPGRADED)
