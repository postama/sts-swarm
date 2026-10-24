"""Spiker Thorns; source: powers/BGSpikerPower.java.

The delayed reflection also represents source: powers/BGSpikerProccedPower.java.
It reacts to normal-damage Attacks and skips the hit if combat ends.
"""

from ....definitions import (DamageKind, Effect, EffectType, PowerDefinition,
                             Target, Trigger, TriggeredEffect)


POWER = PowerDefinition("BGSpiker", (), (
    TriggeredEffect(Trigger.ENEMY_NORMAL_DAMAGE_RECEIVED, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER,
               damage_kind=DamageKind.THORNS),
    ), scale_with_power_stacks=True, requires_living_enemy=True,
        requires_attack=True,
        defer_to_action_end=True,
        replace_deferred_from_same_source=True),
), max_stacks=5)
