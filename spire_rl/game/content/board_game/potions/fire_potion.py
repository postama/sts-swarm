"""BGFire Potion; source: potions/BGFirePotion.java."""

from ....definitions import DamageKind, Effect, EffectType, PotionDefinition, Target

POTION = PotionDefinition(
    "BGFire Potion", (Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY,
                             damage_kind=DamageKind.THORNS),)
)
