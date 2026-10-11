"""Spiker Thorns; Source: powers/BGSpikerPower.java.

The deferred reflection models the transient BGSpikerProccedPower as well.
"""

from ....definitions import (DamageKind, Effect, EffectType, PowerDefinition,
                             Target, Trigger, TriggeredEffect)


POWER = PowerDefinition("BGSpiker", (), (
    TriggeredEffect(Trigger.PLAYER_NORMAL_ATTACK, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER,
               damage_kind=DamageKind.THORNS),
    ), scale_with_power_stacks=True, defer_to_action_end=True,
        replace_deferred_from_same_source=True),
), max_stacks=5)
