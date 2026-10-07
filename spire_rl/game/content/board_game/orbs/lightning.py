"""Lightning; source: orbs/BGLightning.java."""

from ....definitions import Effect, EffectType, OrbDefinition, Target

ORB = OrbDefinition(
    "BGLightning",
    passive_effects=(Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),),
    evoke_effects=(Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),),
)
