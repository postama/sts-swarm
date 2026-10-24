"""Explosive Potion; source: potions/BGExplosivePotion.java.

Printed text selects one row, unlike the pinned Java all-enemies action.
"""

from ....definitions import Effect, EffectType, PotionDefinition, Target


POTION = PotionDefinition("BGExplosive Potion", (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY_ROW),
))
