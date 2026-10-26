"""BGBlock Potion; source: potions/BGBlockPotion.java."""

from ....definitions import Effect, EffectType, PotionDefinition, Target

POTION = PotionDefinition(
    "BGBlock Potion", (Effect(EffectType.GAIN_BLOCK, 2, Target.ANY_PLAYER),)
)
