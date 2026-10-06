"""BGWeak_Potion; source: potions/BGWeakenPotion.java."""

from ....definitions import Effect, EffectType, PotionDefinition, Target

POTION = PotionDefinition(
    "BGWeak_Potion", (Effect(EffectType.APPLY_WEAK, 2, Target.ENEMY),)
)
