"""BGEnergy Potion; source: potions/BGEnergyPotion.java."""

from ....definitions import Effect, EffectType, PotionDefinition, Target

POTION = PotionDefinition(
    "BGEnergy Potion", (Effect(EffectType.GAIN_ENERGY, 2, Target.SELF),)
)
