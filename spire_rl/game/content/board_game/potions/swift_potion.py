"""BGSwift Potion; source: potions/BGSwiftPotion.java."""

from ....definitions import Effect, EffectType, PotionDefinition, Target

POTION = PotionDefinition(
    "BGSwift Potion", (Effect(EffectType.DRAW_CARDS, 3, Target.SELF),)
)
