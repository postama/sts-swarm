"""Spiker Thorns; source: powers/BGSpikerPower.java.

The delayed reflection also represents source: powers/BGSpikerProccedPower.java.
It reacts to Attacks targeted at Spiker and skips the hit if combat ends.
"""

from ....definitions import (DamageKind, Effect, EffectType, PowerDefinition,
                             Target, Trigger, TriggeredEffect)


POWER = PowerDefinition("BGSpiker", (), (
    TriggeredEffect(Trigger.ATTACK_EFFECT_TARGETED_ENEMY, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER,
               damage_kind=DamageKind.THORNS),
    ), scale_with_power_stacks=True, requires_combat_continuing=True,
        defer_to_action_end=True,
        replace_deferred_from_same_source=True),
), max_stacks=5)
