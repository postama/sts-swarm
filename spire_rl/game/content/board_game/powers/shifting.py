"""Transient's Shift; Source: powers/BGShiftingPower.java."""

from ....definitions import (Effect, EffectType, PowerDefinition, Target,
                             Trigger, TriggeredEffect)


POWER = PowerDefinition("BGShiftingPower", (), (
    TriggeredEffect(Trigger.ENEMY_DAMAGE_HP_LOST, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.PLAYER),
    ), scale_with_trigger_amount=True),
), max_stacks=1)
