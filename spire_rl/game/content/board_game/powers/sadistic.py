"""Sadistic Nature; source: powers/BGSadisticPower.java."""

from ....definitions import (DamageKind, Effect, EffectType, PowerDefinition,
                             Target, Trigger, TriggeredEffect)


POWER = PowerDefinition("BGSadisticPower", (), triggered_effects=(
    TriggeredEffect(Trigger.ENEMY_DEBUFF_TOKENS_APPLIED, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY,
               damage_kind=DamageKind.THORNS),
    ), scale_with_power_stacks=True, scale_with_trigger_amount=True),
))
