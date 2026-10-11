"""Deva Form Miracle trigger; source: powers/BGDevaFormPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target, Trigger, TriggeredEffect


POWER = PowerDefinition("BGDevaFormPower", (), (
    TriggeredEffect(Trigger.TURN_START, 1.0, (
        Effect(EffectType.GAIN_MIRACLES, 1, Target.SELF),
    ), scale_with_power_stacks=True),
))
