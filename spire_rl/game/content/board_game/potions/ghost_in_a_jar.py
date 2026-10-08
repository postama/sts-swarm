"""Ghost in a Jar; source: potions/BGGhostInAJar.java."""

from ....definitions import Effect, EffectType, PotionDefinition, Target
from ..powers import INVINCIBLE_PLAYER


POTION = PotionDefinition("BGGhostInAJar", (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=INVINCIBLE_PLAYER),
))
