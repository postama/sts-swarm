"""Infinite Blades; source: powers/BGInfiniteBladesPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target, Trigger, TriggeredEffect


POWER = PowerDefinition("BGInfinite Blades", (), (
    TriggeredEffect(Trigger.TURN_START, 1.0, (
        Effect(EffectType.GAIN_SHIV, 1, Target.SELF),
    ), scale_with_power_stacks=True, requires_living_enemy=True),
))
