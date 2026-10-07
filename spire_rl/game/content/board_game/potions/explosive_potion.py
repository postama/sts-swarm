"""Explosive Potion; source: potions/BGExplosivePotion.java."""

from ....definitions import Effect, EffectType, PotionDefinition, Target


POTION = PotionDefinition("BGExplosive Potion", (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_ENEMIES),
))
