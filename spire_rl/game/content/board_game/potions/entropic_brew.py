"""BGEntropicBrew; source: potions/BGEntropicBrew.java."""

from ....definitions import Effect, EffectType, PotionDefinition, Target

POTION = PotionDefinition(
    "BGEntropicBrew", (Effect(EffectType.GAIN_RANDOM_POTIONS, 2, Target.SELF),)
)
