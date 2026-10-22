"""Stone Calendar; source: relics/BGStoneCalendar.java."""

from ....definitions import (DamageKind, Effect, EffectType, RelicDefinition,
                             Target, Trigger, TriggeredEffect)


_DAMAGE = Effect(EffectType.DEAL_DAMAGE, 4, Target.CHOSEN_ENEMY,
                 damage_kind=DamageKind.THORNS)

RELIC = RelicDefinition("BGStoneCalendar", (
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 4, Target.CHOSEN_ENEMY,
               min_enemy_roll=4, max_enemy_roll=4, damage_kind=DamageKind.THORNS),
    )),
), die_ability_effects=(_DAMAGE,), usable_as_payment=True, price=7)
