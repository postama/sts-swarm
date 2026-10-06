"""BGBloodPotion; source: potions/BGBloodPotion.java."""

from ....definitions import Effect, EffectType, PotionDefinition, Target

POTION = PotionDefinition(
    "BGBloodPotion", (Effect(EffectType.HEAL, 2, Target.SELF),)
)
