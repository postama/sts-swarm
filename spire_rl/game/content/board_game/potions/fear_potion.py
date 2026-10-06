"""BGFearPotion; source: potions/BGFearPotion.java."""

from ....definitions import Effect, EffectType, PotionDefinition, Target

POTION = PotionDefinition(
    "BGFearPotion", (Effect(EffectType.APPLY_VULNERABLE, 1, Target.ENEMY),)
)
