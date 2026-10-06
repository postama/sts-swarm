"""BGFire Potion; source: potions/BGFirePotion.java."""

from ....definitions import Effect, EffectType, PotionDefinition, Target

POTION = PotionDefinition(
    "BGFire Potion", (Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY),)
)
