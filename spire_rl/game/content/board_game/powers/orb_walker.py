"""Orb Walker Strength gain; source: powers/BGOrbWalkerPower.java."""

from ....definitions import (Effect, EffectType, PowerDefinition, Target,
                             Trigger, TriggeredEffect)


POWER = PowerDefinition("BGOrbWalkerPower", (), (
    TriggeredEffect(Trigger.ENEMY_TURN_END, 1.0, (
        Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
    ), scale_with_power_stacks=True, defer_to_action_end=True),
))
