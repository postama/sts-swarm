"""The Boot; source: relics/BGTheBoot.java."""

from ....definitions import (DamageKind, Effect, EffectType, RelicDefinition,
                             Target, Trigger, TriggeredEffect)


RELIC = RelicDefinition("BGTheBoot", (
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.CHOSEN_ENEMY,
               min_enemy_roll=4, max_enemy_roll=6,
               damage_kind=DamageKind.THORNS),
    )),
), die_ability_effects=(
    Effect(EffectType.DEAL_DAMAGE, 1, Target.CHOSEN_ENEMY,
           damage_kind=DamageKind.THORNS),
), usable_as_payment=True, price=5)
