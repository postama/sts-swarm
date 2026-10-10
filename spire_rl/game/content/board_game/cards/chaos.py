"""Chaos and upgrade; source: cards/BGBlue/BGChaos.java and actions/BGChaosAction.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..orbs import DARK, FROST, LIGHTNING

_EFFECTS = (
    Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=LIGHTNING,
           min_enemy_roll=1, max_enemy_roll=2),
    Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=FROST,
           min_enemy_roll=3, max_enemy_roll=4),
    Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=DARK,
           min_enemy_roll=5, max_enemy_roll=6),
)

UPGRADED = CardDefinition("BGChaos+", 0, _EFFECTS)
CARD = CardDefinition("BGChaos", 1, _EFFECTS, upgrade=UPGRADED)
