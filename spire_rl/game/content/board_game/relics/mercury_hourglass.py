"""Mercury Hourglass; source: relics/BGMercuryHourglass.java."""

from ....definitions import (DamageKind, Effect, EffectType, RelicDefinition,
                             Target, Trigger, TriggeredEffect)


_DAMAGE = Effect(EffectType.DEAL_DAMAGE, 1, Target.ALL_ENEMIES,
                 damage_kind=DamageKind.THORNS)

RELIC = RelicDefinition("BGMercury Hourglass", (
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ALL_ENEMIES,
               min_enemy_roll=1, max_enemy_roll=2, damage_kind=DamageKind.THORNS),
    )),
), die_ability_effects=(_DAMAGE,), die_two_compatible=True, usable_as_payment=True, price=6)
