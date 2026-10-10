"""Distraction; source: powers/BGDistractionPower.java."""

from ....definitions import (Effect, EffectType, PowerDefinition, Target,
                             Trigger, TriggeredEffect)


POWER = PowerDefinition("BGDistractionPower", (), triggered_effects=(
    TriggeredEffect(Trigger.ENEMY_DEBUFF_TOKENS_APPLIED, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    ), scale_with_power_stacks=True, max_triggers_per_turn=1),
))
