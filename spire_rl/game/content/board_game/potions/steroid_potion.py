"""Steroid Potion; source: potions/BGSteroidPotion.java."""

from ....definitions import Effect, EffectType, PotionDefinition, Target

POTION = PotionDefinition(
    "BGSteroidPotion", (Effect(EffectType.GAIN_TEMP_STRENGTH, 1, Target.SELF),)
)
