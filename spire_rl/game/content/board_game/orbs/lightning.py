"""Lightning; source: orbs/BGLightning.java."""

from ....definitions import DamageKind, Effect, EffectType, OrbDefinition, Target

ORB = OrbDefinition(
    "BGLightning",
    passive_effects=(Effect(EffectType.DEAL_DAMAGE, 1, Target.CHOSEN_ENEMY,
                            damage_kind=DamageKind.THORNS),),
    evoke_effects=(Effect(EffectType.DEAL_DAMAGE, 2, Target.CHOSEN_ENEMY,
                          damage_kind=DamageKind.THORNS),),
)
